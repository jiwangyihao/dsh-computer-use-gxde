import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawn, execFile } from 'node:child_process'
import { promisify } from 'node:util'
import { mkdtempSync, mkdirSync, writeFileSync, rmSync, symlinkSync } from 'node:fs'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { isolateStopState } from './private-stop-state.mjs'
import { Context } from '@deepseek-ai/cordis'
import Registry from '@deepseek-ai/dsh-computer-use'
import Tools from '@deepseek-ai/dsh-tools'
import SystemPrompt from '@deepseek-ai/dsh-system-prompt'
import * as plugin from '../index.mjs'
import { detectBridge, discoverBridges, bridgeConfiguration, selectBridge } from '../bridge.mjs'
import { NativeSession } from '../safety.mjs'
import { framePoint, captureForAgent } from '../image.mjs'

test('model pixels address the original window frame; stale IDs and borders reject', () => {
  const f={frameId:'current',width:64,height:32,rawWidth:256,rawHeight:128}
  assert.deepEqual(framePoint(f,'current',31,10),{x:126,y:42})
  for (const [id,x,y] of [['stale',0,0],['current',64,0],['current',0,-1]]) assert.throws(()=>framePoint(f,id,x,y))
})
test('missing attachment service rejects before reading native screen pixels',async () => {
  let reads=0
  await assert.rejects(captureForAgent({get:()=>undefined},{},async()=>{reads++}),/attachment store/)
  assert.equal(reads,0)
})
const helper = process.env.GXDE_TEST_HELPER
const isolated = () => {
  assert.equal(process.env.XDG_CURRENT_DESKTOP, 'GXDE-ISOLATED-TEST', 'Native integration must run inside the CTest private display and bus')
  assert.ok(helper)
}
test('real local Qt dialog denies by default; approved observation captures only the fixture',async () => {
  isolated()
  const run = promisify(execFile), x = (...args) => run('xdotool',args,{timeout:5000})
  const title='GXDE consent test window', fixture=spawn('xmessage',['-title',title,'-geometry','180x80+40+50','Private Xvfb content'],{stdio:'ignore'})
  const session=new NativeSession(helper)
  try {
    await x('search','--sync','--onlyvisible','--name','^'+title+'$')
    const {windows}=await session.call('list',{})
    const target=windows.find(w=>w.channel==='x11' && w.title===title)
    assert.ok(target,'private X11 target not found: '+JSON.stringify(windows))
    async function answer(key) {
      const pending=session.call('acquire',{windowId:target.id,level:'observe',ttlMs:10000}).catch(e=>e)
      const {stdout}=await x('search','--sync','--onlyvisible','--name','GXDE.*Local desktop permission')
      const dialog=stdout.trim().split(/\s+/).at(-1)
      await x('windowfocus','--sync',dialog,'key',key)
      return pending
    }
    const denied=await answer('Escape'); assert.equal(denied.code,'denied'); assert.equal(session.safety.snapshot().state,'idle')
    const {lease}=await answer('alt+y'); assert.ok(lease); assert.equal(session.safety.snapshot().level,'observe')
    const frame=await session.call('capture',{lease}); const png=Buffer.from(frame.data,'base64')
    const caps=await session.call('capabilities',{lease}); assert.equal(caps.channel,'x11'); assert.equal(caps.level,'observe')
    assert.deepEqual(caps.observations,['capture']); assert.deepEqual(caps.inputs,[])
    assert.equal(caps.keyChords,undefined)
    await assert.rejects(session.call('key',{lease,key:'Ctrl+V'}),e=>e.code==='denied')
    assert.equal(png.toString('ascii',1,4),'PNG'); assert.equal(png.readUInt32BE(16),frame.width); assert.equal(frame.width,180)
    await assert.rejects(session.call('clickPoint',{lease,x:5,y:5}),e=>e.code==='denied')
    await assert.rejects(session.call('release',{lease:lease+'-stale'}),e=>e.code==='denied')
    assert.equal((await session.call('capabilities',{lease})).level,'observe')
    await session.call('release',{lease}); assert.equal(session.safety.snapshot().state,'idle')
    await assert.rejects(session.call('release',{lease}),e=>e.code==='denied')
    await assert.rejects(session.call('capabilities',{lease}),e=>e.code==='denied')
  } finally { fixture.kill(); await session.stop() }
})
test('actual Cordis registry remains exclusive until desktop tools are disposed', async t => {
  isolated()
  isolateStopState(t)
  const ctx = new Context()
  const prompt = await ctx.plugin(SystemPrompt,{}); t.after(() => prompt.dispose())
  const toolService = await ctx.plugin(Tools,{}); t.after(() => toolService.dispose())
  const tools=ctx.tools
  const registry = await ctx.plugin(Registry); t.after(() => registry.dispose())
  const fiber = await ctx.plugin(plugin,{helperPath:helper}); t.after(() => fiber.dispose())
  assert.equal(ctx.computerUse.providerName,plugin.name)
  assert.throws(()=>ctx.computerUse.register(plugin.name),/already registered/)
  const safety=ctx.gxdeDesktopSafety, states=[]
  const off=safety.subscribe(v=>states.push(v.state))
  const list=tools.get('gxde_desktop_list'), exec={agent:{id:'local-a'}}
  const keys = tools.get('gxde_desktop_key').parameters
  assert.deepEqual(keys.required, ['lease', 'frameId', 'key'])
  assert.equal(keys.additionalProperties, false)
  assert.deepEqual(keys.properties.key.enum.filter(k => k.includes('+')), ['Ctrl+C','Ctrl+V','Alt+Tab'])
  await assert.rejects(list.execute({confirm:true},exec),/Invalid arguments/)
  const result=await list.execute({},exec); assert.ok(Array.isArray(result.windows))
  await assert.rejects(tools.get('gxde_desktop_inspect').execute({lease:'token-from-another-session'},exec),/different agent/)
  await Promise.all([safety.requestStop(),safety.requestStop()]); assert.deepEqual(states,['idle','stopped']); off()
  await assert.rejects(list.execute({},exec),/terminal/)
  await fiber.dispose(); assert.equal(tools.get('gxde_desktop_list'),undefined); assert.equal(ctx.computerUse.providerName,undefined)
  const release=ctx.computerUse.register('replacement'); assert.equal(ctx.computerUse.providerName,'replacement'); await release()
})
test('Wayland does not advertise X11 keyboard input even with XWayland DISPLAY', async t => {
  isolated()
  const ctx = new Context()
  const previous = process.env.XDG_SESSION_TYPE
  process.env.XDG_SESSION_TYPE = 'wayland'
  t.after(() => { process.env.XDG_SESSION_TYPE = previous })
  for (const service of [SystemPrompt, Tools, Registry]) {
    const fiber = await ctx.plugin(service, {})
    t.after(() => fiber.dispose())
  }
  const fiber = await ctx.plugin(plugin, {helperPath:helper}); t.after(() => fiber.dispose())
  assert.ok(ctx.tools.get('gxde_desktop_capture'))
  assert.equal(ctx.tools.get('gxde_desktop_key'), undefined)
})
test('EOF/stop channel cannot become an input or a reset', async () => {
  isolated(); const session=new NativeSession(helper)
  try {
    await assert.rejects(session.call('capture',{lease:'bogus'}),e=>e.code==='denied')
    assert.equal(session.safety.snapshot().state,'idle')
    await session.stop(); assert.equal(session.safety.snapshot().state,'stopped')
    await assert.rejects(session.call('acquire',{windowId:'ax:0',ttlMs:100,level:'control'}),/terminal/)
  } finally { await session.stop() }
})
test('missing native helper never reports an active lease', async () => {
  const session=new NativeSession(); assert.equal(session.safety.snapshot().state,'unavailable')
  await assert.rejects(session.call('list',{}),/unavailable/)
})

const registry = '@deepseek-ai/dsh-computer-use', version = '0.2.2-rc.1'
const gxde = 'gxde-dsh-computer-use'
const official = [
  ['darwin', '@deepseek-ai/dsh-experimental-cua-macos', 'dsh-cua', 'dsh-codex-computer-use', '0.1.0-experimental.5'],
  ['win32', '@deepseek-ai/dsh-experimental-computer-use-cua-driver-native', 'cua-driver-native', 'dsh-computer-use-windows', '0.2.1'],
]

test('non-Linux hosts cannot activate GXDE, even with an installed helper', async () => {
  const original = Object.getOwnPropertyDescriptor(process, 'platform')
  const ctx = new Context()
  await ctx.plugin(Registry)
  try {
    for (const [platform, name] of official) {
      Object.defineProperty(process, 'platform', { value:platform })
      const provider = await import('../index.mjs?' + platform)
      await assert.rejects(provider.apply(ctx, {helperPath:helper}), /only available on Linux/)
      assert.equal(ctx.computerUse.providerName, undefined)
      for (const choice of [gxde, name]) assert.throws(() => selectBridge(choice, {helperPath:helper}), /Only the Linux provider/)
    }
  } finally {
    Object.defineProperty(process, 'platform', original)
    await ctx.fiber.dispose()
  }
})

// Metadata fixtures only. Discovery must not import a plugin or open a native library.
function desktopHost(t) {
  const root = mkdtempSync(join(tmpdir(), 'desktop-bridge-'))
  t.after(() => rmSync(root, { recursive:true, force:true }))
  const from = pathToFileURL(join(root, 'host.cjs'))
  function install(name, metadata = {}, base = root) {
    const dir = join(base, 'node_modules', name)
    mkdirSync(dir, { recursive:true })
    writeFileSync(join(dir,'package.json'), JSON.stringify({ name, version, ...metadata }))
    writeFileSync(join(dir,'index.js'), 'throw Error("Discovery imported a driver")')
    if (name === registry) writeFileSync(join(dir,'brand.js'), 'throw Error("Discovery imported a brand")')
    return dir
  }
  mkdirSync(join(root,'node_modules','@deepseek-ai'), {recursive:true})
  const resolve = createRequire(import.meta.url).resolve
  for (const name of [registry, '@deepseek-ai/cordis', '@deepseek-ai/dsh-tools', '@deepseek-ai/dsh-system-prompt', '@deepseek-ai/dsh-agent', gxde])
    symlinkSync(dirname(resolve(name + '/package.json')), join(root,'node_modules',name),'dir')
  return { from, install }
}

for (const [platform, name, route, retired, oldVersion] of official) {
  test(platform + ': missing, broken or conflicting official backend never selects an alternative', t => {
    const {from, install} = desktopHost(t)
    const request = {platform, arch:platform === 'darwin' ? 'arm64' : 'x64', from}
    const detect = () => detectBridge(request)
    install(retired, {version:oldVersion})
    assert.deepEqual(discoverBridges(request).map(row => row.name), [name])
    assert.equal(detect().state, 'notInstalled')
    for (const alternative of [gxde,retired]) {
      assert.throws(() => bridgeConfiguration({...detect(), name:alternative, state:'installedUnverified', installedVersion:oldVersion}), /Incompatible/)
    }
    install(name, {version:'9.0.0'})
    assert.equal(detect().state, 'versionMismatch')
    const adapter = install(name, {peerDependencies:{[registry]:version}})
    if (platform === 'darwin') install('@deepseek-ai/dsh-cua')
    install(registry, {}, adapter)
    assert.equal(detect().state, 'incompatibleRegistry')
    assert.throws(() => bridgeConfiguration(detect()), /Incompatible/)
    assert.equal(detectBridge({...request,arch:'ia32'}).state, 'unsupported')
    assert.deepEqual(discoverBridges({...request,arch:'ia32'}), [])
  })

  test(platform + ': only the matching official runtime yields an opt-in patch, never a grant', t => {
    const {from, install} = desktopHost(t)
    const mac = platform === 'darwin'
    const peerDependencies = { [registry]:version, '@deepseek-ai/dsh-tools':version, '@deepseek-ai/dsh-system-prompt':version }
    if (mac) {
      for (const id of ['agent','subprocess','user-questions']) peerDependencies['@deepseek-ai/dsh-' + id] = version
      install('@deepseek-ai/dsh-subprocess')
      install('@deepseek-ai/dsh-user-questions')
    }
    const runtime = mac ? '@deepseek-ai/dsh-cua' : '@deepseek-ai/dsh-mcp-client'
    const driver = '@trycua/cua-driver', sdk = '0.28.0'
    const dependencies = mac ? { [runtime]:version } : { [runtime]:version, [driver]:sdk }
    const adapter = install(name, { peerDependencies, dependencies })
    const detect = arch => detectBridge({ platform, arch, from })
    assert.equal(detect('x64').state, 'invalidInstallation')
    install(runtime)
    if (!mac) {
      const dir = install(driver, { version:sdk, exports:{'.':{import:'./dist/index.js'}}, optionalDependencies:{
        [driver + '-win32-x64-msvc']:sdk, [driver + '-win32-arm64-msvc']:sdk,
      } })
      mkdirSync(join(dir,'dist'))
      writeFileSync(join(dir,'dist/index.js'), 'throw Error("Discovery imported the SDK")')
    }
    for (const arch of ['x64','arm64']) {
      assert.equal(detect(arch).state, 'invalidInstallation')
      assert.throws(() => bridgeConfiguration(detect(arch)), /Incompatible/)
      if (mac) {
        const bin = join(adapter, 'native/bin/darwin-' + arch), bundle = 'a'.repeat(64)
        const dir = join(bin, bundle, 'DSH Computer Use.app/Contents/MacOS')
        mkdirSync(dir, {recursive:true})
        writeFileSync(join(bin, 'current.json'), JSON.stringify({bundle}))
        assert.equal(detect(arch).state, 'invalidInstallation')
        writeFileSync(join(dir, 'dsh-cua-native'), 'exit 1', {mode:0o755})
      } else {
        const dir = install(driver + '-win32-' + arch + '-msvc', { version:sdk, os:['win32'], cpu:[arch] })
        writeFileSync(join(dir,'cua_driver_sdk.dll'), 'metadata only')
        assert.equal(detect(arch).state, 'invalidInstallation')
        writeFileSync(join(dir,'cua_driver_node_runtime.node'), 'metadata only')
      }
      const selected = detect(arch)
      assert.equal(selected.state, 'installedUnverified')
      assert.equal(selected.route, route)
      assert.equal(selected.enabled, false)
      assert.equal(selected.gxdeWindowLease, false)
      for (const apps of [[], ['*'], ['Editor']]) assert.throws(() => bridgeConfiguration(selected, apps), /cannot enforce/)
      const [{ insert: [slot, provider] }] = bridgeConfiguration(selected)
      assert.equal(slot.name, registry)
      assert.equal(provider.name, name)
      assert.equal(provider.disabled, true)
      assert.deepEqual(provider.config, mac ? {agentPreset:'ptc'} : {})
    }
  })
}

// Run on an unlocked macOS desktop, against a private installation of the DSH host and provider.
import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { channel } from 'node:diagnostics_channel'
import { once } from 'node:events'
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { createInterface } from 'node:readline'
import { fileURLToPath, pathToFileURL } from 'node:url'

const root = fileURLToPath(new URL('../build/', import.meta.url))
const product = join(root, 'gxde-computer-use-macos'), owned = join(root, 'owned')
const anchor = process.env.DSH_TEST_HOST ? join(process.env.DSH_TEST_HOST, 'package.json') : fileURLToPath(import.meta.url)
const req = createRequire(anchor)
const home = await mkdtemp(join(tmpdir(), 'gxde-mac-'))
Object.assign(process.env, { HOME: home, DSH_HOME: join(home, 'dsh'), XDG_STATE_HOME: home })
const services = ['session','session-projection','llm','system-prompt','tools','tool-executor-native','agent','agent-loop']
const ok = result => { assert.equal(result.isError, false, result.error?.message); return result.value }
const denied = result => { assert.equal(result.isError, true); assert.equal(Object.hasOwn(result, 'value'), false) }
const processes = channel('child_process')

async function exercise(helperPath, run) {
  const { boot } = await import(pathToFileURL(req.resolve('@deepseek-ai/dsh-app-boot')))
  const { selectBridge } = await import(pathToFileURL(req.resolve('gxde-dsh-computer-use/bridge')))
  const patch = selectBridge('gxde-dsh-computer-use', {from: anchor, helperPath})
  const exits = []
  function created({process: child}) {
    // The diagnostic event precedes initialization of spawnfile and spawnargs.
    exits.push({child, closed:once(child, 'close')})
  }
  processes.subscribe(created)
  try {
    const host = await boot('gxde-mac', join(home, 'root.json'), patch, undefined, pathToFileURL(anchor).href)
    const registry = host.get('computerUse'), tools = host.get('tools')
    try {
      assert.equal(registry.providerName, 'gxde-computer-use-macos')
      assert.equal(tools.get('gxde_desktop_key'), undefined)
      const agents = host.get('agents'), handle = await agents.create({meta:{cwd:home}})
      const agent = handle.agent
      let serial = 0
      const call = async (method, args={}) => {
        const id = 'gxde-mac-' + ++serial
        const {results} = await agents.withInitiator(agent, () => tools.execute({
          agent, signal:AbortSignal.timeout(8000),
          calls:[{id,type:'tool-call',name:'gxde_desktop_'+method,arguments:JSON.stringify(args)}]
        }))
        assert.equal(results.length, 1); assert.equal(results[0].callId, id)
        return results[0].result
      }
      try { await run(call, host.get('gxdeDesktopSafety')) }
      finally { await handle.dispose() }
    } finally { await host.fiber.dispose() }
    assert.equal(registry.providerName, undefined)
    assert.equal(tools.get('gxde_desktop_list'), undefined)
    const native = exits.filter(({child}) => child.spawnfile === helperPath)
    assert.deepEqual(native.map(({child}) => child.spawnargs[1]),
      helperPath === owned ? ['--supervised','--stop'] : ['--supervised'])
    for (const {closed} of native) assert.deepEqual(await closed, [0,null])
  } finally { processes.unsubscribe(created) }
}

async function list(call) {
  const {windows} = ok(await call('list'))
  assert.equal(windows.length, 1)
  assert.equal(windows[0].title, 'GXDE AX sample')
  assert.equal(windows[0].channel, 'ax')
  return windows[0].id
}

async function control(call, safety) {
  async function acquire(level, ttlMs = 30000) {
    const result = ok(await call('acquire', {windowId:await list(call), level, ttlMs}))
    assert.equal(safety.snapshot().level, level)
    return result.lease
  }
  async function inspect(lease, state) {
    const {nodes} = ok(await call('inspect', {lease}))
    const box = nodes.find(n => n.role === 'AXCheckBox' && n.actionable)
    assert.equal(box?.name, 'Sample flag [' + state + ']')
    return box.id
  }
  const windowId = await list(call)
  denied(await call('acquire', {windowId, level:'control', ttlMs:30001}))
  assert.equal(safety.snapshot().state, 'idle')
  const read = await acquire('observe')
  assert.deepEqual(ok(await call('capabilities', {lease:read})).inputs, [])
  denied(await call('click_element', {lease:read,node:await inspect(read, 'unchecked')}))
  ok(await call('release', {lease:read}))
  denied(await call('inspect', {lease:read}))
  const lease = await acquire('control')
  const capabilities = ok(await call('capabilities', {lease}))
  assert.deepEqual(capabilities.inputs, ['clickElement'])
  assert.deepEqual(capabilities.observations, ['inspect'])
  const before = await inspect(lease, 'unchecked')
  assert.deepEqual(ok(await call('click_element', {lease,node:before})), {dispatched:true,verified:false})
  denied(await call('click_element', {lease,node:before}))
  const after = await inspect(lease, 'checked')
  ok(await call('click_element', {lease,node:after}))
  const reverted = await inspect(lease, 'unchecked')
  denied(await call('click_element', {lease,node:reverted}))
  await inspect(lease, 'unchecked')
  ok(await call('release', {lease}))
  denied(await call('click_element', {lease,node:reverted}))
  console.log('DSH AX: unchecked -> checked -> unchecked; owner refusal, read-only, stale node and release enforced')
  const expiring = await acquire('observe', 300)
  const idle = Promise.withResolvers()
  const off = safety.subscribe(v => { if (v.state === 'idle') idle.resolve() })
  const timer = setTimeout(() => idle.reject(Error('Lease did not expire')), 2500)
  try { await idle.promise } finally { clearTimeout(timer); off() }
  denied(await call('inspect', {lease:expiring}))
  const active = await acquire('control')
  await safety.requestStop()
  assert.equal(safety.snapshot().state, 'stopped')
  denied(await call('inspect', {lease:active}))
  console.log('DSH AX: expiry and emergency revocation enforced')
}

try {
  assert.equal(process.platform, 'darwin')
  assert.equal(req('@deepseek-ai/dsh-computer-use/package.json').version, '0.2.2-rc.1')
  assert.equal(req('@deepseek-ai/cordis/package.json').version, '4.1.0')
  await mkdir(process.env.DSH_HOME)
  await writeFile(join(home,'root.json'), JSON.stringify(services.map(id => ({id,name:'@deepseek-ai/dsh-'+id}))))
  const sample = spawn(join(root,'Sample.app/Contents/MacOS/Sample'), [], {stdio:['pipe','pipe','inherit']})
  const closed = once(sample, 'close')
  try {
    const lines = createInterface({input:sample.stdout})[Symbol.asyncIterator]()
    assert.match((await lines.next()).value, /^ready [1-9][0-9]*$/)
    process.env.GXDE_CUA_MACOS_PID = String(sample.pid)
    await exercise(product, async (call, safety) => {
      await list(call)
      denied(await call('inspect',{lease:'not-granted'}))
      assert.equal(safety.snapshot().state,'idle')
    })
    console.log('Installed entry: targeted AX discovery, no implicit consent, fd3 EOF and slot disposal')
    await exercise(owned, control)
    const restart = spawn(product, ['--supervised'], {stdio:['pipe','pipe','inherit','pipe']})
    const exited = once(restart, 'close')
    const first = await createInterface({input:restart.stdout})[Symbol.asyncIterator]().next()
    assert.equal(JSON.parse(first.value).value.state, 'stopped')
    assert.deepEqual(await exited, [0,null])
  } finally {
    sample.stdin.end()
    assert.deepEqual(await closed, [0,null])
  }
  console.log('Persistent stop survived restart; helper, stop process, both sample windows and provider slot released')
} finally { await rm(home,{recursive:true,force:true}) }

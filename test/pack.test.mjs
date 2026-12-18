import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { homedir, tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { pathToFileURL } from 'node:url'
import { assertBundlePlatform } from '@deepseek-ai/dsh-app-boot'

const project = new URL('../', import.meta.url)
const runtime = ['index.mjs', 'safety.mjs', 'image.mjs', 'bridge.mjs', 'cordis.patch.yml', 'dist/safety.d.ts']
const docs = ['README.md', 'README.zh.md', 'LICENSE', 'LICENSE.NOTICE.md']

test('the Linux pack installs offline and resolves its public entries from the consumer', async t => {
  const host = mkdtempSync(join(tmpdir(), 'gxde-pack-'))
  t.after(() => rmSync(host, { recursive: true, force: true }))
  const env = { PATH: process.env.PATH, HOME: host,
    npm_config_cache: process.env.npm_config_cache ?? join(homedir(), '.npm') }
  const npm = (cwd, ...args) => execFileSync('npm', ['--offline', '--ignore-scripts', '--no-audit', '--no-fund', ...args],
    { cwd, env, encoding: 'utf8', stdio: 'pipe' })
  const [pack] = JSON.parse(npm(project, 'pack', '--json', '--pack-destination', host))
  assert.deepEqual(pack.files.map(f => f.path).sort(), ['package.json', ...runtime, ...docs].sort())

  // Reuse the locked peer graph without linking the checkout or installing its development tools.
  const lock = JSON.parse(readFileSync(new URL('package-lock.json', project)))
  const root = lock.packages['']
  const install = (dir, ...args) => {
    writeFileSync(join(dir, 'package.json'), JSON.stringify({ name: 'offline-consumer', private: true, dependencies: root.peerDependencies }))
    copyFileSync(new URL('package-lock.json', project), join(dir, 'package-lock.json'))
    npm(dir, 'install', ...args, join(host, pack.filename))
  }
  // npm evaluates --os for optional dependencies; required ones use the running OS.
  for (const os of ['darwin', 'win32', 'linux']) {
    const dir = join(host, os)
    mkdirSync(dir)
    install(dir, '--save-optional', `--os=${os}`)
    assert.equal(existsSync(join(dir, 'node_modules/gxde-dsh-computer-use')), os === 'linux', os)
  }
  install(host)
  const anchor = join(host, 'package.json')
  const req = createRequire(anchor)
  const name = 'gxde-dsh-computer-use'
  const dir = join(host, 'node_modules', name)
  const manifest = req(`${name}/package.json`)
  assert.equal(manifest.version, lock.version)
  assert.equal(manifest.version, root.version)
  assert.equal(manifest.license, 'MPL-2.0')
  assert.notEqual(manifest.private, true)
  assert.deepEqual(manifest.os, ['linux'])
  assert.deepEqual(manifest.os, root.os)
  assert.deepEqual(manifest.files.toSorted(), runtime.toSorted())
  assert.deepEqual(manifest.dsh.bundle.platforms, ['linux'])
  for (const os of ['darwin', 'win32']) assert.throws(() => assertBundlePlatform(manifest.dsh.bundle.platforms, os))
  assert.equal(req.resolve(name), join(dir, 'index.mjs'))
  assert.equal(req.resolve(`${name}/cordis.patch.yml`), join(dir, 'cordis.patch.yml'))
  assert.equal(manifest.exports['./safety'].types, './dist/safety.d.ts')
  for (const file of [...runtime, ...docs]) {
    assert.deepEqual(readFileSync(join(dir, file)), readFileSync(new URL(file, project)), file)
  }
  const provider = await import(pathToFileURL(req.resolve(name)))
  const { detectBridge } = await import(pathToFileURL(req.resolve(`${name}/bridge`)))
  const bridge = detectBridge({ from: anchor })
  assert.equal(provider.name, 'gxde-computer-use-linux')
  assert.equal(bridge.route, provider.name)
  assert.equal(bridge.state, 'installedUnverified')
  assert.equal(bridge.enabled, false)
})

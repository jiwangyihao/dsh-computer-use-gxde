import { createRequire, findPackageJSON } from 'node:module'
import { accessSync, constants, readFileSync, statSync } from 'node:fs'
import { dirname, isAbsolute, join } from 'node:path'
import { pathToFileURL } from 'node:url'

const registry = '@deepseek-ai/dsh-computer-use'
const cordis = '@deepseek-ai/cordis'
const cua = '@deepseek-ai/dsh-cua'
const driver = '@trycua/cua-driver'
const driverVersion = '0.28.0'
const local = createRequire(import.meta.url)('./package.json')
const version = local.peerDependencies[registry]
const targets = [
  { platform: 'linux', arches: ['x64', 'arm64', 'ia32', 'arm', 'ppc64', 's390x', 'riscv64', 'loong64'],
    name: local.name, version: local.version, route: 'gxde-computer-use-linux',
    requirements: ['Absolute installed helperPath', 'Local window consent; every input requires separate confirmation'] },
  { platform: 'win32', arches: ['x64', 'arm64'], version, official: true,
    name: '@deepseek-ai/dsh-experimental-computer-use-cua-driver-native', route: 'cua-driver-native',
    requirements: [driver + '@' + driverVersion + ' and matching Windows native SDK', 'Interactive unlocked Windows session'] },
  { platform: 'darwin', arches: ['arm64', 'x64'], version, official: true,
    name: '@deepseek-ai/dsh-experimental-cua-macos', route: 'dsh-cua',
    requirements: ['@deepseek-ai/dsh-cua-bundle@' + version + ' for the full permission UI', 'Accessibility, Screen Recording and DSH application grants'] },
]
const targetFor = (platform, arch) => targets.find(t => t.platform === platform && t.arches.includes(arch))
const json = path => JSON.parse(readFileSync(path, 'utf8'))
const matches = (pkg, name, expected) => pkg?.name === name && pkg.version === expected

// The SDK is import-only and does not export package.json. Inspect its own
// optional dependency, not an unrelated copy in the host's node_modules.
function windowsRuntime(path, arch) {
  const file = findPackageJSON(driver, path)
  const sdk = json(file)
  const native = driver + '-win32-' + arch + '-msvc'
  if (!matches(sdk, driver, driverVersion) || sdk.optionalDependencies?.[native] !== driverVersion ||
      sdk.exports?.['.']?.import !== './dist/index.js' || !statSync(join(dirname(file), 'dist/index.js')).isFile()) return false
  const binary = createRequire(file).resolve(native + '/package.json')
  const pkg = json(binary)
  return matches(pkg, native, driverVersion) && pkg.os?.includes('win32') && pkg.cpu?.includes(arch) &&
    statSync(join(dirname(binary), 'cua_driver_sdk.dll')).isFile() &&
    statSync(join(dirname(binary), 'cua_driver_node_runtime.node')).isFile()
}

function macRuntime(path, arch) {
  const dir = join(dirname(path), 'native', 'bin', 'darwin-' + arch)
  const bundle = json(join(dir, 'current.json'))?.bundle
  if (typeof bundle !== 'string' || !/^[a-f0-9]{64}$/.test(bundle)) return false
  const helper = join(dir, bundle, 'DSH Computer Use.app', 'Contents', 'MacOS', 'dsh-cua-native')
  accessSync(helper, constants.X_OK)
  return statSync(helper).isFile()
}

function installationState(host, path, pkg, target, arch) {
  host.resolve(target.name)
  const provider = createRequire(path)
  const peer = host.resolve(registry + '/package.json')
  // On macOS installCua in dsh-cua, not the native launcher, registers the provider.
  const owners = [provider]
  if (target.platform === 'darwin') owners.push(createRequire(provider.resolve(cua)))
  const shared = (req, name) => req.resolve(name) === host.resolve(name)
  if (pkg.peerDependencies?.[registry] !== version || !matches(json(peer), registry, version) ||
      owners.some(req => !shared(req, registry) || !shared(req, registry + '/brand'))) return 'incompatibleRegistry'
  if (!matches(json(host.resolve(cordis + '/package.json')), cordis, local.peerDependencies[cordis]) ||
      !shared(createRequire(peer), cordis) || owners.some(req => !shared(req, cordis))) return 'incompatibleCordis'
  if (!target.official) {
    if (pkg.gxdeComputerUse?.launchBinding !== 1 || !pkg.dsh?.bundle?.platforms?.includes('linux')) return 'invalidInstallation'
    host.resolve(target.name + '/cordis.patch.yml')
  } else {
    const mac = target.platform === 'darwin'
    const peers = mac ? ['tools', 'system-prompt', 'agent', 'subprocess', 'user-questions'] : ['tools', 'system-prompt']
    for (const id of peers) {
      const name = '@deepseek-ai/dsh-' + id
      if (pkg.peerDependencies?.[name] !== version || !matches(json(provider.resolve(name + '/package.json')), name, version))
        return 'invalidInstallation'
      provider.resolve(name)
    }
    const runtime = mac ? cua : '@deepseek-ai/dsh-mcp-client'
    if (pkg.dependencies?.[runtime] !== version || !matches(json(provider.resolve(runtime + '/package.json')), runtime, version))
      return 'invalidInstallation'
    if (mac) {
      if (!macRuntime(path, arch)) return 'invalidInstallation'
    } else {
      provider.resolve(runtime)
      if (pkg.dependencies?.[driver] !== driverVersion || !windowsRuntime(path, arch)) return 'invalidInstallation'
    }
  }
  return 'installedUnverified'
}

// Discovery never imports an adapter, starts a helper or grants desktop access.
export function detectBridge({ platform=process.platform, arch=process.arch, from=import.meta.url }={}) {
  const target = targetFor(platform, arch)
  if (!target) return { state:'unsupported', platform, arch, enabled:false }
  const info = { ...target, arch, gxdeWindowLease: !target.official, enabled:false }
  const host = createRequire(from)
  let path
  try {
    path = host.resolve(target.name + '/package.json')
    const pkg = json(path)
    info.installedVersion = pkg?.version
    info.state = matches(pkg, target.name, target.version) ? installationState(host, path, pkg, target, arch) : 'versionMismatch'
  } catch (error) {
    if (!(error instanceof SyntaxError) && !error.code) throw error
    info.state = !path && error.code === 'MODULE_NOT_FOUND' ? 'notInstalled' : 'invalidInstallation'
  }
  return info
}

export function discoverBridges(options) {
  const row = detectBridge(options)
  return row.state === 'unsupported' ? [] : [row]
}

// Build one explicit, invocation-local Cordis overlay for a trusted local host. The
// provider checks host admission and a live channel before publishing any tools.
export function selectBridge(name, { from=import.meta.url, helperPath } = {}) {
  if (process.platform !== 'linux' || name !== local.name)
    throw Error('Only the Linux provider can enforce GXDE window consent and stop')
  const selected = detectBridge({ from })
  if (selected.state !== 'installedUnverified') throw Error('Selected desktop backend is not installed or incompatible')
  if (typeof helperPath !== 'string' || !isAbsolute(helperPath)) throw TypeError('An absolute installed helperPath is required')
  if (!statSync(helperPath).isFile()) throw Error('Desktop helper must be a regular file')
  accessSync(helperPath, constants.X_OK)
  return [{ insert: [
    { id:'computer-use', name:registry },
    { id:selected.route, name:selected.name, config:{ helperPath, verifyBackend:true } },
  ] }]
}
export function bridgeConfiguration(detection, allowedApps) {
  const { platform, arch, name } = detection
  const t = targetFor(platform, arch)
  if (!t || name !== t.name || detection.state !== 'installedUnverified' || detection.installedVersion !== t.version)
    throw Error('Incompatible or missing platform bridge')
  if (name === local.name) throw Error('Select the local backend explicitly with its installed helperPath')
  // Neither official adapter enforces an app-name allowlist. Never silently discard a requested restriction.
  if (allowedApps !== undefined) throw Error('This official provider cannot enforce an allowedApps name list')
  return [{ insert: [
    { id: 'cua-provider-registry', name: registry },
    { id: 'cua', name, disabled: true, config: platform === 'darwin' ? { agentPreset: 'ptc' } : {} },
  ] }]
}
if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  const args = process.argv.slice(2)
  let result
  if (!args.length) result = detectBridge()
  else if (args.length === 1 && args[0] === '--list') result = discoverBridges()
  else if (args.length === 1 && args[0] === '--patch') result = bridgeConfiguration(detectBridge())
  else if (args.length === 3 && args[0] === '--select') result = selectBridge(args[1], { helperPath:args[2] })
  else throw Error('Usage: bridge.mjs --list | --patch | --select PACKAGE ABSOLUTE_HELPER')
  console.log(JSON.stringify(result, null, 2))
}

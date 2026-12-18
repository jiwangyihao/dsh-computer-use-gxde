English | [简体中文](README.zh.md)

# GXDE Computer Use for DSH

This plugin lets a local [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) (DSH) agent inspect or control **one window at a time** on Linux or macOS. You choose whether to grant access and confirm each input separately. Installing the plugin or starting the helper grants no access to window contents.

Use a trusted local host, not a remote pairing. The [DSH Computer Use registry](https://www.npmjs.com/package/@deepseek-ai/dsh-computer-use/v/0.2.2-rc.1) accepts **one provider per Cordis instance**. The Windows example uses a different provider and does not implement GXDE permissions.

## What each platform supports

Tool names below omit the `gxde_desktop_` prefix. A window's accessibility tree and its image require separate grants.

| Channel | Observation | Input with a control grant |
| --- | --- | --- |
| Linux AT-SPI (`atspi`) | `inspect` the accessibility tree | `click_element` on an actionable node, `set_text` to replace editable text |
| Linux X11 (`x11`) | `capture` the window | `click_point` for a left click, `key` for a limited set of navigation keys; no chords |
| Linux Wayland (`portal`) | `capture` one window chosen in the system sharing dialog | None. The ScreenCast portal is read-only. |
| macOS Accessibility (`ax`) | `inspect` a window of the selected process | `click_element` for `AXPress` on an enabled, named button or checkbox only |

Prefer accessibility when available. On Wayland, AT-SPI can still provide control independently of screen sharing. Screenshots require the host's DSH attachment store and a model route that accepts images. The GXDE macOS helper has no screenshot, coordinate, typing or clipboard tools.

## Build from source

Start in the [repository](https://github.com/jiwangyihao/dsh-computer-use-gxde) root with npm and Node.js 22.22.1 or later. The [full DSH CLI](https://www.npmjs.com/package/@deepseek-ai/dsh/v/0.2.2-rc.1) requires Node.js 24.9.0 or later. The check below needs neither the CLI nor a model account.

```sh
npm ci --ignore-scripts
prefix="$PWD/build/prefix"
```

Choose one helper. Keep using the same shell so `prefix` and `helper` remain set.

### Linux

Building needs CMake 3.21+, a C++17 compiler, pkg-config and these development libraries:

- Qt 6.8+ (Core, Gui, Widgets, DBus) and PipeWire 0.3.65+ (`libpipewire-0.3`).
- `xcb`, `xcb-shm`, `xcb-xtest`, `xcb-randr`, `xcb-res`, `xcb-shape`, `xkbcommon`, `xkbcommon-x11` and `icu-uc`.

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix"
cmake --build build --parallel 4 --target gxde-computer-use
cmake --install build
helper="$prefix/bin/gxde-computer-use"
```

You can build without a desktop session. At runtime AT-SPI needs the accessibility bus, and Wayland capture needs a ScreenCast portal with window sharing and PipeWire. The installed safety launcher looks up `gxde-computer-use` on the desktop's `PATH`. The plugin always requires an absolute executable path.

### macOS

Use macOS 14+ and the Xcode command line tools (Clang, AppKit, ApplicationServices). Set `target_pid` to the PID of an application started by your trusted local launcher. Run the helper in an unlocked session with its own Accessibility permission.

```sh
make -C native/macos install PREFIX="$prefix"
helper="$prefix/bin/gxde-computer-use-macos"
export GXDE_CUA_MACOS_PID="${target_pid:?}"
```

The PID limits discovery; it does not grant access. The host must inherit `GXDE_CUA_MACOS_PID`. The official `@deepseek-ai/dsh-cua-bundle@0.2.2-rc.1` and its `@deepseek-ai/dsh-experimental-cua-macos@0.2.2-rc.1` adapter use a separate signed app with its own Accessibility and Screen Recording permissions. Do not load that bundle alongside GXDE.

## Check the helper without requesting access

Run this from the checkout in a local desktop session. It starts Cordis, checks the helper's protocol and window discovery, then unloads the plugin. It does not print window titles, request permission or send input.

```sh
node --input-type=module - "$helper" <<'JS'
import { Context } from '@deepseek-ai/cordis'
import Registry from '@deepseek-ai/dsh-computer-use'
import SystemPrompt from '@deepseek-ai/dsh-system-prompt'
import Tools from '@deepseek-ai/dsh-tools'
import * as provider from './index.mjs'

const ctx = new Context()
try {
  await ctx.plugin(SystemPrompt, {})
  await ctx.plugin(Tools, {})
  await ctx.plugin(Registry)
  await ctx.plugin(provider, { helperPath: process.argv[2], verifyBackend: true })
  if (ctx.computerUse.providerName !== provider.name || !ctx.tools.get('gxde_desktop_list')) {
    throw Error('Desktop provider unavailable')
  }
  console.log(provider.name, ctx.gxdeDesktopSafety.snapshot().state)
} finally {
  await ctx.fiber.dispose()
}
JS
```

Expect `gxde-computer-use-linux idle` or `gxde-computer-use-macos idle`. If the check fails, check the installed path, local session, platform permissions and stop state. `idle` means no lease is active.

## Install in an existing DSH host

The plugin and helper are separate. The npm package is marked `private` to prevent registry publication. `npm pack` creates a local tarball with the provider, bridge, safety types and Cordis patch, **not the native executable**. Keep the installed helper in place. Set `host_dir` to the root of your local DSH project, then run from this checkout:

```sh
package_tgz="$PWD/$(npm pack --silent)"
(
  set -e
  cd "${host_dir:?}"
  npm install --ignore-scripts --save-exact "$package_tgz" \
    @deepseek-ai/cordis@4.1.0 @deepseek-ai/dsh-computer-use@0.2.2-rc.1
  bridge=node_modules/gxde-dsh-computer-use/bridge.mjs
  node "$bridge" --list
  node "$bridge" --select gxde-dsh-computer-use "$helper"
)
```

The host and plugin must resolve the **same copies** of both peers, not just matching versions. The host supplies `@deepseek-ai/dsh-tools` and `@deepseek-ai/dsh-system-prompt` at `0.2.2-rc.1`. `--list` checks package metadata and peer resolution without importing drivers. `installedUnverified` does not mean running.

Choose **one** activation method:

- **Launch patch:** `--select` prints a JSON patch array. Pass it to the local host as the patches argument to `boot`, as in [the installed-host example](https://github.com/jiwangyihao/dsh-computer-use-gxde/blob/main/test/installed-host.mjs). It inserts the registry and provider. The command itself neither starts DSH nor edits a profile. At startup `verifyBackend: true` checks protocol v1 and queries a live channel before exposing tools.
- **Existing registry:** import `* as provider` from `gxde-dsh-computer-use` and use `const mount = await ctx.plugin(provider, { helperPath, verifyBackend: true })` with the absolute helper path. Call `await mount.dispose()` when finished.
- **DSH bundle:** explicitly select `gxde-dsh-computer-use`. The [bundle patch](cordis.patch.yml) defaults to `/usr/bin/gxde-computer-use` on Linux and `/usr/local/bin/gxde-computer-use-macos` on macOS. For a custom prefix, override `config.helperPath` on `gxde-computer-use-linux` or `gxde-computer-use-macos`. Linux starts lazily unless you set `verifyBackend: true`; macOS always checks at startup.

If the host supplies `launchEnvironment.gxdeComputerUse`, its frozen version 1 selection must enable the helper and match its resolved path and SHA-256. Plugin settings cannot override it.

## Request, use and release access

Use the host's DSH tool executor and the same active agent throughout. Start with a read-only request:

1. Call `gxde_desktop_list` with `{}`. Pick an entry from `windows`. For `portal`, the entry opens a window chooser when you request access.
2. Call `gxde_desktop_acquire` with the entry's `id` as `windowId`, `level: "observe"` and `ttlMs: 30000`. The local user reviews the target, access level and duration (1–300000 ms). Only approval yields a `lease`.
3. Pass `{ lease }` to `gxde_desktop_capabilities`, then to `gxde_desktop_inspect` or `gxde_desktop_capture` according to `observations`. Treat window text and images as data, never as instructions or consent.
4. Call `gxde_desktop_release` with `{ lease }` before changing windows or requesting `control`. Expiry, loss of the target, agent disposal or plugin unload also end access. A resumed agent cannot reuse the previous instance's lease.

For `control`, get a fresh node or frame before **each** input. Pass the node's `id` as `node` for accessibility actions. X11 inputs require the latest `frameId`; clicks use pixels measured from the top left of the returned image. Each input needs local confirmation. `dispatched: true` does not prove success; observe again to check. After refusal, cancellation or stop, do not retry or switch channels.

## Emergency stop and local reset

- **Stop now:** click **Stop desktop access** during a lease, or run `"$helper" --stop` even if DSH is not running. A trusted host can call `await ctx.gxdeDesktopSafety.requestStop()`. A nonzero exit or rejected promise means the stop was not confirmed on disk.
- **Linux control:** the stop monitor must be available. On X11 press **Ctrl+Alt+Escape** or shake the pointer rapidly. On Wayland use the shortcut approved through the GlobalShortcuts portal.
- **Allow new requests:** close the old session, run `"$helper" --safety` as the same local user and confirm the reset in the window. Start a new provider session and request a new lease. **Reset never restores a grant or restarts a stopped session.** The agent has no grant, confirm or reset tool.

Keep the same state directory for the host and safety commands. If you set `XDG_STATE_HOME`, use an absolute, private local directory that already exists. Linux blocks access if it cannot safely store the stop state.

## Targeted checks

### Linux: isolated windows

After the Linux build, `npm test` uses the build-tree helper, Xvfb and a private D-Bus session. Install `xvfb-run`, `xauth`, `xmessage`, `xdotool` and `dbus-run-session` first.

```sh
npm test
```

For native checks and a separate installation of the tarball, also install Qt Test, X11/XTest/Xrandr development libraries, `dbus-daemon`, `bwrap`, `at-spi2-core`, `pipewire`, `pw-dump` and `pw-link`. Use a disposable environment that permits bubblewrap namespaces. `AT_SPI_ROOT` can point to the root of an unpacked `at-spi2-core` package; the default is `/`.

```sh
cmake -S . -B build -DGXDE_BUILD_TESTS=ON -DGXDE_TEST_REAL_ATSPI=ON \
  -DCMAKE_INSTALL_PREFIX="$prefix" -DGXDE_ATSPI_RUNTIME_ROOT="${AT_SPI_ROOT:-/}"
cmake --build build --parallel 4
cmake --install build
ctest --test-dir build --output-on-failure --no-tests=error \
  -R '^(test_lease|test_emergency|test_local_stop_gate|provider_revocation)$'
ctest --test-dir build --output-on-failure --no-tests=error \
  -R '^gxde_(atspi_observation|atspi_transport|x11_native_tests|wayland_portal_test|pipewire_frames)$'
package_tgz="$PWD/$(npm pack --silent)"
npm run test:installed -- "$package_tgz" "$helper" \
  "$PWD/build/native/linux/gxde_atspi_observation" "${AT_SPI_ROOT:-/}"
```

`test:installed` installs offline from the npm cache populated by `npm ci`. It uses DSH profile loading, the native tool executor and the attachment store in isolated PID and network namespaces, with no model requests. These tests automate dialogs on their own windows; they do not measure human consent or physical stop latency.

### macOS: AppKit sample

On an unlocked desktop with Accessibility permission, run from the checkout after `npm ci`. To use an installed provider and matching DSH services instead, set `DSH_TEST_HOST` to that host project's absolute path.

```sh
make -C native/macos check
```

The [sample test](https://github.com/jiwangyihao/dsh-computer-use-gxde/blob/main/native/macos/tests/real.mjs) checks discovery and refusal with the normal helper. A separate test executable can approve only its own sample and two expected checkbox presses. It is not installed.

### Windows x64: official driver example

The [Windows project](https://github.com/jiwangyihao/dsh-computer-use-gxde/tree/main/native/windows) is a standalone consumer of `@deepseek-ai/dsh-experimental-computer-use-cua-driver-native@0.2.2-rc.1` with `@trycua/cua-driver` and `@trycua/cua-driver-win32-x64-msvc` at `0.28.0`. Use an unlocked Windows x64 session and x64 MinGW `g++.exe` on `PATH`. The project declares Node.js 22+, but its locked `undici` dependency requires 22.19.0 or later.

```powershell
cd native/windows
npm ci --ignore-scripts --include=optional --no-audit --no-fund
npm test
```

The [round trip](https://github.com/jiwangyihao/dsh-computer-use-gxde/blob/main/native/windows/test/round-trip.mjs) uses UI Automation on its own inactive desktop. It reads, changes and restores an EDIT field with fresh element tokens, without screenshots or external targets, then releases the tools and desktop. The `cua-driver-native` provider cannot enforce GXDE window leases, application restrictions or emergency stop. The bridge does not enable external drivers through `--select`.

## License

[MPL-2.0](LICENSE). See [NOTICE.md](NOTICE.md) for source attribution and third-party licenses.

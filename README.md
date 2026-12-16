# GXDE Computer Use for DSH

A standalone, opt-in [DSH Computer Use](https://www.npmjs.com/package/@deepseek-ai/dsh-computer-use/v/0.2.2-rc.1) provider. No fork of the host, model account, browser backend or remote control service is required. See [NOTICE.md](NOTICE.md) before sharing or publishing.

The official registry reserves **one provider per Cordis instance**, not one per machine. Mount it once. Do not stack the GXDE bundle, a generated overlay, or a second CUA provider. A successful installation, registration or handshake grants no window access.

## Build and install on Linux

Use Node 22.22.1+ for the provider (Node 24.9+ for the full DSH CLI) and npm; CMake 3.21+, C++17, pkg-config, Qt 6.8+ Core/Gui/Widgets/DBus, XCB (shm, xtest, randr, res, shape), xkbcommon and xkbcommon-x11, ICU `icu-uc`, and PipeWire 0.3.65+ development packages. AT-SPI uses the accessibility bus. Wayland capture needs a working screen-cast portal and PipeWire. No login desktop is needed for the build.

```sh
npm ci --ignore-scripts
prefix="$PWD/build/prefix"
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix"
cmake --build build --parallel 4 --target gxde-computer-use
cmake --install build
npm pack
```

The prefix contains the native executable and the Linux safety launcher. The npm tarball contains the provider, bridge, safety types and Cordis overlay, **not** a native binary. For a private installation use an absolute helper path. The desktop entry looks for `gxde-computer-use` on the desktop's PATH; the plugin itself never searches PATH.

## Connect to an existing DSH host

Install the tarball in the trusted local host project, alongside its public peers. Use a single installation of `@deepseek-ai/cordis@4.1.0` and `@deepseek-ai/dsh-computer-use@0.2.2-rc.1` shared with the host. The host supplies `@deepseek-ai/dsh-tools` and `@deepseek-ai/dsh-system-prompt` of that DSH release. Images also require its attachment service and an image-capable model route. Do not activate this package from a remote pairing.

```sh
# In the local host project, with package_tgz and helper set to absolute paths:
npm install --ignore-scripts "$package_tgz" @deepseek-ai/cordis@4.1.0 @deepseek-ai/dsh-computer-use@0.2.2-rc.1
node node_modules/gxde-dsh-computer-use/bridge.mjs --list
node node_modules/gxde-dsh-computer-use/bridge.mjs --select gxde-dsh-computer-use "$helper"
```

`--list` resolves package entries and peer identities without importing drivers. `installedUnverified` means installed, not running. `--select` prints a Cordis patch array to supply at local launch instead of the bundle. No profile file is changed. The guarded path checks protocol v1 and queries the native window channels before publishing tools. Missing or stopped helpers fail closed. For a host already running the registry and tool services, use the plugin directly:

```js
import * as provider from 'gxde-dsh-computer-use'

const mount = await ctx.plugin(provider, { helperPath, verifyBackend: true })
try {
  if (ctx.computerUse.providerName !== provider.name) throw Error('Provider not active')
  // The host's normal DSH tool executor owns calls and Agent identity.
  console.log(ctx.gxdeDesktopSafety.snapshot().state)
} finally {
  await mount.dispose()
}
```

Alternatively, select the package once as a DSH bundle. It is not listed by default. Its Linux row uses `/usr/bin/gxde-computer-use` and starts the helper lazily; override `config.helperPath` and set `verifyBackend: true` on `gxde-computer-use-linux` for a verified custom prefix. The macOS row is `gxde-computer-use-macos`. An installation-owned, frozen `launchEnvironment.gxdeComputerUse` selection, when present, must enable the same real path and SHA-256. No plugin setting overrides this admission check.

## What a session can do

1. `gxde_desktop_list` enumerates candidate windows. `gxde_desktop_acquire` takes `windowId`, `level` (`observe` or `control`) and `ttlMs` (1–300000). A local user decides; control also requires a working stop monitor.
2. Pass the returned `lease` to `gxde_desktop_capabilities`. Inspect only the granted window. AT-SPI supports `inspect`, `click_element` and `set_text`. X11 supports `capture`, `click_point` and a limited set of navigation keys. A Wayland portal grant is observation-only. Actions require a fresh node or frame, a control lease and separate confirmation. A dispatch is not proof of the application's outcome. Do not retry after refusal, cancellation or stop.
3. `gxde_desktop_release` revokes the current lease. Expiry, a lost target, Agent disposal or plugin unload also invalidate access. A resumed Agent cannot inherit another instance's token. Unload waits for native shutdown, pending image work and any issued emergency stop before releasing the slot.

On Linux use the local stop button, Ctrl+Alt+Escape on X11, or the shortcut approved by the Wayland portal. A trusted host can call `await ctx.gxdeDesktopSafety.requestStop()`. The installed helper also supports `--stop` without a running host. Persistence failure is an error. Only a person in the local `--safety` window can allow fresh requests again; a stopped instance stays terminal. No model-visible grant, reset or confirmation tool exists.

## Other local platforms

### Windows x64: official native driver

`native/windows` is a separate, pinned consumer of the official `@deepseek-ai/dsh-experimental-computer-use-cua-driver-native@0.2.2-rc.1`, **not** a Linux helper port. In an interactive Windows x64 session use Node 22+ and an x64 MinGW `g++.exe` on PATH:

```powershell
cd native/windows
npm ci --ignore-scripts --include=optional --no-audit --no-fund
npm test
```

The program creates its own inactive desktop and EDIT control. It registers the native provider, reads through UI Automation without screenshots, uses the new element token from each snapshot to update and restore the field, then releases the tools and desktop. It accepts no external target. For the direct Cordis setup see `test/round-trip.mjs` in that directory. This driver owns `cua-driver-native`, not the GXDE helper protocol. It cannot enforce GXDE's application restrictions, lease or stop contract. Do not substitute it for the guarded provider. The bridge only suggests a disabled overlay for external drivers.

### macOS: separate identities

The official `@deepseek-ai/dsh-cua-bundle@0.2.2-rc.1` uses its own signed application and permissions. Do not combine its registry with the GXDE overlay. Never infer Accessibility or Screen Recording permission from the launcher or another application.

For the separate GXDE Accessibility helper, build with `make -C native/macos install PREFIX="$prefix"` and use the absolute path `$prefix/bin/gxde-computer-use-macos` with `--select` above. A trusted local launcher sets `GXDE_CUA_MACOS_PID` to the PID of its owned target application before starting the host. This limits discovery; it grants no permission. The helper requires its own authorization, local window consent and fresh confirmation for each AXPress. It does not offer screen capture, point clicks, typing or clipboard operations.

Use macOS 14+ with the Xcode command line tools, AppKit and ApplicationServices. If you set `XDG_STATE_HOME`, supply an existing private directory and keep it stable for the host and safety panel. Use `--stop` to stop and `--safety` for a local reset after closing the previous session. A reset is not a grant.

To exercise the owned AppKit sample, install the npm package and the matching DSH services in a disposable local host. With `npm ci` in this checkout, the test can also resolve the package by its own name. The normal helper is used for discovery and refusal. The separate test owner can approve only its own child and two expected actions; it is never installed as the production helper.

```sh
make -C native/macos check
# Or test the installed package from another host root:
DSH_TEST_HOST="$host_prefix" make -C native/macos check
```

## Isolated integration tests (Linux)

Use a disposable machine or namespace. Additional packages: Qt Test, `xvfb-run`, `xauth`, `xmessage`, `xdotool`, `dbus-run-session`, `dbus-daemon`, `bwrap`, `at-spi2-core`, X11/XTest/Xrandr development packages, `pipewire`, `pw-link`, `pw-dump`. These tests use owned windows. They drive the production confirmation dialog programmatically; they do not demonstrate human consent or hardware timing.

```sh
# Start in this checkout with the npm dependencies installed as above.
cmake -S . -B build -DGXDE_BUILD_TESTS=ON -DGXDE_TEST_REAL_ATSPI=ON -DCMAKE_INSTALL_PREFIX="$PWD/build/prefix" -DGXDE_ATSPI_RUNTIME_ROOT="${AT_SPI_ROOT:-/}"
cmake --build build --parallel 4
cmake --install build
npm test
ctest --test-dir build --output-on-failure -R '^(test_lease|test_emergency|test_local_stop_gate|gxde_atspi_observation|provider_revocation|gxde_atspi_transport|gxde_x11_native_tests|gxde_wayland_portal_test|gxde_pipewire_frames)$'
package_tgz="$PWD/$(npm pack --silent)"
npm run test:installed -- "$package_tgz" "$PWD/build/prefix/bin/gxde-computer-use" "$PWD/build/native/linux/gxde_atspi_observation" "${AT_SPI_ROOT:-/}"
```

`test:installed` uses the npm cache populated by `npm ci`, installs the tarball in an independent consumer, and mounts only that consumer, the Node executable, the installed helper, the fixture and system runtime files in a private network/PID namespace. It accepts an optional fourth argument: the root of an unpacked distribution `at-spi2-core` package, otherwise `/`. It exercises real DSH profile loading, the native tool executor and attachment store, not a counterfeit provider. The local image catalog has no model transport. Missing test prerequisites are failures, not simulated passes.

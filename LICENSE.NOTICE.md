# Source and rights

The original Linux provider, native helper, integration tests and documentation in this repository are available under the [Mozilla Public License 2.0](LICENSE). Third-party dependencies retain their own licenses.

> This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0. If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.

## Provenance

The common implementation and Linux sources come from the public [GXDE AIOS source revision](https://github.com/jiwangyihao/gxde-aios-v3/tree/5ea997be29faa11ad88eaf9dc9ec6a5f5bb0dedf). The original commits and author attribution remain available in that repository. The standalone history deliberately excludes unrelated commits. Component paths at that revision:

- `workspace/gxde-aios-platform/provider` → package root and `test/` (Cordis plugin, bridge, safety and image handling).
- `workspace/gxde-aios-platform/dsh-computer-use-linux` → `native/linux/`; the isolated display runner comes from the platform's `tests/isolated.sh`.
- `workspace/contracts/include/gxde_platform/{computer_use,status}.h` → `native/include/gxde_platform/`; `workspace/contracts/desktop-safety/safety.d.ts` → `dist/safety.d.ts`. These are files, not links to an external checkout.
- The Windows integration is the original host and self-owned Win32 fixture from source commit `8d5edda310e748768b84909a9b5d045ce402a942`, subtree `workspace/gxde-aios-platform/dsh-computer-use-windows` → `native/windows/`.
- Earlier versions included an independent macOS AX helper and AppKit fixture from source commit `543867500c6f94510f4a6afc41137926f0760147`, subtree `workspace/gxde-aios-platform/dsh-computer-use-macos`. They are no longer distributed. Both platform source commits share the public revision above as their parent. These are provenance references, not dependencies or assertions that the platform commits were published.

The standalone adaptation supplies its own build, npm lock, installed-package tests and operating-system selection. No upstream host sources, prebuilt helper, third-party SDK, credentials, personal profile or test capture is shipped in the provider package.

## Third-party dependencies

- [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) `@deepseek-ai/dsh-computer-use`, its tools, prompt, boot and test-runtime packages at `0.2.2-rc.1`, and `@deepseek-ai/cordis` `4.1.0`: MIT, as declared in their own npm manifests. Read the `LICENSE` files in those packages. Neither that license nor a third-party driver's license automatically covers this project.
- The Linux helper dynamically links distribution libraries. Qt 6 Core, Gui, Widgets, DBus and test-only Qt Test have applicable Qt commercial or open-source terms; check each installed module. XCB/X11 and xkbcommon use permissive notices, PipeWire is MIT, and ICU uses Unicode/ICU notices. Follow the distribution's copyright and license files if redistributing binaries. Xvfb, bubblewrap, dbus tools and the accessibility services are external test/runtime programs, not bundled code.
- `sharp` is an Apache-2.0 dependency of the DSH local attachment test service. Native image libraries and all transitive packages retain their individual notices. The lockfile records public package URLs and integrity digests; it does not relicense packages.
- The standalone Windows consumer uses the official [DSH native provider](https://www.npmjs.com/package/@deepseek-ai/dsh-experimental-computer-use-cua-driver-native/v/0.2.2-rc.1) (MIT), [Cua Driver](https://github.com/trycua/cua) `@trycua/cua-driver` 0.28.0 (MIT), `@trycua/cua-driver-win32-x64-msvc` 0.28.0 (MIT AND MPL-2.0) and `@ubjs` packages (MPL-2.0). Consult `native/windows/package-lock.json` and the installed package notices. The owned-window fixture is original integration code, not a copy of the driver.
- On macOS the official [DSH Computer Use bundle](https://www.npmjs.com/package/@deepseek-ai/dsh-cua-bundle/v/0.2.2-rc.1) uses `@deepseek-ai/dsh-cua` and `@deepseek-ai/dsh-experimental-cua-macos` at 0.2.2-rc.1 (MIT). Refer to the native package's `native/LICENSE.cua-driver`, `native/LICENSE.computer-use-icon` and `native/upstream.json` for its further attributions.
- These official DSH backends are installed separately. This project does not redistribute their native SDKs or signed applications or grant rights in them. Their operating-system permissions are independent of GXDE's Linux-only local consent and stop mechanism.

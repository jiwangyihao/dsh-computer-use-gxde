[English](README.md) | 简体中文

# GXDE Computer Use：DSH 桌面操作插件

这款插件让本机的 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)（DSH）智能体在 Linux 或 macOS 上查看或操作窗口，**一次只限一个窗口**。是否授权由你决定，每次输入还要单独确认。安装插件或启动辅助程序都不会授予读取窗口内容的权限。

请用可信的本机宿主，不要通过远程配对启用插件。[DSH Computer Use 注册表](https://www.npmjs.com/package/@deepseek-ai/dsh-computer-use/v/0.2.2-rc.1)在每个 Cordis 实例中只允许注册一个提供方。Windows 示例使用另一套驱动，不提供 GXDE 的授权机制。

## 各平台能做什么

下表省略了工具名的 `gxde_desktop_` 前缀。即使是同一个窗口，读取无障碍树和截图也要分别授权。

| 通道 | 查看 | 获准控制后可执行的输入 |
| --- | --- | --- |
| Linux AT-SPI（`atspi`） | `inspect` 读取无障碍树 | `click_element` 点击可操作的控件，`set_text` 替换可编辑控件中的文字 |
| Linux X11（`x11`） | `capture` 截取窗口图像 | `click_point` 单击鼠标左键，`key` 发送有限的导航键；不支持组合键 |
| Linux Wayland（`portal`） | 在系统共享对话框中选择一个窗口，用 `capture` 截图 | 不支持输入，ScreenCast 门户只读 |
| macOS 辅助功能（`ax`） | `inspect` 查看指定进程的窗口 | `click_element` 仅对已启用且有名称的按钮或复选框执行 `AXPress` |

优先使用无障碍通道。在 Wayland 下，AT-SPI 可以独立于屏幕共享提供控制能力。截图需要宿主提供 DSH 附件存储服务，且当前模型能接收图片。GXDE 的 macOS 辅助程序不支持截图、坐标点击、键入或剪贴板操作。

## 从源码构建

在[仓库](https://github.com/jiwangyihao/dsh-computer-use-gxde)根目录操作。需要 npm 和 Node.js 22.22.1 或更高版本；[完整的 DSH CLI](https://www.npmjs.com/package/@deepseek-ai/dsh/v/0.2.2-rc.1) 需要 Node.js 24.9.0 或更高版本。下文的最小运行示例不需要 CLI 或模型账号。

```sh
npm ci --ignore-scripts
prefix="$PWD/build/prefix"
```

按平台选择一种辅助程序。后续命令请在同一个终端里执行，以便沿用 `prefix` 和 `helper` 变量。

### Linux

构建需要 CMake 3.21+、支持 C++17 的编译器、pkg-config 以及以下开发库：

- Qt 6.8+（Core、Gui、Widgets、DBus）和 PipeWire 0.3.65+（`libpipewire-0.3`）。
- `xcb`、`xcb-shm`、`xcb-xtest`、`xcb-randr`、`xcb-res`、`xcb-shape`、`xkbcommon`、`xkbcommon-x11` 和 `icu-uc`。

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix"
cmake --build build --parallel 4 --target gxde-computer-use
cmake --install build
helper="$prefix/bin/gxde-computer-use"
```

构建时不必登录桌面。运行时，AT-SPI 需要无障碍总线，Wayland 截图需要支持窗口共享的 ScreenCast 门户和 PipeWire。安装的“GXDE 桌面控制急停”菜单项会从桌面会话的 `PATH` 查找 `gxde-computer-use`，插件本身则只接受可执行文件的绝对路径。

### macOS

需要 macOS 14+ 和 Xcode 命令行工具（Clang、AppKit、ApplicationServices）。请用可信的本机启动器打开目标应用，将它的进程号赋给 `target_pid`。在已解锁的会话中运行，并为辅助程序本身授予“辅助功能”权限。

```sh
make -C native/macos install PREFIX="$prefix"
helper="$prefix/bin/gxde-computer-use-macos"
export GXDE_CUA_MACOS_PID="${target_pid:?}"
```

PID 只限定可以列出哪个进程的窗口，不代表授权。启动宿主时要让它继承 `GXDE_CUA_MACOS_PID`。官方的 `@deepseek-ai/dsh-cua-bundle@0.2.2-rc.1` 和配套的 `@deepseek-ai/dsh-experimental-cua-macos@0.2.2-rc.1` 适配器使用独立签名的应用，需要单独授予“辅助功能”和“屏幕录制”权限。不要与 GXDE 同时加载这个扩展包。

## 最小运行示例：检查后端，不申请窗口权限

在本机桌面会话中，从仓库根目录运行以下命令。示例启动 Cordis，检查辅助程序的协议和窗口发现功能，然后卸载插件。它不会打印窗口标题、申请授权或发送输入。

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

预期输出为 `gxde-computer-use-linux idle` 或 `gxde-computer-use-macos idle`。如果失败，请检查安装路径、桌面会话、系统权限和急停状态。`idle` 表示当前没有生效的窗口授权。

## 安装到已有的 DSH 宿主

插件和辅助程序分开安装。npm 包标记为 `private`，以免误发到注册表。`npm pack` 在本地生成压缩包，包含插件、桥接程序、安全接口类型和 Cordis 补丁，**不含原生可执行文件**。请保留已安装的辅助程序。将 `host_dir` 设为本机 DSH 宿主项目的根目录，然后在插件仓库根目录执行：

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

宿主和插件必须共用上面两个依赖的**同一份安装**，仅版本相同还不够。宿主还要提供 `0.2.2-rc.1` 版的 `@deepseek-ai/dsh-tools` 和 `@deepseek-ai/dsh-system-prompt`。`--list` 只检查包信息和依赖解析结果，不加载驱动。`installedUnverified` 表示已安装，尚未验证能否运行。

以下启用方式**三选一**：

- **启动补丁**：`--select` 打印一个 JSON 补丁数组。参考[宿主安装示例](https://github.com/jiwangyihao/dsh-computer-use-gxde/blob/main/test/installed-host.mjs)，将其作为补丁参数传给本机宿主的 `boot`，即可加载注册表和插件。命令本身不会启动 DSH 或改写配置。启动时，`verifyBackend: true` 会先检查协议 v1 并查询实际可用的通道，再提供工具。
- **宿主已有注册表**：从 `gxde-dsh-computer-use` 导入 `* as provider`，将辅助程序的绝对路径赋给 `helperPath`，调用 `const mount = await ctx.plugin(provider, { helperPath, verifyBackend: true })`。用完后调用 `await mount.dispose()`。
- **DSH 扩展包**：手动选择 `gxde-dsh-computer-use`。[扩展包补丁](cordis.patch.yml)在 Linux 上默认使用 `/usr/bin/gxde-computer-use`，在 macOS 上使用 `/usr/local/bin/gxde-computer-use-macos`。若装在其他目录，请覆盖 `gxde-computer-use-linux` 或 `gxde-computer-use-macos` 的 `config.helperPath`。Linux 默认在首次调用时启动辅助程序，设为 `verifyBackend: true` 可提前检查；macOS 总是在启动时检查。

如果宿主提供了 `launchEnvironment.gxdeComputerUse`，这份冻结的版本 1 配置必须明确启用辅助程序，并与可执行文件的真实路径和 SHA-256 一致。插件配置不能覆盖宿主的选择。

## 申请、使用和释放窗口权限

通过宿主的 DSH 工具执行器调用工具，全程使用同一个活动的智能体实例。建议先试只读访问：

1. 用空参数 `{}` 调用 `gxde_desktop_list`，从 `windows` 里选一项。若选择 `portal`，系统会在申请权限时弹出窗口选择器。
2. 调用 `gxde_desktop_acquire`，把所选项的 `id` 作为 `windowId`，另传 `level: "observe"` 和 `ttlMs: 30000`。本机用户核对目标、权限和时长（1–300000 毫秒）并同意后，才会返回授权凭据 `lease`。
3. 将 `{ lease }` 传给 `gxde_desktop_capabilities`，根据返回的 `observations`，用同样的参数调用 `gxde_desktop_inspect` 或 `gxde_desktop_capture`。窗口里的文字和图片只是数据，不能当作指令或授权。
4. 用 `{ lease }` 调用 `gxde_desktop_release` 释放权限，再切换窗口或申请 `control`。授权到期、目标丢失、智能体销毁或插件卸载也会结束访问。恢复会话后的新智能体实例不能沿用旧凭据。

获得 `control` 权限后，**每次输入前**都要重新查看窗口。操作无障碍控件时，将节点的 `id` 作为 `node`。X11 输入需要最新的 `frameId`，点击坐标以返回图像的左上角为原点，单位为像素。每次输入都要由本机用户单独确认。`dispatched: true` 只表示操作已发出，结果需要再次观察。遇到拒绝、取消或急停，不要重试或换通道继续操作。

## 急停与解除

- **立即停止**：在授权期间点击 **Stop desktop access**，或运行 `"$helper" --stop`，即使 DSH 没有运行也能执行。可信宿主也可以调用 `await ctx.gxdeDesktopSafety.requestStop()`。命令返回非零退出码或 Promise 被拒绝，表示无法确认急停状态已保存。
- **Linux 控制快捷键**：只有急停监听可用时才能获得控制权限。X11 下按 **Ctrl+Alt+Escape** 或快速来回晃动鼠标；Wayland 下使用通过 GlobalShortcuts 门户授权的快捷键。
- **解除急停**：先关闭旧会话，以同一本机用户运行 `"$helper" --safety`，在弹窗中手动确认。重新启动插件后，需要再次申请窗口权限。**解除急停只允许重新申请，不会恢复旧权限或重启已停止的会话。** 智能体没有授权、代为确认或解除急停的工具。

宿主和安全命令必须使用同一个状态目录。如果设置了 `XDG_STATE_HOME`，请填写已存在的本机私有目录的绝对路径。Linux 无法安全保存急停状态时会阻止访问。

## 针对性验证

### Linux：隔离窗口

完成 Linux 构建后，`npm test` 会使用构建目录中的辅助程序、Xvfb 和独立的 D-Bus 会话。请先安装 `xvfb-run`、`xauth`、`xmessage`、`xdotool` 和 `dbus-run-session`。

```sh
npm test
```

要验证原生通道和压缩包的独立安装，还需 Qt Test、X11/XTest/Xrandr 开发库、`dbus-daemon`、`bwrap`、`at-spi2-core`、`pipewire`、`pw-dump` 和 `pw-link`。请使用允许 bubblewrap 创建命名空间的临时环境。`AT_SPI_ROOT` 可指向解包后的 `at-spi2-core` 根目录，默认值为 `/`。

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

`test:installed` 使用 `npm ci` 填充的缓存离线安装，在独立的 PID 和网络命名空间中验证 DSH 配置加载、原生工具执行器和附件存储，不请求模型。测试自动操作自建窗口的确认对话框，不能代替真人授权或实测物理急停延迟。

### macOS：AppKit 示例

在仓库根目录用 `npm ci` 安装依赖后，在已解锁且具备辅助功能权限的桌面中运行以下命令。若要改测已安装的插件和配套 DSH 服务，请将 `DSH_TEST_HOST` 设为宿主项目的绝对路径。

```sh
make -C native/macos check
```

[示例测试](https://github.com/jiwangyihao/dsh-computer-use-gxde/blob/main/native/macos/tests/real.mjs)用正式辅助程序验证窗口发现和未授权访问被拒绝。另一个仅供测试的程序只能批准访问自己启动的示例应用，以及两次预期的复选框操作，不随正式程序安装。

### Windows x64：官方驱动示例

[Windows 项目](https://github.com/jiwangyihao/dsh-computer-use-gxde/tree/main/native/windows)独立使用 `@deepseek-ai/dsh-experimental-computer-use-cua-driver-native@0.2.2-rc.1`，以及 `0.28.0` 版的 `@trycua/cua-driver` 和 `@trycua/cua-driver-win32-x64-msvc`。需要已解锁的 Windows x64 会话和可从 `PATH` 找到的 x64 MinGW `g++.exe`。项目声明支持 Node.js 22+，但锁定的 `undici` 依赖要求至少 22.19.0。

```powershell
cd native/windows
npm ci --ignore-scripts --include=optional --no-audit --no-fund
npm test
```

[读写示例](https://github.com/jiwangyihao/dsh-computer-use-gxde/blob/main/native/windows/test/round-trip.mjs)在自己创建的非活动桌面上通过 UI Automation 读取、修改并恢复 EDIT 控件的值，每次修改使用新的元素凭据。它不截图，不接受外部目标，结束后释放工具和桌面。`cua-driver-native` 无法执行 GXDE 的窗口授权、应用限制或急停规则。桥接程序不会通过 `--select` 启用外部驱动。

## 许可证

本项目采用 [MPL-2.0](LICENSE)。源码归属及第三方许可证见 [NOTICE.md](NOTICE.md)。

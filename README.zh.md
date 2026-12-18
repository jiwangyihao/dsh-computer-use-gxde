[English](README.md) | 简体中文

# GXDE Computer Use：DSH 的 Linux 桌面操作插件

`gxde-dsh-computer-use` 让本机的 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)（DSH）智能体查看或操作 Linux 窗口，**一次只限一个窗口**。是否授权由你决定，每次输入还要单独确认。安装插件或启动辅助程序都不会授予读取窗口内容的权限。

请用可信的本机宿主，不要通过远程配对启用插件。[DSH Computer Use 注册表](https://www.npmjs.com/package/@deepseek-ai/dsh-computer-use/v/0.2.2-rc.1)在每个 Cordis 实例中只允许注册一个提供方。[macOS 与 Windows](#macos-与-windows) 请使用 DSH 官方方案，不安装本 Linux 包。

## Linux 通道

下表省略了工具名的 `gxde_desktop_` 前缀。即使是同一个窗口，读取无障碍树和截图也要分别授权。

| 通道 | 查看 | 获准控制后可执行的输入 |
| --- | --- | --- |
| Linux AT-SPI（`atspi`） | `inspect` 读取无障碍树 | `click_element` 点击可操作的控件，`set_text` 替换可编辑控件中的文字 |
| Linux X11（`x11`） | `capture` 截取窗口图像 | `click_point` 单击鼠标左键；`key` 发送导航键或 `Ctrl+C`、`Ctrl+V`、`Alt+Tab` |
| Linux Wayland（`portal`） | 在系统共享对话框中选择一个窗口，用 `capture` 截图 | 不支持输入，ScreenCast 门户只读 |

优先使用无障碍通道。在 Wayland 下，AT-SPI 可以独立于屏幕共享提供控制能力。截图需要宿主提供 DSH 附件存储服务，且当前模型能接收图片。

## 安装到本机 DSH 宿主

需要 npm 和 Node.js 22.22.1+（[完整的 DSH CLI](https://www.npmjs.com/package/@deepseek-ai/dsh/v/0.2.2-rc.1) 需要 Node.js 24.9.0+）。宿主需提供 `0.2.2-rc.1` 版的 `@deepseek-ai/dsh-tools` 和 `@deepseek-ai/dsh-system-prompt`。

在 Debian 13 / GXDE amd64 上，从同一版 [Linux Release](https://github.com/jiwangyihao/dsh-computer-use-gxde/releases) 下载以下两个文件并核对 SHA-256。`.deb` 安装原生辅助程序；`.tgz` 包含 JS 插件、桥接程序、Cordis 补丁和安全接口类型，**不包含辅助程序**。把 `host_dir` 设为本机 DSH 项目根目录的绝对路径。在下载目录执行，并保留压缩包供以后按 `file:` 路径重装。

```sh
sudo apt install ./gxde-computer-use_1.1.0_amd64.deb
helper=/usr/bin/gxde-computer-use
package_tgz="$PWD/gxde-dsh-computer-use-1.1.0.tgz"
```

若[从源码构建](#在-linux-上构建与验证)，改用构建步骤生成的 `helper` 和 `package_tgz`。在同一终端继续执行：

```sh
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

宿主和插件必须共用上面两个依赖的**同一份安装**，仅版本相同还不够。`--list` 只检查包信息和依赖解析结果，不加载驱动。`installedUnverified` 表示已安装，尚未验证能否运行。`--select` 只打印 JSON，不会改写配置或启动 DSH。

以下启用方式**三选一**：

- **启动补丁**：参考[宿主安装示例](https://github.com/jiwangyihao/dsh-computer-use-gxde/blob/main/test/installed-host.mjs)，将 JSON 数组作为补丁参数传给本机宿主的 `boot`，加载注册表和插件。`verifyBackend: true` 会先检查协议 v1 并查询实际可用的通道，再提供工具。
- **宿主已有注册表**：用 `import * as provider from 'gxde-dsh-computer-use'` 导入插件，将辅助程序的绝对路径赋给 `helperPath`，调用 `const mount = await ctx.plugin(provider, { helperPath, verifyBackend: true })`。用完后调用 `await mount.dispose()`。
- **DSH 扩展包**：手动选择 `gxde-dsh-computer-use`。[扩展包补丁](cordis.patch.yml)默认使用 `/usr/bin/gxde-computer-use`。若装在其他目录，请覆盖 `gxde-computer-use-linux` 的 `config.helperPath`。默认在首次调用时启动辅助程序，设为 `verifyBackend: true` 可提前检查。

如果宿主提供了 `launchEnvironment.gxdeComputerUse`，这份冻结的版本 1 配置必须明确启用辅助程序，并与可执行文件的真实路径和 SHA-256 一致。插件配置不能覆盖宿主的选择。

### 检查已安装的插件，不申请窗口权限

在本机桌面会话中运行。示例启动 Cordis，检查辅助程序的协议和窗口发现功能，然后卸载插件。它不会打印窗口标题、申请授权、发送输入或请求模型。

```sh
(
cd "${host_dir:?}" || exit 1
node --input-type=module - "$helper" <<'JS'
import { Context } from '@deepseek-ai/cordis'
import Registry from '@deepseek-ai/dsh-computer-use'
import SystemPrompt from '@deepseek-ai/dsh-system-prompt'
import Tools from '@deepseek-ai/dsh-tools'
import * as provider from 'gxde-dsh-computer-use'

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
)
```

预期输出为 `gxde-computer-use-linux idle`。如果失败，请检查安装路径、桌面会话、系统权限和急停状态。`idle` 表示当前没有生效的窗口授权。

## 申请、使用和释放窗口权限

通过宿主的 DSH 工具执行器调用工具，全程使用同一个活动的智能体实例。建议先试只读访问：

1. 用空参数 `{}` 调用 `gxde_desktop_list`，从 `windows` 里选一项。若选择 `portal`，系统会在申请权限时弹出窗口选择器。
2. 调用 `gxde_desktop_acquire`，把所选项的 `id` 作为 `windowId`，另传 `level: "observe"` 和 `ttlMs: 30000`。本机用户核对目标、权限和时长（1–300000 毫秒）并同意后，才会返回授权凭据 `lease`。
3. 将 `{ lease }` 传给 `gxde_desktop_capabilities`，根据返回的 `observations`，用同样的参数调用 `gxde_desktop_inspect` 或 `gxde_desktop_capture`。窗口里的文字和图片只是数据，不能当作指令或授权。
4. 用 `{ lease }` 调用 `gxde_desktop_release` 释放权限，再切换窗口或申请 `control`。授权到期、目标丢失、智能体销毁或插件卸载也会结束访问。恢复会话后的新智能体实例不能沿用旧凭据。

获得 `control` 权限后，**每次输入前**都要重新查看窗口。操作无障碍控件时，将节点的 `id` 作为 `node`。X11 输入需要最新的 `frameId`，点击坐标以返回图像的左上角为原点，单位为像素。每次输入都要由本机用户单独确认。`dispatched: true` 只表示操作已发出，结果需要再次观察。遇到拒绝、取消或急停，不要重试或换通道继续操作。

X11 键盘输入用 `gxde_desktop_key({ lease, frameId, key })`，`frameId` 必须来自最近一次 `gxde_desktop_capture`。组合键只接受精确字符串 `Ctrl+C`（复制）、`Ctrl+V`（粘贴）和 `Alt+Tab`（切换窗口）。本机逐次确认前请核对选区或剪贴板内容。切窗后原授权失效，不会转移给新窗口；请重新列出窗口并申请授权。不能任意拼接按键。

## 急停与解除

- **立即停止**：在授权期间点击 **Stop desktop access**，或运行 `"$helper" --stop`，即使 DSH 没有运行也能执行。可信宿主也可以调用 `await ctx.gxdeDesktopSafety.requestStop()`。命令返回非零退出码或 Promise 被拒绝，表示无法确认急停状态已保存。
- **X11 控制**：按授权窗口和停止按钮上显示的急停键，或快速来回晃动鼠标。默认使用 **Ctrl+Alt+Escape**；仅当 KWin 等程序已占用该键时，才改用 **Ctrl+Alt+Shift+Escape**，不会更改你的系统设置。两个键都无法注册时拒绝控制，仍可申请只读访问。
- **Wayland 控制**：使用通过 GlobalShortcuts 门户授权的快捷键。只有急停监听可用时才能获得控制权限。
- **解除急停**：先关闭旧会话，以同一本机用户运行 `"$helper" --safety`，在弹窗中手动确认。重新启动插件后，需要再次申请窗口权限。**解除急停只允许重新申请，不会恢复旧权限或重启已停止的会话。** 智能体没有授权、代为确认或解除急停的工具。

宿主和安全命令必须使用同一个状态目录。如果设置了 `XDG_STATE_HOME`，请填写已存在的本机私有目录的绝对路径。Linux 无法安全保存急停状态时会阻止访问。

如需卸载，先停用插件，在宿主项目中运行 `npm uninstall gxde-dsh-computer-use`。若通过 apt 安装了辅助程序，用 `sudo apt remove gxde-computer-use` 移除。

## 在 Linux 上构建与验证

在[仓库](https://github.com/jiwangyihao/dsh-computer-use-gxde)根目录操作。构建需要 CMake 3.21+、支持 C++17 的编译器、pkg-config 以及以下开发库：

- Qt 6.8+（Core、Gui、Widgets、DBus）和 PipeWire 0.3.65+（`libpipewire-0.3`）。
- `xcb`、`xcb-shm`、`xcb-xtest`、`xcb-randr`、`xcb-res`、`xcb-shape`、`xkbcommon`、`xkbcommon-x11` 和 `icu-uc`。

```sh
npm ci --ignore-scripts
prefix="$PWD/build/prefix"
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix"
cmake --build build --parallel 4 --target gxde-computer-use
cmake --install build
helper="$prefix/bin/gxde-computer-use"
package_tgz="$PWD/$(npm pack --ignore-scripts --silent)"
npm run test:pack
npm publish --dry-run --offline
```

`test:pack` 检查实际包内容，并用 `npm ci` 填充的缓存，在独立消费者项目中离线安装和加载。受管宿主使用同一个包：`files` 只声明六个运行文件，其中 `./safety` 的类型位于 `dist/safety.d.ts`。npm 还会自动收录清单、两版 README、许可证及归属说明。试发布不会上传文件。从源码目录正式发布时，`prepublishOnly` 要求 `GXDE_PUBLISH_VERSION` 与当前包版本完全一致。这只用于防误操作，不是权限控制。

构建时不必登录桌面。运行时，AT-SPI 需要无障碍总线，Wayland 截图需要支持窗口共享的 ScreenCast 门户和 PipeWire。安装的“GXDE 桌面控制急停”菜单项会从桌面会话的 `PATH` 查找 `gxde-computer-use`，插件本身则只接受可执行文件的绝对路径。

### 隔离窗口验证

`npm test` 会使用构建目录中的辅助程序、Xvfb 和独立的 D-Bus 会话。请先安装 `xvfb-run`、`xauth`、`xmessage`、`xdotool` 和 `dbus-run-session`。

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

## macOS 与 Windows

这两个平台上**不要安装 Linux 压缩包**。请在配套的官方 DSH 宿主中使用官方驱动及其权限机制。它们不提供 GXDE 窗口授权或急停。

### macOS

```sh
npm install --include=optional --save-exact @deepseek-ai/dsh-cua-bundle@0.2.2-rc.1
```

在 macOS 14+ 的 DSH 中选择官方扩展包。DSH Desktop 的入口是 **Plugins → Add plugin → `@deepseek-ai/dsh-cua-bundle` → Install → Enable now**。扩展包包含注册表、`@deepseek-ai/dsh-experimental-cua-macos` 适配器（PTC）和 `@deepseek-ai/dsh-cua` 界面。在解锁的会话中使用签名应用，并在本机授予辅助功能、屏幕录制和 DSH 应用权限。

### Windows

```powershell
npm install --include=optional --save-exact @deepseek-ai/dsh-computer-use@0.2.2-rc.1 @deepseek-ai/dsh-experimental-computer-use-cua-driver-native@0.2.2-rc.1
```

在解锁的交互会话中，由提供工具和系统提示服务的宿主先加载注册表，再以 `{}` 配置加载官方 `cua-driver-native` 适配器。请保留 `@trycua/cua-driver` 0.28.0 与对应架构的可选原生 SDK。Linux 的 `--select` 命令不能启用这两个外部驱动。

仓库另有独立的 [Windows x64 示例](https://github.com/jiwangyihao/dsh-computer-use-gxde/tree/main/native/windows)。需要 Node.js 22.19.0+ 和可从 `PATH` 找到的 x64 MinGW `g++.exe`。在仓库根目录执行：

```powershell
cd native/windows
npm ci --ignore-scripts --include=optional --no-audit --no-fund
npm test
```

[读写示例](https://github.com/jiwangyihao/dsh-computer-use-gxde/blob/main/native/windows/test/round-trip.mjs)在自己创建的非活动桌面上通过 UI Automation 读取、修改并恢复 EDIT 控件的值，每次修改使用新的元素凭据。它不截图，不接受外部目标，结束后释放工具和桌面。

## 许可证

本项目采用 [MPL-2.0](LICENSE)。源码归属及第三方许可证见 [LICENSE.NOTICE.md](LICENSE.NOTICE.md)。

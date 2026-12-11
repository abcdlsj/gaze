<p align="center">
  <img src="src-tauri/icons/appicon.svg" width="112" alt="Gaze 图标">
</p>

<h1 align="center">Gaze</h1>

<p align="center">
  <b>一款极速、克制、原生质感的跨平台（macOS &amp; Windows）截图、滚屏长图与标注工具。</b><br>
  macOS 端基于纯原生 Swift / AppKit / ScreenCaptureKit 构建（零 WebView），Windows 端基于 Rust / Tauri v2 构建。
</p>

<p align="center">
  <a href="README.md"><img src="https://img.shields.io/badge/English-52525b?style=for-the-badge" alt="English"></a>
  <a href="README.zh-CN.md"><img src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-141416?style=for-the-badge" alt="简体中文"></a>
</p>

<p align="center">
  <a href="https://github.com/abcdlsj/gaze/releases/latest">
    <img src="https://img.shields.io/github/v/release/abcdlsj/gaze?style=flat-square&color=141416&labelColor=27272a" alt="最新版本">
  </a>
  <a href="https://github.com/abcdlsj/gaze/releases">
    <img src="https://img.shields.io/github/downloads/abcdlsj/gaze/total?style=flat-square&color=141416&labelColor=27272a" alt="总下载量">
  </a>
  <img src="https://img.shields.io/badge/Platform-macOS%2014%2B%20%7C%20Windows-141416?style=flat-square&logo=apple&logoColor=white&labelColor=27272a" alt="macOS 14+ | Windows">
  <img src="https://img.shields.io/badge/Swift%20%C2%B7%20AppKit-Rust%20%C2%B7%20Tauri%20v2-141416?style=flat-square&logo=swift&logoColor=white&labelColor=27272a" alt="Swift AppKit · Rust Tauri v2">
  <a href="https://github.com/abcdlsj/gaze/actions/workflows/ci.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/abcdlsj/gaze/ci.yml?branch=main&style=flat-square&label=CI&labelColor=27272a" alt="CI 状态">
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/github/license/abcdlsj/gaze?style=flat-square&color=141416&labelColor=27272a" alt="MIT 协议">
  </a>
</p>

<p align="center">
  <a href="https://github.com/abcdlsj/gaze/releases/latest">下载安装包</a>
  &nbsp;·&nbsp;
  <a href="#核心特性">核心特性</a>
  &nbsp;·&nbsp;
  <a href="#界面预览">界面预览</a>
  &nbsp;·&nbsp;
  <a href="#快捷键速查">快捷键</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/abcdlsj/gaze/issues">问题反馈</a>
</p>

<p align="center">
  <img src="assets/screenshots/editor-hero.png" width="840" alt="Gaze 独立编辑器：背景相框、标注与画笔打码">
</p>

---

## 为什么做 Gaze

大多数截图工具总要在速度、功能与克制之间妥协：

1. **极速响应，告别冷启动卡顿** — 按下 `F1` 瞬间通过预热的原生浮层冻结屏幕并显示像素放大镜；单实例预热复用的 120Hz ProMotion WebView 让就地标注零等待弹出。
2. **就地标注的顺手 + 独立编辑器的完整** — 像 Snipaste 一样在选区上直接画笔打码、标箭头、贴图或回车复制；需要精美分享图时，一键进入独立编辑器加背景相框、像素标尺与步骤序号。
3. **无账号、无遥测、无冗余常驻** — 不绑定云盘、无付费弹窗、不背沉重的 Electron 运行时，安静常驻菜单栏，随唤随到。

---

## 界面预览

<p align="center">
  <img src="assets/screenshots/inplace-annotate.png" width="820" alt="Gaze 就地截图标注与画笔打码"><br>
  <sub><b>就地截图标注与画笔打码</b> — 直接在冻结桌面上完成框选、画笔马赛克/模糊、滚屏长图、贴图或复制</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="assets/screenshots/preferences-general.png" alt="Gaze 偏好设置 - 常规"><br>
      <sub><b>窗口背景与导出设置</b> — 支持壁纸、透明、纯色与去阴影四种窗口背景，以及 Retina 1× 缩放导出</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/screenshots/preferences-hotkeys.png" alt="Gaze 偏好设置 - 快捷键"><br>
      <sub><b>全局快捷键定制</b> — 一键录制区域截图、滚屏长图、全屏、窗口与剪贴板打开快捷键</sub>
    </td>
  </tr>
</table>

---

## 核心特性

### 极速原生截图与智能滚屏长图
- **零延迟区域 / 窗口截图（`F1`）**：macOS 上采用预热好的原生 AppKit / CoreAnimation 覆盖层，支持像素级放大镜、实时 `#HEX` 取色、悬停自动高亮窗口与顺滑的边缘拖拽微调。
- **自动滚屏长截图（`⇧F1`）**：自动驱动滚轮并结合边缘加权纵向拼接引擎，能有效抵抗固定吸顶导航栏、吸底栏与滚动条干扰；默认支持高达 `20,000 px` 拼接高度并可调节滚动速度。
- **窗口背景预设**：窗口截图支持 **壁纸背景（Wallpaper）**、**透明背景（Transparent）**、**纯色背景（Solid Color）** 与 **去除阴影（Trim shadow）** 四种风格。
- **全屏与剪贴板直开**：支持一键截取当前屏幕（`⌘⇧3`）或直接将剪贴板图片送入编辑器（`⌘⇧V`）。

### 就地标注与独立编辑器
- **双模式流畅衔接**：既支持选区上直接标注、按 `↵` 一键复制的就地模式，也支持进入独立编辑器进行精细排版与二次裁剪。
- **画笔 + 矩形双形态打码**：统一支持 **模糊（Blur）**、**像素马赛克（Pixelate）** 与 **涂黑（Blackout）**，默认画笔顺手涂抹，也可一键切换矩形框选；支持三档笔刷尺寸、强度滑块与点击重新选中编辑。
- **完整标注工具箱**：选择移动（`V`）、箭头（`A`）、文本与胶囊标签（`T`）、像素测量标尺（`R`）、矩形（`S`）、椭圆（`O`）、直线（`L`）、自由画笔/荧光笔（`P`）、聚光灯（`H`）、步骤序号（`N`）、裁剪（`C`）与尺寸调整。
- **一键背景相框（`F`）**：快速为截图套上渐变背景、圆角与柔和阴影，适合文档与社交媒体分享。
- **实时取色器与悬浮贴图**：画布实时读取鼠标处 `#HEX` 色值（按 `Tab` 复制）、显示 `pt` 尺寸与缩放比例，支持无限撤销/重做（`⌘Z` / `⌘⇧Z`），并可将任意截图钉在桌面上方作为置顶参考 **贴图（Pin）**。

### 原生打磨与隐私克制
- **120Hz ProMotion 与 Retina 优化**：清晰的高分屏渲染，支持导出时可选降采样至 1×，以及 `PNG` / `Auto`（自动 PNG/JPEG）智能保存格式。
- **Ed25519 签名平滑更新**：内置应用内检查更新，安装包经过本地 Ed25519 签名校验。
- **离线优先与跨平台**：零埋点、不上传图片，完整支持 **macOS 14+**（Apple Silicon & Intel 通用包）与 **Windows**。

---

## 安装方式

### macOS（Homebrew 推荐）

```sh
brew tap abcdlsj/tap
brew trust abcdlsj/tap
brew install --cask gaze
```

### 直接下载（macOS / Windows）

前往 [GitHub Releases](https://github.com/abcdlsj/gaze/releases/latest) 下载最新版本：
- **macOS（通用架构）**：`gaze_<version>_darwin_universal.dmg`
- **Windows（x64）**：`gaze_<version>_windows_amd64.zip`

> **macOS 首次打开提示**：目前安装包为自签名。通过 Homebrew 安装不会附带 `com.apple.quarantine` 隔离属性，可直接打开；若从浏览器下载 `.dmg` 后被系统拦截，可右键应用选择 **打开**，或在终端执行：
> ```sh
> xattr -dr com.apple.quarantine /Applications/Gaze.app
> ```

### macOS 权限说明

首次在 macOS 使用时，请在 **偏好设置 → Advanced**（或 *系统设置 → 隐私与安全性*）中授予两项权限：
1. **屏幕录制（Screen Recording）** — 用于截取屏幕像素与窗口内容。
2. **辅助功能（Accessibility）** — 用于滚屏长截图时自动发送滚轮事件。

> **MacBook `F1` 提示**：如果默认按下 `F1` 是调节屏幕亮度，可按 `Fn+F1`，或在系统键盘设置中开启 *「将 F1、F2 等键用作标准功能键」*，也可以在 **偏好设置 → Hotkeys** 中改为自己习惯的快捷键。

---

## 快捷键速查

### 全局截图

| 功能 | macOS | Windows |
| --- | --- | --- |
| 区域 / 窗口截图 | `F1` | `F1` |
| 自动滚屏长截图 | `⇧F1` | `Shift+F1` |
| 截取当前全屏 | `⌘⇧3` | `Ctrl+Shift+3` |
| 窗口截图（备选） | `⌘⇧4` | `Ctrl+Shift+4` |
| 从剪贴板打开编辑器 | `⌘⇧V` | `Ctrl+Shift+V` |

### 编辑器与就地标注工具

| 按键 | 功能 | 按键 | 功能 |
| --- | --- | --- | --- |
| `V` | 选择 / 移动 | `B` / `X` / `K` | 模糊 / 马赛克 / 涂黑 |
| `A` | 箭头 | `H` | 聚光灯高亮 |
| `T` | 文本 / 胶囊标签 | `N` | 步骤序号 |
| `R` | 像素测量标尺 | `F` | 背景与相框 |
| `S` / `O` / `L` | 矩形 / 椭圆 / 直线 | `C` | 裁剪 |
| `P` | 自由画笔 / 荧光笔 | `[` / `]` | 减小 / 增大尺寸与强度 |
| `Tab` | 复制悬停像素 `#HEX` | `⌘Z` / `⌘⇧Z` | 撤销 / 重做 |
| `Space` / 滚轮 | 切换重叠窗口层级 | `⌘C` / `↵` | 复制到剪贴板 |
| `⌘S` | 保存到目录 | `Esc` | 取消 / 退出 |

---

## 本地开发与构建

需要 **Node.js 22+**、**pnpm**、**Rust (stable)**，macOS 需安装 Xcode Command Line Tools，Windows 需安装 Microsoft C++ Build Tools 与 WebView2。

```sh
pnpm install
pnpm tauri dev
```

运行测试与类型检查：

```sh
cargo test --manifest-path src-tauri/Cargo.toml
pnpm typecheck
```

打包发布版本：

```sh
pnpm tauri build
```

---

## 项目结构

```text
gaze/
├── src/                        # React + TypeScript + Tailwind v4 前端
│   ├── windows/                # 按窗口代码拆分的视图：Editor、In-Place、Preferences、Pin、Overlay
│   ├── components/             # 工具栏、悬浮参数条、偏好设置标签页与更新状态条
│   └── lib/                    # 画布渲染引擎、画笔打码算法、快捷键与 Tauri IPC
├── src-tauri/
│   ├── icons/                  # 应用与菜单栏图标资源（appicon.svg、icns、ico）
│   └── src/
│       ├── macos_overlay.rs    # 预热原生 AppKit / CoreAnimation 截图浮层与放大镜
│       ├── macos_window.rs     # 原生窗口外观与 120Hz ProMotion WebView 集成
│       ├── capture.rs          # 跨平台屏幕与窗口采集后端
│       ├── scrolling.rs        # 长截图自动滚屏驱动
│       ├── stitcher.rs         # 边缘加权纵向长图拼接引擎
│       ├── updater.rs          # Ed25519 签名校验应用内更新器
│       └── windows.rs          # 预热复用 WebView 池与编辑器/贴图/设置窗口生命周期
└── assets/screenshots/         # 文档截图资源
```

---

## 发布流程

推送 `vX.Y.Z` 标签会自动触发 [`.github/workflows/release.yml`](.github/workflows/release.yml)，构建通用架构 macOS `.dmg` 与 Windows `.zip`，发布 GitHub Release，并基于真实校验和生成 `gaze.rb` Cask 附件；将其复制到 `abcdlsj/homebrew-tap` 仓库的 `Casks/` 即可完成 Homebrew 更新。

打标签前请同步更新 `package.json`、`src-tauri/Cargo.toml` 与 `src-tauri/tauri.conf.json` 中的版本号；About 页会在运行时直接读取应用包版本。

---

## 反馈与开源协议

遇到 Bug 或有功能建议？欢迎提交 [GitHub Issue](https://github.com/abcdlsj/gaze/issues)。

本项目基于 [MIT License](LICENSE) 开源。

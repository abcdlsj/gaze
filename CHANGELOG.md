# Changelog

## [0.4.7] - 2026-12-27

Gaze 0.4.7 fixes missed first clicks and dropped fast drags on the native macOS capture overlay, and updates the local macOS install script to build the native Xcode app instead of the legacy Tauri bundle.

### Fixed
- **First-click response on macOS overlay:** the capture canvas, floating annotation toolbar, and tool options controls (color swatches, stroke dots, option pills, and blur slider) now accept the first click when Gaze is not the active app, and the full-screen overlay panel can no longer be dragged out of place.
- **Fast selection and annotation drags:** releasing a quick selection drag, rectangle, line, arrow, or pen stroke now commits the final pointer position on mouse-up instead of dropping short drags, and window snap hits the clicked window rather than a stale hover target.
- **Local macOS install script:** `scripts/install-macos.sh` now builds and signs the native `macos/Gaze.xcodeproj` app.

## [0.4.6] - 2026-12-26

Gaze 0.4.6 fixes a crash that could happen while capturing with the magnifier when the system text engine failed to resolve a font, keeps the update progress from jumping back during a download, holds copy and save confirmations for their full time, and tightens typography across the settings, history and tooltip interface.

### Fixed
- **Magnifier crash:** the three lines of text at the bottom of the magnifier (coordinates, HEX, hint) no longer rebuild their font on every mouse move; the font is created once with a fallback, avoiding a CoreText empty-font exception after long uptime.
- **Update progress:** after you start an update, the progress indicator no longer drops back to 0%, or back to "downloading" after a fast download has already finished.
- **Copy and save hint:** copying or saving twice in a row no longer clears the success hint in the pinned window and thumbnail early; it stays up for its full time.

### Improved
- **UI typography:** automatic spacing between Chinese and Latin text and strict line breaks in the settings, history and tip surfaces; code and inputs are unaffected.

## [0.4.5] - 2026-12-18

修复 macOS 久跑、息屏唤醒或频繁切换 Space 后截图浮层与编辑器窗口偶发不可见的问题，窗口弹出时会自动自愈离屏坐标与旧 Space 绑定。

### Fixed
- 移除窗口集合行为中的 `Stationary` 标志，避免 SkyLight 在隐藏期间将窗口钉死在旧 Space。
- 弹出窗口前自动检测离屏坐标与非活跃 Space 并强制重绑到当前活跃桌面。

## [0.4.4] - 2026-12-14

修复桌面端快捷键徽章（如 `⌘`、`⌥`、`⇧`、`⌃`、`↵`）因等宽字体缺失符号字形导致的基线错位与大小不齐问题，统一改用系统无衬线字体栈渲染，视觉更整齐利落。

### Fixed
- 工具提示、选区浮层、快捷键录制键帽与编辑器工具栏菜单中的快捷键徽章统一改用系统无衬线字体栈并微调字距，消除符号回退错位。

## [0.4.3] - 2026-12-13

优化 macOS 截图选区缩放与拖动时的鼠标光标反馈：悬停或拖动选区四角与四边任意位置时显示对应方向的缩放光标（`↖↘` / `↗↙` / `↔` / `↕`，macOS 15+ 使用系统原生 `NSCursor.frameResize`），选区内部拖动保留手形光标（悬停张手、拖动握拳），避免缩放与移动交互混淆。

### Fixed
- 修复截图选区缩放手柄误用 `pointingHand`（小手）光标的问题，改为 8 向标准缩放光标。
- 扩展选区边缘缩放命中区域至整条四边（`±6pt`）及四角优先（`9pt`），无需精准对准中点圆点即可顺滑拉缩。
- 拖动选区或标注时实时切换为 `closedHand` 光标，缩放过程中锁定对应方向光标不闪烁。

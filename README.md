<p align="center">
  <img src="src-tauri/icons/appicon.svg" width="112" alt="Gaze icon">
</p>

<h1 align="center">Gaze</h1>

<p align="center">
  <b>An instant, razor-sharp screenshot, scrolling capture, and annotation tool for macOS &amp; Windows.</b><br>
  Built with native Swift / AppKit / ScreenCaptureKit on macOS and Rust / Tauri v2 on Windows.
</p>

<p align="center">
  <a href="README.md"><img src="https://img.shields.io/badge/English-141416?style=for-the-badge" alt="English"></a>
  <a href="README.zh-CN.md"><img src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-52525b?style=for-the-badge" alt="简体中文"></a>
</p>

<p align="center">
  <a href="https://github.com/abcdlsj/gaze/releases/latest">
    <img src="https://img.shields.io/github/v/release/abcdlsj/gaze?style=flat-square&color=141416&labelColor=27272a" alt="Latest Release">
  </a>
  <a href="https://github.com/abcdlsj/gaze/releases">
    <img src="https://img.shields.io/github/downloads/abcdlsj/gaze/total?style=flat-square&color=141416&labelColor=27272a" alt="Downloads">
  </a>
  <img src="https://img.shields.io/badge/Platform-macOS%2014%2B%20%7C%20Windows-141416?style=flat-square&logo=apple&logoColor=white&labelColor=27272a" alt="macOS 14+ | Windows">
  <img src="https://img.shields.io/badge/Swift%20%C2%B7%20AppKit-Rust%20%C2%B7%20Tauri%20v2-141416?style=flat-square&logo=swift&logoColor=white&labelColor=27272a" alt="Swift AppKit & Rust Tauri v2">
  <a href="https://github.com/abcdlsj/gaze/actions/workflows/ci.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/abcdlsj/gaze/ci.yml?branch=main&style=flat-square&label=CI&labelColor=27272a" alt="CI">
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/github/license/abcdlsj/gaze?style=flat-square&color=141416&labelColor=27272a" alt="MIT License">
  </a>
</p>

<p align="center">
  <a href="https://github.com/abcdlsj/gaze/releases/latest">Download</a>
  &nbsp;·&nbsp;
  <a href="#features">Features</a>
  &nbsp;·&nbsp;
  <a href="#screenshots">Screenshots</a>
  &nbsp;·&nbsp;
  <a href="#keyboard-shortcuts">Shortcuts</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/abcdlsj/gaze/issues">Feedback</a>
</p>

<p align="center">
  <img src="assets/screenshots/editor-hero.png" width="840" alt="Gaze Editor with Backdrop, Annotations, and Brush Redaction">
</p>

---

## Why Gaze

Most screenshot tools force a trade-off between speed, precision, and restraint:

1. **Instant response, zero cold-start stutter** — Press `F1` and the screen freezes immediately on a pre-warmed native overlay with a pixel loupe, while a single reusable 120Hz ProMotion WebView handles in-place annotation with zero window-spawn delay.
2. **In-place speed + full editor power** — Mark up, redact with a brush, copy, or pin directly over your selection without leaving context — or drop into the standalone Editor for backdrops, pixel rulers, step counters, and fine-grained composition.
3. **Zero accounts, zero telemetry, zero bloat** — No cloud lock-in, no subscription banners, and no heavy Electron runtime. Just a quiet menu-bar utility that stays out of your way until you need it.

---

## Screenshots

<p align="center">
  <img src="assets/screenshots/inplace-annotate.png" width="820" alt="Gaze In-Place Capture Overlay and Brush Redaction"><br>
  <sub><b>In-Place Capture &amp; Brush Redaction</b> — Annotate, pixelate, blur, pin, or auto-scroll directly on the frozen desktop overlay</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="assets/screenshots/preferences-general.png" alt="Gaze Preferences - General"><br>
      <sub><b>Window Backgrounds &amp; Output</b> — Wallpaper, transparent, solid, or trimmed shadow window captures with Retina 1× resize</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/screenshots/preferences-hotkeys.png" alt="Gaze Preferences - Hotkeys"><br>
      <sub><b>Global Shortcuts</b> — One-click shortcut recorder for area, scrolling, fullscreen, window, and clipboard workflows</sub>
    </td>
  </tr>
</table>

---

## Features

### Instant Capture & Auto-Scrolling
- **Native Zero-Lag Area & Window Capture (`F1`)**: Pre-warmed AppKit / CoreAnimation overlay on macOS with a crisp pixel magnifier loupe, live `#HEX` sampling, hover-to-highlight window detection, and smooth resize handles.
- **Auto-Scrolling Long Screenshots (`⇧F1`)**: Automated mouse-wheel scrolling paired with an edge-weighted vertical stitcher designed to resist sticky headers, sticky footers, and moving scrollbars — configurable up to `20,000 px` (or higher) with adjustable scroll speed.
- **Window Background Styles**: Capture clean windows with **Wallpaper**, **Transparent**, **Solid Color**, or **Trim shadow** presets.
- **Fullscreen & Clipboard**: Grab the active display (`⌘⇧3`) or open any image straight from your clipboard (`⌘⇧V`) into the Editor.

### In-Place Markup & Standalone Editor
- **Dual Editing Modes**: Annotate directly on your capture selection (Snipaste-style) and press `↵` to copy in one fluid motion, or open the standalone Editor for polished sharing.
- **Brush & Rectangle Redaction**: Paint naturally with a freehand brush or drag a rectangle using **Blur** (smooth software Gaussian), **Pixelate** (true RGBA area-averaged mosaic), or **Blackout** — with adjustable brush size, strength slider, and click-to-reselect editing.
- **Complete Annotation Kit**: Select/Move (`V`), Arrow (`A`), Text & Badge callouts (`T`), Pixel Measure Ruler (`R`), Rectangle (`S`), Ellipse (`O`), Line (`L`), Freehand Pen/Highlighter (`P`), Spotlight (`H`), Step Counter (`N`), Crop (`C`), and Resize.
- **Backdrop & Frame (`F`)**: Wrap screenshots in clean gradient backdrops, rounded corners, and soft drop shadows in one click.
- **Live Color Inspector & Floating Pins**: Inspect exact pixel `#HEX` values (`Tab` to copy), track `pt` dimensions and zoom, undo/redo freely (`⌘Z` / `⌘⇧Z`), and float always-on-top **Pin** windows as visual references.

### Native Craft & Privacy
- **120Hz ProMotion & Retina Ready**: Crisp 2× canvas rendering, optional 1× Retina downscale on export, and smart `PNG` / `Auto` (PNG or JPEG) format selection.
- **Signed In-App Updates**: Optional seamless updates verified locally with Ed25519 signatures.
- **Offline & Private**: Zero analytics, zero cloud uploads, and full cross-platform support on **macOS 14+** (Universal Apple Silicon + Intel) and **Windows**.

---

## Install

### macOS (Homebrew — Recommended)

```sh
brew tap abcdlsj/tap
brew trust abcdlsj/tap
brew install --cask gaze
```

### Direct Download (macOS & Windows)

Download the latest release from [GitHub Releases](https://github.com/abcdlsj/gaze/releases/latest):
- **macOS (Universal)**: `gaze_<version>_darwin_universal.dmg`
- **Windows (x64)**: `gaze_<version>_windows_amd64.zip`

> **macOS Gatekeeper note**: Gaze is ad-hoc signed. Homebrew installs carry no `com.apple.quarantine` attribute and launch directly. If you downloaded the `.dmg` through a browser and macOS blocks first launch, right-click → **Open** or run:
> ```sh
> xattr -dr com.apple.quarantine /Applications/Gaze.app
> ```

### macOS Permissions

On first launch on macOS, grant permissions in **Preferences → Advanced** (or *System Settings → Privacy & Security*):
1. **Screen Recording** — required to capture screen pixels and windows.
2. **Accessibility** — required for automatic mouse-wheel scrolling during long screenshots.

> **MacBook `F1` tip**: If `F1` adjusts display brightness by default, press `Fn+F1`, enable *"Use F1, F2, etc. keys as standard function keys"* in Keyboard Settings, or rebind it in **Preferences → Hotkeys**.

---

## Keyboard Shortcuts

### Global Capture

| Action | macOS | Windows |
| --- | --- | --- |
| Capture Area / Window | `F1` | `F1` |
| Auto-Scroll Long Capture | `⇧F1` | `Shift+F1` |
| Capture Fullscreen | `⌘⇧3` | `Ctrl+Shift+3` |
| Capture Window (Alt) | `⌘⇧4` | `Ctrl+Shift+4` |
| Open Clipboard in Editor | `⌘⇧V` | `Ctrl+Shift+V` |

### Editor & In-Place Tools

| Key | Action | Key | Action |
| --- | --- | --- | --- |
| `V` | Select / Move | `B` / `X` / `K` | Blur / Pixelate / Blackout |
| `A` | Arrow | `H` | Spotlight |
| `T` | Text / Badge | `N` | Step Counter |
| `R` | Pixel Measure Ruler | `F` | Backdrop & Frame |
| `S` / `O` / `L` | Rectangle / Ellipse / Line | `C` | Crop |
| `P` | Pen / Highlighter | `[` / `]` | Decrease / Increase Size |
| `Tab` | Copy hovered `#HEX` | `⌘Z` / `⌘⇧Z` | Undo / Redo |
| `Space` / Scroll | Cycle overlapping windows | `⌘C` / `↵` | Copy to Clipboard |
| `⌘S` | Save to Folder | `Esc` | Cancel / Dismiss |

---

## Development

Gaze ships two platform-native implementations from this repository:
- **macOS (`macos/`)**: Native Swift / AppKit / ScreenCaptureKit app (shipped as the universal macOS `.dmg` release). Requires **Xcode / Swift** on macOS; build and test via `xcodebuild` or `scripts/package-macos-release.sh`.
- **Windows (`src/` + `src-tauri/`)**: Rust / Tauri v2 + React app (shipped as the Windows `amd64` `.zip` release). Requires **Node.js 22+**, **pnpm**, **Rust (stable)**, and Microsoft C++ Build Tools & WebView2 on Windows.

```sh
pnpm install
pnpm tauri dev
```

Run checks and tests:

```sh
cargo test --manifest-path src-tauri/Cargo.toml
pnpm typecheck
```

Build a release bundle:

```sh
pnpm tauri build
```

---

## Architecture

```text
gaze/
├── macos/                      # Native macOS app (Swift / AppKit / ScreenCaptureKit — macOS release target)
├── src/                        # React + TypeScript + Tailwind v4 frontend (Windows Tauri release target)
│   ├── windows/                # Code-split entry views: Editor, In-Place, Preferences, Pin, Overlay
│   ├── components/             # Toolbars, ToolOptionsBar, Preferences tabs, UpdatePill
│   └── lib/                    # Canvas renderer, blur/pixelate brush engine, hotkeys, Tauri IPC
├── src-tauri/                  # Rust / Tauri v2 backend (Windows release target + shared capture/stitcher crates)
│   ├── icons/                  # App & menu bar template icons (appicon.svg, icns, ico)
│   └── src/
│       ├── macos_overlay.rs    # Pre-warmed AppKit / CoreAnimation capture overlay & loupe
│       ├── macos_window.rs     # Native window framing & 120Hz ProMotion WebView integration
│       ├── capture.rs          # Screen, window & display capture backends
│       ├── scrolling.rs        # Automated scroll driver for long screenshots
│       ├── stitcher.rs         # Edge-weighted vertical image stitching engine
│       ├── updater.rs          # Ed25519-signed seamless in-app updater
│       └── windows.rs          # Reusable WebView pool, editor/pin/preferences lifecycle
├── scripts/                    # macOS packaging & Ed25519 update manifest scripts
└── assets/screenshots/         # Documentation screenshots
```

---

## Releasing

Tagging `vX.Y.Z` triggers [`.github/workflows/release.yml`](.github/workflows/release.yml), which builds the universal macOS `.dmg` and Windows `.zip`, publishes the GitHub Release, and attaches a generated `gaze.rb` Homebrew cask from the real checksum. Copy `gaze.rb` into `abcdlsj/homebrew-tap`'s `Casks/`.

Bump the version in `package.json`, `src-tauri/Cargo.toml`, and `src-tauri/tauri.conf.json` before tagging; the About tab reads it directly from the bundle at runtime.

---

## Feedback & License

Found a bug or have a feature idea? Open an issue on [GitHub Issues](https://github.com/abcdlsj/gaze/issues).

Licensed under the [MIT License](LICENSE).

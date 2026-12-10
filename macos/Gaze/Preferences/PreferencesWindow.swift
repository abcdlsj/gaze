import AppKit
import Carbon
import SwiftUI

@MainActor
final class PreferencesWindowController {
    private var window: NSWindow?
    private let store: SettingsStore

    nonisolated static let windowWidth: CGFloat = 520
    nonisolated static let windowSize = NSSize(width: windowWidth, height: PrefTab.general.preferredHeight)

    init(store: SettingsStore) {
        self.store = store
    }

    func show() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let initialSize = NSSize(width: Self.windowWidth, height: PrefTab.general.preferredHeight)
        let win = NSWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "Gaze Preferences"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.backgroundColor = GazeTheme.windowBgNS

        let rootView = PreferencesRootView(
            store: store,
            onPreferredHeightChange: { [weak win] newHeight in
                guard let win else { return }
                Self.resizeWindowKeepingTopAnchor(win, toContentHeight: newHeight, animated: true)
            }
        )
        let hosting = NSHostingController(rootView: rootView)
        hosting.safeAreaRegions = []
        win.contentViewController = hosting
        win.setContentSize(initialSize)
        win.center()
        self.window = win

        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private static func resizeWindowKeepingTopAnchor(
        _ win: NSWindow,
        toContentHeight contentHeight: CGFloat,
        animated: Bool
    ) {
        let targetContent = NSRect(origin: .zero, size: NSSize(width: windowWidth, height: contentHeight))
        let targetFrameSize = win.frameRect(forContentRect: targetContent).size
        var frame = win.frame
        let dy = targetFrameSize.height - frame.height
        guard abs(dy) > 0.5 else { return }
        frame.origin.y -= dy
        frame.size = targetFrameSize
        win.setFrame(frame, display: true, animate: animated)
    }
}

enum PrefTab: String, CaseIterable, Identifiable {
    case general = "General"
    case hotkeys = "Shortcuts"
    case editor = "Annotation"
    case permissions = "Permissions"
    case about = "About"

    var id: String { rawValue }

    var icon: KubaiIconName {
        switch self {
        case .general: return .settings
        case .hotkeys: return .keyboard
        case .editor: return .palette
        case .permissions: return .shieldCheck
        case .about: return .aperture
        }
    }

    var preferredHeight: CGFloat {
        switch self {
        case .general: return 416
        case .hotkeys: return 312
        case .editor: return 406
        case .permissions: return 296
        case .about: return 330
        }
    }
}

struct PreferencesRootView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: SettingsStore

    @State private var selectedTab: PrefTab
    @State private var hasScreenRecording = PermissionsManager.hasScreenRecording
    @State private var hasAccessibility = PermissionsManager.hasAccessibility
    @State private var previewDarkCanvasOverride: Bool?
    @State private var confirmResetAll = false

    private let onPreferredHeightChange: ((CGFloat) -> Void)?

    init(
        store: SettingsStore,
        initialTab: PrefTab = .general,
        onPreferredHeightChange: ((CGFloat) -> Void)? = nil
    ) {
        self.store = store
        self._selectedTab = State(initialValue: initialTab)
        self.onPreferredHeightChange = onPreferredHeightChange
    }

    var body: some View {
        VStack(spacing: 0) {
            unifiedToolbarHeader

            // Dual-hairline physical seam (Shottr / macOS Pro craft)
            VStack(spacing: 0) {
                Rectangle()
                    .fill(colorScheme == .dark ? Color.black.opacity(0.55) : Color.black.opacity(0.09))
                    .frame(height: 0.75)
                Rectangle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white.opacity(0.75))
                    .frame(height: 0.75)
            }

            // Tab Content Canvas
            Group {
                switch selectedTab {
                case .general:
                    generalSection
                case .hotkeys:
                    hotkeysSection
                case .editor:
                    editorSection
                case .permissions:
                    permissionsSection
                case .about:
                    aboutSection
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(
            width: PreferencesWindowController.windowWidth,
            height: selectedTab.preferredHeight
        )
        .background(
            LinearGradient(
                colors: [GazeTheme.windowBg, GazeTheme.windowBgBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .ignoresSafeArea()
        .onChange(of: selectedTab) { _, tab in
            confirmResetAll = false
            onPreferredHeightChange?(tab.preferredHeight)
            if tab == .permissions {
                refreshPermissions()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermissions()
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.4.1"
    }

    private func refreshPermissions() {
        hasScreenRecording = PermissionsManager.hasScreenRecording
        hasAccessibility = PermissionsManager.hasAccessibility
    }

    // MARK: - Unified Frosted Top Toolbar (Shottr-grade Pro Utility Chrome)

    private var unifiedToolbarHeader: some View {
        ZStack {
            HeaderVibrancyView()
            GazeTheme.headerBg

            // Ultra-subtle top rim highlight in dark mode
            if colorScheme == .dark {
                VStack {
                    Rectangle()
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 0.75)
                    Spacer()
                }
            }

            VStack(spacing: 6) {
                // Quiet title aligned with macOS traffic lights
                Text("Gaze")
                    .font(.system(size: 11.5, weight: .semibold))
                    .tracking(0.1)
                    .foregroundStyle(GazeTheme.inkSecondary)
                    .frame(height: 18)
                    .padding(.top, 7)

                // Centered icon-above-label precision toolbar tabs
                HStack(spacing: 4) {
                    ForEach(PrefTab.allCases) { tab in
                        ToolbarTabButton(
                            tab: tab,
                            isSelected: selectedTab == tab
                        ) {
                            withAnimation(.easeOut(duration: 0.14)) {
                                selectedTab = tab
                            }
                        }
                    }
                }
                .padding(.bottom, 9)
            }
        }
        .frame(height: 82)
    }

    // MARK: - General Tab

    private var generalSection: some View {
        VStack(spacing: 12) {
            // Card 1: Storage & Export Format
            CraftCard {
                VStack(spacing: 0) {
                    // Inline Save Folder Row
                    HStack(spacing: 8) {
                        Text("Save Folder")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GazeTheme.inkPrimary)

                        Spacer(minLength: 6)

                        Button {
                            let url = store.ensureScreenshotsDirectory()
                            NSWorkspace.shared.open(url)
                        } label: {
                            HStack(spacing: 5.5) {
                                KubaiIconView(name: .folderOpen, size: 12, strokeWidth: 1.75)
                                    .foregroundStyle(GazeTheme.accent)
                                Text(abbreviatedPath(store.settings.screenshotsFolder))
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(GazeTheme.inkSecondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 4.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(GazeTheme.controlBg.opacity(colorScheme == .dark ? 0.75 : 0.65))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(GazeTheme.borderSubtle, lineWidth: 0.75)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Click to reveal screenshots folder in Finder")

                        TactileButton(title: "Change…") {
                            chooseFolder()
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10.5)

                    cardDivider

                    // Visual Dual-Card Save Format Selector
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Image Format")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GazeTheme.inkPrimary)

                        HStack(spacing: 8) {
                            FormatOptionTile(
                                title: "PNG",
                                badge: "LOSSLESS",
                                detail: "Crisp pixels & alpha",
                                isSelected: store.settings.saveFormat == .png
                            ) {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    store.settings.saveFormat = .png
                                }
                            }

                            FormatOptionTile(
                                title: "Auto",
                                badge: "SMART",
                                detail: "PNG for UI, JPEG for photos",
                                isSelected: store.settings.saveFormat == .auto
                            ) {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    store.settings.saveFormat = .auto
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 11)
                }
            }

            // Card 2: Capture Behavior
            CraftCard {
                VStack(spacing: 0) {
                    toggleRow(
                        title: "Downscale Retina to 1×",
                        hint: "Export logical 1× pixels",
                        isOn: $store.settings.resizeRetina1x
                    )
                    cardDivider
                    toggleRow(
                        title: "Copy to clipboard on save",
                        hint: "Keep image ready to paste",
                        isOn: $store.settings.copyAfterSave
                    )
                    cardDivider
                    toggleRow(
                        title: "Sound feedback",
                        hint: "Subtle shutter & action cues",
                        isOn: $store.settings.playSound
                    )
                }
            }
        }
    }

    private func toggleRow(title: String, hint: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(GazeTheme.inkPrimary)
                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(GazeTheme.inkTertiary)
            }
            Spacer()
            TactileSwitch(isOn: isOn)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
    }

    // MARK: - Shortcuts Tab

    private var hotkeysSection: some View {
        VStack(spacing: 10) {
            CraftCard {
                VStack(spacing: 0) {
                    hotkeyRow(
                        icon: .crop,
                        title: "Capture Area",
                        hint: "Drag region or snap window",
                        shortcut: $store.settings.hotkeys.captureArea
                    )
                    cardDivider
                    hotkeyRow(
                        icon: .monitor,
                        title: "Capture Fullscreen",
                        hint: "Freeze active display",
                        shortcut: $store.settings.hotkeys.captureFullscreen
                    )
                    cardDivider
                    hotkeyRow(
                        icon: .pin,
                        title: "Pin Clipboard",
                        hint: "Float image above windows",
                        shortcut: $store.settings.hotkeys.openClipboard
                    )
                }
            }

            HStack(spacing: 8) {
                Text("Click a field to record · Esc cancels · ⌫ clears")
                    .font(.system(size: 10.5))
                    .foregroundStyle(GazeTheme.inkTertiary)
                Spacer()
                Button("Reset Defaults") {
                    store.settings.hotkeys = HotkeyConfig()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(GazeTheme.accent)
            }
            .padding(.horizontal, 4)
        }
    }

    private func hotkeyRow(
        icon: KubaiIconName,
        title: String,
        hint: String,
        shortcut: Binding<String>
    ) -> some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(GazeTheme.controlBg.opacity(colorScheme == .dark ? 0.85 : 0.72))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(GazeTheme.borderSubtle, lineWidth: 0.5)
                    )
                    .frame(width: 28, height: 28)
                KubaiIconView(name: icon, size: 13.5, strokeWidth: 1.75)
                    .foregroundStyle(GazeTheme.inkSecondary)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(GazeTheme.inkPrimary)
                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(GazeTheme.inkTertiary)
            }

            Spacer(minLength: 8)

            HotkeyRecorderControl(shortcut: shortcut)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
    }

    // MARK: - Annotation Tab

    private var editorSection: some View {
        VStack(spacing: 12) {
            // Shottr-inspired Optical Wallpaper Studio Preview
            AnnotationStudioPreview(
                colorHex: store.settings.editor.defaultColorHex,
                strokeWidth: store.settings.editor.strokeWidth,
                fontSize: store.settings.editor.fontSize,
                darkCanvas: Binding(
                    get: { previewDarkCanvasOverride ?? (colorScheme == .dark) },
                    set: { previewDarkCanvasOverride = $0 }
                )
            )

            CraftCard {
                VStack(spacing: 0) {
                    // Color Wells
                    HStack(spacing: 10) {
                        Text("Color")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GazeTheme.inkPrimary)
                        Spacer()
                        HStack(spacing: 7) {
                            ForEach(AnnotationColor.palette, id: \.hex) { swatch in
                                let isSelected = store.settings.editor.defaultColorHex
                                    .caseInsensitiveCompare(swatch.hex) == .orderedSame
                                let isWhite = swatch.hex.caseInsensitiveCompare("#FFFFFF") == .orderedSame
                                Button {
                                    withAnimation(.easeOut(duration: 0.14)) {
                                        store.settings.editor.defaultColorHex = swatch.hex
                                    }
                                } label: {
                                    ZStack {
                                        if isSelected {
                                            Circle()
                                                .stroke(
                                                    isWhite ? GazeTheme.inkPrimary.opacity(0.65) : Color(nsColor: swatch.nsColor),
                                                    lineWidth: 1.75
                                                )
                                                .frame(width: 23, height: 23)
                                        }
                                        Circle()
                                            .fill(Color(nsColor: swatch.nsColor))
                                            .overlay(
                                                Circle()
                                                    .fill(
                                                        LinearGradient(
                                                            colors: [Color.white.opacity(0.28), Color.clear],
                                                            startPoint: .top,
                                                            endPoint: .center
                                                        )
                                                    )
                                            )
                                            .overlay(
                                                Circle()
                                                    .stroke(Color.black.opacity(isWhite ? 0.22 : 0.18), lineWidth: 0.6)
                                            )
                                            .frame(width: 16, height: 16)
                                    }
                                    .frame(width: 23, height: 23)
                                    .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .help(swatch.name)
                            }
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)

                    cardDivider

                    // Stroke Width
                    HStack(spacing: 10) {
                        Text("Stroke")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GazeTheme.inkPrimary)
                        Spacer()
                        HStack(spacing: 3) {
                            ForEach([2.0, 3.0, 5.0, 8.0], id: \.self) { w in
                                let active = abs(store.settings.editor.strokeWidth - w) < 0.5
                                Button {
                                    withAnimation(.easeOut(duration: 0.12)) {
                                        store.settings.editor.strokeWidth = w
                                    }
                                } label: {
                                    ZStack {
                                        TactileSegmentPill(active: active)
                                            .frame(width: 34, height: 24)
                                        Capsule()
                                            .fill(active ? GazeTheme.inkPrimary : GazeTheme.inkSecondary.opacity(0.7))
                                            .frame(width: 15, height: min(7.0, max(2.0, w * 0.8)))
                                    }
                                }
                                .buttonStyle(.plain)
                                .help("\(Int(w)) px")
                            }
                        }
                        .padding(2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                .fill(GazeTheme.controlBg)
                        )

                        Text("\(Int(store.settings.editor.strokeWidth)) px")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(GazeTheme.inkSecondary)
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)

                    cardDivider

                    // Font Size
                    HStack(spacing: 10) {
                        Text("Text Size")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GazeTheme.inkPrimary)
                        Spacer()
                        HStack(spacing: 3) {
                            ForEach([(label: "S", size: 13.0), (label: "M", size: 16.0), (label: "L", size: 22.0), (label: "XL", size: 30.0)], id: \.size) { item in
                                let active = abs(store.settings.editor.fontSize - item.size) < 1.0
                                Button {
                                    withAnimation(.easeOut(duration: 0.12)) {
                                        store.settings.editor.fontSize = item.size
                                    }
                                } label: {
                                    ZStack {
                                        TactileSegmentPill(active: active)
                                            .frame(width: 34, height: 24)
                                        Text(item.label)
                                            .font(.system(size: 11, weight: active ? .semibold : .medium))
                                            .foregroundStyle(active ? GazeTheme.inkPrimary : GazeTheme.inkSecondary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                .fill(GazeTheme.controlBg)
                        )

                        Text("\(Int(store.settings.editor.fontSize)) pt")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(GazeTheme.inkSecondary)
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                }
            }
        }
    }

    // MARK: - Permissions Tab

    private var permissionsSection: some View {
        VStack(spacing: 10) {
            CraftCard {
                VStack(spacing: 0) {
                    permissionRow(
                        title: "Screen Recording",
                        hint: "Required by ScreenCaptureKit to capture pixels and snap windows.",
                        granted: hasScreenRecording,
                        isOptional: false
                    ) {
                        PermissionsManager.openScreenRecordingSettings()
                    }

                    cardDivider

                    permissionRow(
                        title: "Accessibility",
                        hint: "Optional — reserved for upcoming scrolling capture auto-scroll.",
                        granted: hasAccessibility,
                        isOptional: true
                    ) {
                        PermissionsManager.openAccessibilitySettings()
                    }
                }
            }

            HStack {
                Text("Refreshes automatically when returning to Gaze")
                    .font(.system(size: 10.5))
                    .foregroundStyle(GazeTheme.inkTertiary)
                Spacer()
                Button("Refresh") {
                    refreshPermissions()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(GazeTheme.accent)
            }
            .padding(.horizontal, 4)
        }
    }

    private func permissionRow(
        title: String,
        hint: String,
        granted: Bool,
        isOptional: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let tone: Color = granted
            ? GazeTheme.statusGranted
            : (isOptional ? GazeTheme.inkSecondary : GazeTheme.statusPending)

        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tone.opacity(colorScheme == .dark ? 0.16 : 0.11))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(tone.opacity(0.22), lineWidth: 0.5)
                    )
                    .frame(width: 32, height: 32)
                KubaiIconView(name: granted ? .shieldCheck : .shieldAlert, size: 15.5, strokeWidth: 1.75)
                    .foregroundStyle(tone)
            }

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GazeTheme.inkPrimary)

                    HStack(spacing: 4) {
                        Circle()
                            .fill(tone)
                            .frame(width: 5, height: 5)
                        Text(granted ? "Granted" : (isOptional ? "Optional" : "Required"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(tone)
                    }
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(tone.opacity(colorScheme == .dark ? 0.16 : 0.11))
                    )
                }

                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(GazeTheme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if !granted {
                TactileButton(title: "Open Settings", action: action)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12.5)
    }

    // MARK: - About Tab

    private var aboutSection: some View {
        VStack(spacing: 12) {
            CraftCard {
                HStack(spacing: 14) {
                    ZStack {
                        // Subtle concentric optical halo
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        GazeTheme.accent.opacity(colorScheme == .dark ? 0.24 : 0.14),
                                        Color.clear
                                    ],
                                    center: .center,
                                    startRadius: 6,
                                    endRadius: 34
                                )
                            )
                            .frame(width: 64, height: 64)
                        GazeMiniMark(size: 46)
                    }
                    .frame(width: 54, height: 54)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            Text("Gaze")
                                .font(.system(size: 16, weight: .semibold))
                                .tracking(-0.2)
                                .foregroundStyle(GazeTheme.inkPrimary)
                            Text("v\(appVersion)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(GazeTheme.inkSecondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(GazeTheme.controlBg)
                                )
                                .overlay(
                                    Capsule()
                                        .stroke(GazeTheme.borderSubtle, lineWidth: 0.5)
                                )
                        }
                        Text("Precision screenshot & annotation for macOS 14+.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(GazeTheme.inkSecondary)
                        Text("Native Swift · AppKit · ScreenCaptureKit")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(GazeTheme.inkTertiary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
            }

            CraftCard {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("Settings File")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GazeTheme.inkPrimary)
                            Text(abbreviatedPath(SettingsStore.defaultFileURL.path))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(GazeTheme.inkTertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 8)
                        TactileButton(title: "Reveal") {
                            let url = SettingsStore.defaultFileURL
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)

                    cardDivider

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("Reset Preferences")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GazeTheme.inkPrimary)
                            Text("Restore all settings and shortcuts to defaults")
                                .font(.system(size: 10.5))
                                .foregroundStyle(GazeTheme.inkTertiary)
                        }
                        Spacer(minLength: 8)
                        if confirmResetAll {
                            HStack(spacing: 6) {
                                TactileButton(title: "Cancel") {
                                    confirmResetAll = false
                                }
                                DestructiveActionButton(title: "Confirm Reset") {
                                    store.settings = AppSettings()
                                    confirmResetAll = false
                                }
                            }
                        } else {
                            TactileButton(title: "Reset…") {
                                confirmResetAll = true
                            }
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    // MARK: - Helpers

    private var cardDivider: some View {
        Rectangle()
            .fill(GazeTheme.borderSubtle)
            .frame(height: 0.75)
            .padding(.leading, 13)
    }

    private func abbreviatedPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            store.settings.screenshotsFolder = url.path
        }
    }
}

// MARK: - Unified Top Toolbar Components

private struct HeaderVibrancyView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .headerView
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct ToolbarTabButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let tab: PrefTab
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3.5) {
                KubaiIconView(name: tab.icon, size: 17.5, strokeWidth: isSelected ? 1.85 : 1.55)
                    .foregroundStyle(isSelected ? GazeTheme.accent : GazeTheme.inkSecondary)

                Text(tab.rawValue)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? GazeTheme.inkPrimary : GazeTheme.inkSecondary)
            }
            .frame(width: 82, height: 46)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? (colorScheme == .dark
                                ? AnyShapeStyle(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.13), Color.white.opacity(0.07)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                : AnyShapeStyle(
                                    LinearGradient(
                                        colors: [Color.white, Color(red: 0.975, green: 0.978, blue: 0.99)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                ))
                            : AnyShapeStyle(isHovered ? Color(nsColor: GazeTheme.hoverFillNS) : Color.clear)
                    )
                    .shadow(
                        color: isSelected
                            ? (colorScheme == .dark ? Color.black.opacity(0.32) : Color.black.opacity(0.07))
                            : .clear,
                        radius: isSelected ? 2.5 : 0,
                        x: 0,
                        y: isSelected ? 1 : 0
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color.white.opacity(0.18), Color.white.opacity(0.05)]
                                    : [Color.black.opacity(0.06), Color.black.opacity(0.10)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            : LinearGradient(colors: [.clear], startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Anodized / Porcelain Crafted Surfaces & Controls

private struct CraftCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(GazeTheme.cardBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color.white.opacity(0.14), Color.white.opacity(0.04)]
                                : [Color.black.opacity(0.065), Color.black.opacity(0.085)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
            )
            .shadow(
                color: colorScheme == .dark ? Color.black.opacity(0.28) : Color.black.opacity(0.045),
                radius: colorScheme == .dark ? 5 : 3,
                x: 0,
                y: colorScheme == .dark ? 2 : 1.2
            )
    }
}

private struct FormatOptionTile: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let badge: String
    let detail: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3.5) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GazeTheme.inkPrimary)

                    Text(badge)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .tracking(0.3)
                        .foregroundStyle(isSelected ? GazeTheme.accent : GazeTheme.inkTertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule()
                                .fill(isSelected ? GazeTheme.accent.opacity(colorScheme == .dark ? 0.20 : 0.12) : GazeTheme.controlBg)
                        )

                    Spacer()

                    ZStack {
                        Circle()
                            .stroke(
                                isSelected ? GazeTheme.accent : GazeTheme.borderStrong,
                                lineWidth: isSelected ? 1.5 : 1
                            )
                            .frame(width: 14, height: 14)
                        if isSelected {
                            Circle()
                                .fill(GazeTheme.accent)
                                .frame(width: 7.5, height: 7.5)
                        }
                    }
                }

                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(GazeTheme.inkSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10.5)
            .padding(.vertical, 8.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? GazeTheme.accent.opacity(colorScheme == .dark ? 0.13 : 0.065)
                            : (isHovered
                                ? GazeTheme.controlBg.opacity(0.85)
                                : GazeTheme.controlBg.opacity(colorScheme == .dark ? 0.52 : 0.45))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        isSelected ? GazeTheme.accent.opacity(0.72) : GazeTheme.borderSubtle,
                        lineWidth: isSelected ? 1.15 : 0.75
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct TactileSwitch: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(
                        isOn
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: [GazeTheme.accent, GazeTheme.accentStrong],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            : AnyShapeStyle(
                                colorScheme == .dark
                                    ? Color.white.opacity(0.14)
                                    : Color.black.opacity(0.14)
                            )
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(
                                isOn ? Color.white.opacity(0.18) : Color.black.opacity(colorScheme == .dark ? 0.35 : 0.08),
                                lineWidth: 0.5
                            )
                    )
                    .frame(width: 32, height: 18)

                Circle()
                    .fill(Color.white)
                    .shadow(color: Color.black.opacity(0.24), radius: 1.5, x: 0, y: 0.8)
                    .frame(width: 14, height: 14)
                    .padding(2)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct TactileSegmentPill: View {
    @Environment(\.colorScheme) private var colorScheme
    let active: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
            .fill(
                active
                    ? (colorScheme == .dark ? Color(red: 0.22, green: 0.22, blue: 0.26) : Color.white)
                    : Color.clear
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .strokeBorder(
                        active
                            ? (colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08))
                            : Color.clear,
                        lineWidth: 0.6
                    )
            )
            .shadow(
                color: active ? Color.black.opacity(colorScheme == .dark ? 0.28 : 0.09) : .clear,
                radius: 1.5,
                x: 0,
                y: 0.7
            )
    }
}

private struct TactileButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(GazeTheme.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            colorScheme == .dark
                                ? LinearGradient(
                                    colors: isHovered
                                        ? [Color.white.opacity(0.15), Color.white.opacity(0.10)]
                                        : [Color.white.opacity(0.10), Color.white.opacity(0.06)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                : LinearGradient(
                                    colors: isHovered
                                        ? [Color(red: 0.96, green: 0.965, blue: 0.98), Color(red: 0.93, green: 0.935, blue: 0.955)]
                                        : [Color.white, Color(red: 0.97, green: 0.972, blue: 0.982)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color.white.opacity(0.18), Color.white.opacity(0.06)]
                                    : [Color.black.opacity(0.10), Color.black.opacity(0.16)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.7
                        )
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.05), radius: 1, x: 0, y: 0.7)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct DestructiveActionButton: View {
    let title: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(GazeTheme.destructive.opacity(isHovered ? 0.9 : 1.0))
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct GazeMiniMark: View {
    let size: CGFloat

    var body: some View {
        let radius = size * 0.24
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.16, green: 0.17, blue: 0.21), Color(red: 0.08, green: 0.09, blue: 0.12)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.white.opacity(0.06)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.85
                        )
                )
                .shadow(color: Color.black.opacity(0.24), radius: 4, x: 0, y: 2)

            KubaiIconView(name: .aperture, size: size * 0.56, strokeWidth: 1.75)
                .foregroundStyle(Color.white.opacity(0.95))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Shottr-Style Optical Wallpaper Backdrop Preview

/// Miniature floating screenshot framed over a Shottr-inspired aurora backdrop,
/// previewing annotation color, stroke weight, and text size live.
private struct AnnotationStudioPreview: View {
    let colorHex: String
    let strokeWidth: CGFloat
    let fontSize: CGFloat
    @Binding var darkCanvas: Bool

    private var strokeColor: Color {
        Color(nsColor: NSColor(hex: colorHex) ?? .systemRed)
    }

    private var isWhiteInk: Bool {
        colorHex.caseInsensitiveCompare("#FFFFFF") == .orderedSame
    }

    var body: some View {
        ZStack {
            // Shottr signature optical gradient wallpaper backdrop
            LinearGradient(
                colors: darkCanvas
                    ? [
                        Color(red: 0.08, green: 0.11, blue: 0.19),
                        Color(red: 0.12, green: 0.11, blue: 0.22),
                        Color(red: 0.09, green: 0.10, blue: 0.14)
                    ]
                    : [
                        Color(red: 0.83, green: 0.89, blue: 0.98),
                        Color(red: 0.90, green: 0.88, blue: 0.97),
                        Color(red: 0.95, green: 0.90, blue: 0.94)
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Soft radial optical sheen
            RadialGradient(
                colors: [
                    (darkCanvas ? Color(red: 0.32, green: 0.50, blue: 0.96) : Color.white)
                        .opacity(darkCanvas ? 0.22 : 0.45),
                    Color.clear
                ],
                center: .topLeading,
                startRadius: 10,
                endRadius: 240
            )

            // Floating miniature app window screenshot
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(darkCanvas ? Color(red: 0.12, green: 0.125, blue: 0.15) : Color.white)
                    .shadow(color: Color.black.opacity(darkCanvas ? 0.48 : 0.16), radius: 12, x: 0, y: 6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                darkCanvas ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                                lineWidth: 0.75
                            )
                    )

                // Subtle mock UI chrome & skeleton inside the miniature screenshot
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4.5) {
                        Circle().fill(Color.red.opacity(0.75)).frame(width: 6, height: 6)
                        Circle().fill(Color.yellow.opacity(0.80)).frame(width: 6, height: 6)
                        Circle().fill(Color.green.opacity(0.75)).frame(width: 6, height: 6)
                        Spacer()
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(darkCanvas ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                            .frame(width: 64, height: 5)
                        Spacer()
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 20)
                    .background(
                        (darkCanvas ? Color.white.opacity(0.03) : Color.black.opacity(0.025))
                    )

                    Rectangle()
                        .fill(darkCanvas ? Color.white.opacity(0.07) : Color.black.opacity(0.06))
                        .frame(height: 0.5)

                    // Subtle skeleton lines behind annotations
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 5) {
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(darkCanvas ? Color.white.opacity(0.09) : Color.black.opacity(0.07))
                                .frame(width: 56, height: 6)
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(darkCanvas ? Color.white.opacity(0.06) : Color.black.opacity(0.045))
                                .frame(width: 72, height: 5)
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(darkCanvas ? Color.white.opacity(0.05) : Color.black.opacity(0.04))
                                .frame(width: 44, height: 5)
                        }
                        .padding(.leading, 8)
                        Spacer()
                        RoundedRectangle(cornerRadius: 5)
                            .fill(darkCanvas ? Color.white.opacity(0.05) : Color.black.opacity(0.035))
                            .frame(width: 104, height: 42)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 14)

                    Spacer()
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                // Live vector annotations overlaid on the floating screenshot
                HStack(spacing: 20) {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(strokeColor, lineWidth: strokeWidth)
                            .frame(width: 86, height: 38)
                        ZStack {
                            Circle()
                                .fill(strokeColor)
                                .frame(width: 17, height: 17)
                                .shadow(color: Color.black.opacity(0.22), radius: 2, x: 0, y: 1)
                            Text("1")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(isWhiteInk ? Color.black : Color.white)
                        }
                        .offset(x: -7, y: -7)
                    }

                    Canvas { ctx, size in
                        let start = CGPoint(x: 3, y: size.height * 0.62)
                        let end = CGPoint(x: size.width - 6, y: size.height * 0.38)
                        var path = Path()
                        path.move(to: start)
                        path.addLine(to: end)
                        ctx.stroke(path, with: .color(strokeColor), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))

                        let angle = atan2(end.y - start.y, end.x - start.x)
                        let headLen: CGFloat = max(8.5, strokeWidth * 2.3)
                        var head = Path()
                        head.move(to: end)
                        head.addLine(to: CGPoint(x: end.x - headLen * cos(angle - .pi / 6), y: end.y - headLen * sin(angle - .pi / 6)))
                        head.move(to: end)
                        head.addLine(to: CGPoint(x: end.x - headLen * cos(angle + .pi / 6), y: end.y - headLen * sin(angle + .pi / 6)))
                        ctx.stroke(head, with: .color(strokeColor), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
                    }
                    .frame(width: 62, height: 34)

                    Text("Gaze")
                        .font(.system(size: min(24, fontSize), weight: .semibold))
                        .foregroundStyle(strokeColor)
                        .frame(width: 90, alignment: .center)
                        .shadow(
                            color: isWhiteInk && !darkCanvas ? Color.black.opacity(0.38) : .clear,
                            radius: 2,
                            x: 0,
                            y: 1
                        )
                }
                .padding(.top, 16)
                .padding(.horizontal, 16)
            }
            .frame(width: 344, height: 92)

            // Frosted Backdrop Light/Dark Toggle Pill
            VStack {
                HStack {
                    Spacer()
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            darkCanvas.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(darkCanvas ? Color.white.opacity(0.88) : Color(red: 0.16, green: 0.18, blue: 0.24))
                                .frame(width: 5.5, height: 5.5)
                            Text(darkCanvas ? "Dark" : "Light")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(darkCanvas ? Color.white.opacity(0.88) : Color(red: 0.18, green: 0.20, blue: 0.26))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(darkCanvas ? Color.black.opacity(0.36) : Color.white.opacity(0.72))
                        )
                        .overlay(
                            Capsule()
                                .stroke(darkCanvas ? Color.white.opacity(0.16) : Color.black.opacity(0.08), lineWidth: 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Switch preview backdrop between Light and Dark")
                }
                .padding(8)
                Spacer()
            }
        }
        .frame(height: 124)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    darkCanvas ? Color.white.opacity(0.14) : Color.black.opacity(0.09),
                    lineWidth: 0.75
                )
        )
        .shadow(color: Color.black.opacity(darkCanvas ? 0.26 : 0.05), radius: 4, x: 0, y: 1.5)
    }
}

// MARK: - Physical Sculpted Keycap Recorder

/// Interactive macOS sculpted keycap shortcut recorder (click to record, Esc to cancel, Delete to clear).
private struct HotkeyRecorderControl: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var shortcut: String
    @State private var isRecording = false
    @State private var isHovered = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 4) {
            if !shortcut.isEmpty && !isRecording && isHovered {
                Button {
                    shortcut = ""
                } label: {
                    KubaiIconView(name: .close, size: 10, strokeWidth: 2)
                        .foregroundStyle(GazeTheme.inkTertiary)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(GazeTheme.controlBg))
                }
                .buttonStyle(.plain)
                .help("Clear shortcut")
                .transition(.opacity)
            }

            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                HStack(spacing: 4) {
                    if isRecording {
                        Circle()
                            .fill(GazeTheme.accent)
                            .frame(width: 5.5, height: 5.5)
                        Text("Press keys…")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(GazeTheme.accentStrong)
                    } else if shortcut.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text("Record")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(GazeTheme.inkTertiary)
                    } else {
                        ForEach(Self.displayTokens(for: shortcut), id: \.self) { token in
                            SculptedKeycap(label: token)
                        }
                    }
                }
                .padding(.horizontal, 6.5)
                .frame(minWidth: 92, minHeight: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .fill(
                            isRecording
                                ? GazeTheme.accent.opacity(colorScheme == .dark ? 0.16 : 0.10)
                                : GazeTheme.controlBg.opacity(isHovered ? 1.0 : (colorScheme == .dark ? 0.85 : 0.72))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .stroke(
                            isRecording ? GazeTheme.accent.opacity(0.75) : GazeTheme.borderSubtle,
                            lineWidth: isRecording ? 1.25 : 0.75
                        )
                )
            }
            .buttonStyle(.plain)
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc cancels
                stopRecording()
                return nil
            }
            if event.keyCode == 51 || event.keyCode == 117 { // Delete / Forward Delete clears
                shortcut = ""
                stopRecording()
                return nil
            }
            if let formatted = Self.formatEvent(event) {
                shortcut = formatted
                stopRecording()
            }
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private static func displayTokens(for raw: String) -> [String] {
        raw.split(separator: "+").map { part in
            let token = part.trimmingCharacters(in: .whitespaces).lowercased()
            switch token {
            case "cmd", "command", "commandorcontrol", "meta", "super": return "⌘"
            case "shift": return "⇧"
            case "alt", "option", "opt": return "⌥"
            case "ctrl", "control": return "⌃"
            default: return token.uppercased()
            }
        }
    }

    private static func formatEvent(_ event: NSEvent) -> String? {
        guard let keyName = keyNameForCode(event.keyCode) else { return nil }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isFunctionKey = keyName.hasPrefix("F") && keyName.count >= 2

        if !isFunctionKey && flags.intersection([.command, .control, .option, .shift]).isEmpty {
            return nil
        }

        var parts: [String] = []
        if flags.contains(.control) { parts.append("Ctrl") }
        if flags.contains(.option) { parts.append("Alt") }
        if flags.contains(.shift) { parts.append("Shift") }
        if flags.contains(.command) { parts.append("Cmd") }
        parts.append(keyName)
        return parts.joined(separator: "+")
    }

    private static func keyNameForCode(_ code: UInt16) -> String? {
        switch Int(code) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return nil
        }
    }
}

private struct SculptedKeycap: View {
    @Environment(\.colorScheme) private var colorScheme
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(GazeTheme.inkPrimary)
            .frame(minWidth: 20, minHeight: 20)
            .padding(.horizontal, 4.5)
            .background(
                ZStack {
                    // Physical bottom keycap lip
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(colorScheme == .dark ? Color.black.opacity(0.65) : Color.black.opacity(0.14))
                        .offset(y: 1.25)

                    // Sculpted top face
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(
                            colorScheme == .dark
                                ? LinearGradient(
                                    colors: [Color(red: 0.24, green: 0.245, blue: 0.28), Color(red: 0.17, green: 0.175, blue: 0.205)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                : LinearGradient(
                                    colors: [Color.white, Color(red: 0.945, green: 0.95, blue: 0.965)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                        )
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color.white.opacity(0.22), Color.white.opacity(0.05)]
                                : [Color.white.opacity(0.90), Color.black.opacity(0.12)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.65
                    )
            )
    }
}

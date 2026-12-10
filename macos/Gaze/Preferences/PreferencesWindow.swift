import AppKit
import Carbon
import SwiftUI

@MainActor
final class PreferencesWindowController {
    private var window: NSWindow?
    private let store: SettingsStore

    nonisolated static let windowSize = NSSize(width: 620, height: 440)

    init(store: SettingsStore) {
        self.store = store
    }

    func show() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let size = Self.windowSize
        let win = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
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

        let rootView = PreferencesRootView(store: store)
        let hosting = NSHostingController(rootView: rootView)
        hosting.safeAreaRegions = []
        win.contentViewController = hosting
        win.setContentSize(size)
        win.center()
        self.window = win

        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
        case .editor: return .sliders
        case .permissions: return .shieldCheck
        case .about: return .info
        }
    }

    var subtitle: String {
        switch self {
        case .general: return "Storage location, export format, and capture behavior"
        case .hotkeys: return "Global shortcuts work across all Spaces and full-screen apps"
        case .editor: return "Default color, stroke weight, and typography for new captures"
        case .permissions: return "macOS privacy access required for screen capture"
        case .about: return "Fast, native macOS screenshot and annotation tool"
        }
    }

    /// Subtle macOS-native squircle icon badge tint (Shottr / Sequoia craft palette).
    var badgeColor: Color {
        switch self {
        case .general: return Color(red: 0.28, green: 0.45, blue: 0.90)
        case .hotkeys: return Color(red: 0.86, green: 0.50, blue: 0.12)
        case .editor: return Color(red: 0.87, green: 0.28, blue: 0.37)
        case .permissions: return Color(red: 0.16, green: 0.64, blue: 0.42)
        case .about: return Color(red: 0.42, green: 0.43, blue: 0.48)
        }
    }

    var preferredHeight: CGFloat {
        PreferencesWindowController.windowSize.height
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

    init(
        store: SettingsStore,
        initialTab: PrefTab = .general
    ) {
        self.store = store
        self._selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar

            Rectangle()
                .fill(GazeTheme.borderSubtle)
                .frame(width: 1)

            detailPane
        }
        .frame(
            width: PreferencesWindowController.windowSize.width,
            height: PreferencesWindowController.windowSize.height
        )
        .background(GazeTheme.windowBg)
        .ignoresSafeArea()
        .onChange(of: selectedTab) { _, tab in
            confirmResetAll = false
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

    // MARK: - Frosted macOS Sidebar

    private var sidebar: some View {
        ZStack {
            SidebarVibrancyView()
            GazeTheme.sidebarBg

            VStack(alignment: .leading, spacing: 0) {
                // Breathing room for macOS traffic lights (× - +)
                Color.clear
                    .frame(height: 40)

                VStack(spacing: 2.5) {
                    ForEach(PrefTab.allCases) { tab in
                        SidebarNavItem(
                            tab: tab,
                            isSelected: selectedTab == tab
                        ) {
                            withAnimation(.easeOut(duration: 0.14)) {
                                selectedTab = tab
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)

                Spacer()

                Rectangle()
                    .fill(GazeTheme.borderSubtle)
                    .frame(height: 1)
                    .padding(.horizontal, 12)

                // Quiet brand lockup at sidebar footer
                HStack(spacing: 9) {
                    GazeMiniMark(size: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Gaze")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(GazeTheme.inkPrimary)
                        Text("v\(appVersion)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(GazeTheme.inkTertiary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
        .frame(width: 178)
    }

    // MARK: - Detail Pane

    private var detailPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Clean page header
            VStack(alignment: .leading, spacing: 3) {
                Text(selectedTab == .about ? "About Gaze" : selectedTab.rawValue)
                    .font(.system(size: 16.5, weight: .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(GazeTheme.inkPrimary)
                Text(selectedTab.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(GazeTheme.inkSecondary)
            }
            .padding(.top, 22)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)

            // Tab body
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
            .padding(.horizontal, 24)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GazeTheme.windowBg)
    }

    // MARK: - General Tab

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                SectionLabel("Storage & Export")

                SettingsCard {
                    VStack(spacing: 0) {
                        // Screenshots Folder
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 8) {
                                Text("Screenshots Folder")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(GazeTheme.inkPrimary)
                                Spacer()
                                SubtleActionButton(title: "Change…") {
                                    chooseFolder()
                                }
                            }

                            Button {
                                let url = store.ensureScreenshotsDirectory()
                                NSWorkspace.shared.open(url)
                            } label: {
                                HStack(spacing: 7) {
                                    KubaiIconView(name: .folderOpen, size: 12.5, strokeWidth: 1.7)
                                        .foregroundStyle(GazeTheme.inkSecondary)
                                    Text(abbreviatedPath(store.settings.screenshotsFolder))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(GazeTheme.inkSecondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 4)
                                    Text("Reveal")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(GazeTheme.inkTertiary)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                        .fill(GazeTheme.controlBg.opacity(0.65))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                        .stroke(GazeTheme.borderSubtle, lineWidth: 0.75)
                                )
                            }
                            .buttonStyle(.plain)
                            .help("Reveal screenshots folder in Finder")
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)

                        cardDivider

                        // Save Format
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Save Format")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(GazeTheme.inkPrimary)
                                Text(store.settings.saveFormat == .png
                                     ? "Always save lossless PNG files"
                                     : "Auto-pick PNG or JPEG by image content")
                                    .font(.system(size: 11))
                                    .foregroundStyle(GazeTheme.inkSecondary)
                            }
                            Spacer(minLength: 8)
                            SegmentedFormatControl(selection: $store.settings.saveFormat)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9.5)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                SectionLabel("Behavior")

                SettingsCard {
                    VStack(spacing: 0) {
                        toggleRow(
                            title: "Downscale Retina to 1×",
                            subtitle: "Export logical 1× pixels instead of 2× Retina",
                            isOn: $store.settings.resizeRetina1x
                        )
                        cardDivider
                        toggleRow(
                            title: "Copy to clipboard on save",
                            subtitle: "Also place the image on the clipboard when saving",
                            isOn: $store.settings.copyAfterSave
                        )
                        cardDivider
                        toggleRow(
                            title: "Sound feedback",
                            subtitle: "Play a subtle cue after copy, save, or pin",
                            isOn: $store.settings.playSound
                        )
                    }
                }
            }
        }
    }

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(GazeTheme.inkPrimary)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(GazeTheme.inkSecondary)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(GazeTheme.accent)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
    }

    // MARK: - Shortcuts Tab

    private var hotkeysSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                SectionLabel("Global Hotkeys")

                SettingsCard {
                    VStack(spacing: 0) {
                        hotkeyRow(
                            icon: .crop,
                            title: "Capture Area & Annotate",
                            subtitle: "Snap windows or drag to select region",
                            shortcut: $store.settings.hotkeys.captureArea
                        )
                        cardDivider
                        hotkeyRow(
                            icon: .monitor,
                            title: "Capture Fullscreen",
                            subtitle: "Freeze active display immediately",
                            shortcut: $store.settings.hotkeys.captureFullscreen
                        )
                        cardDivider
                        hotkeyRow(
                            icon: .pin,
                            title: "Pin Clipboard Image",
                            subtitle: "Float clipboard image on screen",
                            shortcut: $store.settings.hotkeys.openClipboard
                        )
                    }
                }
            }

            HStack(spacing: 8) {
                Text("Click a field to record · Esc cancels · Delete clears")
                    .font(.system(size: 11))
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
        subtitle: String,
        shortcut: Binding<String>
    ) -> some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(GazeTheme.controlBg.opacity(0.85))
                    .frame(width: 28, height: 28)
                KubaiIconView(name: icon, size: 14, strokeWidth: 1.7)
                    .foregroundStyle(GazeTheme.inkSecondary)
            }

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(GazeTheme.inkPrimary)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(GazeTheme.inkSecondary)
            }
            Spacer(minLength: 8)
            HotkeyRecorderControl(shortcut: shortcut)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10.5)
    }

    // MARK: - Annotation Tab

    private var editorSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Live miniature studio preview
            AnnotationStylePreviewCard(
                colorHex: store.settings.editor.defaultColorHex,
                strokeWidth: store.settings.editor.strokeWidth,
                fontSize: store.settings.editor.fontSize,
                darkCanvas: Binding(
                    get: { previewDarkCanvasOverride ?? (colorScheme == .dark) },
                    set: { previewDarkCanvasOverride = $0 }
                )
            )

            VStack(alignment: .leading, spacing: 5) {
                SectionLabel("Default Style")

                SettingsCard {
                    VStack(spacing: 0) {
                        // Default Color
                        HStack(spacing: 10) {
                            Text("Accent Color")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GazeTheme.inkPrimary)
                            Spacer()
                            HStack(spacing: 6) {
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
                                                        isWhite ? GazeTheme.inkPrimary.opacity(0.6) : Color(nsColor: swatch.nsColor),
                                                        lineWidth: 1.75
                                                    )
                                                    .frame(width: 22, height: 22)
                                            }
                                            Circle()
                                                .fill(Color(nsColor: swatch.nsColor))
                                                .frame(width: 15.5, height: 15.5)
                                                .overlay(
                                                    Circle()
                                                        .stroke(Color.black.opacity(isWhite ? 0.22 : 0.14), lineWidth: 0.75)
                                                )
                                        }
                                        .frame(width: 22, height: 22)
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

                        // Default Stroke Width
                        HStack(spacing: 10) {
                            Text("Stroke Width")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GazeTheme.inkPrimary)
                            Spacer()
                            HStack(spacing: 4) {
                                ForEach([2.0, 3.0, 5.0, 8.0], id: \.self) { w in
                                    let active = abs(store.settings.editor.strokeWidth - w) < 0.5
                                    Button {
                                        withAnimation(.easeOut(duration: 0.12)) {
                                            store.settings.editor.strokeWidth = w
                                        }
                                    } label: {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(active ? GazeTheme.cardBg : Color.clear)
                                                .shadow(color: active ? Color.black.opacity(0.08) : .clear, radius: 1.5, x: 0, y: 0.5)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                        .stroke(active ? GazeTheme.borderSubtle : Color.clear, lineWidth: 0.75)
                                                )
                                                .frame(width: 30, height: 24)
                                            Capsule()
                                                .fill(active ? GazeTheme.inkPrimary : GazeTheme.inkSecondary.opacity(0.75))
                                                .frame(width: 14, height: min(7.5, max(2.0, w * 0.85)))
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .help("\(Int(w)) px")
                                }
                            }
                            .padding(2.5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(GazeTheme.controlBg)
                            )

                            Text("\(Int(store.settings.editor.strokeWidth)) px")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(GazeTheme.inkSecondary)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(width: 40, alignment: .trailing)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9)

                        cardDivider

                        // Default Font Size
                        HStack(spacing: 10) {
                            Text("Font Size")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GazeTheme.inkPrimary)
                            Spacer()
                            HStack(spacing: 4) {
                                ForEach([(label: "S", size: 13.0), (label: "M", size: 16.0), (label: "L", size: 22.0), (label: "XL", size: 30.0)], id: \.size) { item in
                                    let active = abs(store.settings.editor.fontSize - item.size) < 1.0
                                    Button {
                                        withAnimation(.easeOut(duration: 0.12)) {
                                            store.settings.editor.fontSize = item.size
                                        }
                                    } label: {
                                        Text(item.label)
                                            .font(.system(size: 11, weight: active ? .semibold : .medium))
                                            .foregroundStyle(active ? GazeTheme.inkPrimary : GazeTheme.inkSecondary)
                                            .frame(width: 30, height: 24)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .fill(active ? GazeTheme.cardBg : Color.clear)
                                                    .shadow(color: active ? Color.black.opacity(0.08) : .clear, radius: 1.5, x: 0, y: 0.5)
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .stroke(active ? GazeTheme.borderSubtle : Color.clear, lineWidth: 0.75)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(2.5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(GazeTheme.controlBg)
                            )

                            Text("\(Int(store.settings.editor.fontSize)) pt")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(GazeTheme.inkSecondary)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(width: 40, alignment: .trailing)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9)
                    }
                }
            }
        }
    }

    // MARK: - Permissions Tab

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                SectionLabel("System Access")

                SettingsCard {
                    VStack(spacing: 0) {
                        permissionRow(
                            title: "Screen Recording",
                            subtitle: "Required by ScreenCaptureKit to capture pixels and snap windows.",
                            granted: hasScreenRecording,
                            isOptional: false
                        ) {
                            PermissionsManager.openScreenRecordingSettings()
                        }

                        cardDivider

                        permissionRow(
                            title: "Accessibility",
                            subtitle: "Optional — reserved for upcoming scrolling capture auto-scroll.",
                            granted: hasAccessibility,
                            isOptional: true
                        ) {
                            PermissionsManager.openAccessibilitySettings()
                        }
                    }
                }
            }

            HStack {
                Text("Status refreshes automatically when returning to Gaze.")
                    .font(.system(size: 11))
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
        subtitle: String,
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
                    .fill(tone.opacity(0.12))
                    .frame(width: 32, height: 32)
                KubaiIconView(name: granted ? .shieldCheck : .shieldAlert, size: 16, strokeWidth: 1.75)
                    .foregroundStyle(tone)
            }

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GazeTheme.inkPrimary)
                    Text(granted ? "Granted" : (isOptional ? "Optional" : "Required"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tone)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule()
                                .fill(tone.opacity(0.12))
                        )
                }
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(GazeTheme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if !granted {
                SubtleActionButton(title: "Open Settings", action: action)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
    }

    // MARK: - About Tab

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                HStack(spacing: 14) {
                    GazeMiniMark(size: 46)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            Text("Gaze")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(GazeTheme.inkPrimary)
                            Text("v\(appVersion)")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(GazeTheme.inkSecondary)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(GazeTheme.controlBg)
                                )
                        }
                        Text("Built with Swift, AppKit & ScreenCaptureKit for macOS 14+.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(GazeTheme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
            }

            VStack(alignment: .leading, spacing: 5) {
                SectionLabel("Configuration")

                SettingsCard {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Settings File")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(GazeTheme.inkPrimary)
                                Text(abbreviatedPath(SettingsStore.defaultFileURL.path))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(GazeTheme.inkSecondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            SubtleActionButton(title: "Reveal") {
                                let url = SettingsStore.defaultFileURL
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)

                        cardDivider

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Reset Preferences")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(GazeTheme.inkPrimary)
                                Text("Restore all settings and shortcuts to defaults")
                                    .font(.system(size: 11))
                                    .foregroundStyle(GazeTheme.inkSecondary)
                            }
                            Spacer(minLength: 8)
                            if confirmResetAll {
                                HStack(spacing: 6) {
                                    SubtleActionButton(title: "Cancel") {
                                        confirmResetAll = false
                                    }
                                    DestructiveActionButton(title: "Confirm Reset") {
                                        store.settings = AppSettings()
                                        confirmResetAll = false
                                    }
                                }
                            } else {
                                SubtleActionButton(title: "Reset…") {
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
    }

    // MARK: - Helpers

    private var cardDivider: some View {
        Rectangle()
            .fill(GazeTheme.borderSubtle)
            .frame(height: 1)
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

// MARK: - Sidebar Vibrancy & Navigation Components

private struct SidebarVibrancyView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct SidebarNavItem: View {
    let tab: PrefTab
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(
                            isSelected
                                ? LinearGradient(
                                    colors: [tab.badgeColor.opacity(0.95), tab.badgeColor],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                : LinearGradient(
                                    colors: [tab.badgeColor.opacity(0.14), tab.badgeColor.opacity(0.14)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .strokeBorder(
                                    isSelected ? Color.white.opacity(0.24) : tab.badgeColor.opacity(0.18),
                                    lineWidth: 0.5
                                )
                        )
                        .frame(width: 21, height: 21)

                    KubaiIconView(name: tab.icon, size: 11.5, strokeWidth: isSelected ? 1.9 : 1.7)
                        .foregroundStyle(isSelected ? Color.white : tab.badgeColor)
                }

                Text(tab.rawValue)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? GazeTheme.inkPrimary : GazeTheme.inkSecondary)

                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(height: 33)
            .background(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(
                        isSelected
                            ? GazeTheme.sidebarSelection
                            : (isHovered ? Color(nsColor: GazeTheme.hoverFillNS) : Color.clear)
                    )
                    .shadow(color: isSelected ? Color.black.opacity(0.06) : .clear, radius: 2, x: 0, y: 0.8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .stroke(isSelected ? GazeTheme.borderSubtle : Color.clear, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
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
                        colors: [Color(red: 0.14, green: 0.15, blue: 0.18), Color(red: 0.08, green: 0.09, blue: 0.11)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75)
                )
                .shadow(color: Color.black.opacity(0.16), radius: 3, x: 0, y: 1.5)

            KubaiIconView(name: .aperture, size: size * 0.56, strokeWidth: 1.75)
                .foregroundStyle(Color.white.opacity(0.95))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Reusable Crafted Subcomponents

private struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.55)
            .foregroundStyle(GazeTheme.inkTertiary)
            .padding(.leading, 4)
    }
}

private struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(GazeTheme.cardBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [GazeTheme.innerHighlight, .clear],
                            startPoint: .top,
                            endPoint: .center
                        ),
                        lineWidth: 0.5
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(GazeTheme.borderSubtle, lineWidth: 0.85)
            )
            .shadow(color: Color.black.opacity(0.03), radius: 2.5, x: 0, y: 1)
    }
}

private struct SubtleActionButton: View {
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
                        .fill(isHovered ? GazeTheme.controlBg : GazeTheme.cardBg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(GazeTheme.borderStrong, lineWidth: 0.75)
                )
                .shadow(color: Color.black.opacity(0.03), radius: 1, x: 0, y: 0.5)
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

private struct SegmentedFormatControl: View {
    @Binding var selection: SaveFormat

    private func shortLabel(for format: SaveFormat) -> String {
        switch format {
        case .png: return "PNG"
        case .auto: return "Auto"
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SaveFormat.allCases, id: \.self) { fmt in
                let active = selection == fmt
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        selection = fmt
                    }
                } label: {
                    Text(shortLabel(for: fmt))
                        .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? GazeTheme.inkPrimary : GazeTheme.inkSecondary)
                        .frame(minWidth: 48)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(active ? GazeTheme.cardBg : Color.clear)
                                .shadow(color: active ? Color.black.opacity(0.07) : .clear, radius: 1.5, x: 0, y: 0.5)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .stroke(active ? GazeTheme.borderSubtle : Color.clear, lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
                .help(fmt.displayName)
            }
        }
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(GazeTheme.controlBg)
        )
    }
}

/// Live miniature studio canvas showing the selected annotation color, stroke width, and font size.
private struct AnnotationStylePreviewCard: View {
    let colorHex: String
    let strokeWidth: CGFloat
    let fontSize: CGFloat
    @Binding var darkCanvas: Bool

    private var strokeColor: Color {
        Color(nsColor: NSColor(hex: colorHex) ?? .systemRed)
    }

    private var canvasBg: Color {
        darkCanvas ? Color(red: 0.12, green: 0.125, blue: 0.14) : Color(red: 0.995, green: 0.995, blue: 1.0)
    }

    private var dotColor: Color {
        darkCanvas ? Color.white.opacity(0.11) : Color.black.opacity(0.10)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(canvasBg)

            // Subtle architectural dot grid
            Canvas { ctx, size in
                let step: CGFloat = 14
                var y: CGFloat = step
                while y < size.height {
                    var x: CGFloat = step
                    while x < size.width {
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: x - 0.7, y: y - 0.7, width: 1.4, height: 1.4)),
                            with: .color(dotColor)
                        )
                        x += step
                    }
                    y += step
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

            // Top chrome strip: subtle window dots + Light/Dark backdrop toggle
            VStack {
                HStack {
                    HStack(spacing: 4.5) {
                        Circle().fill(Color.red.opacity(0.45)).frame(width: 6.5, height: 6.5)
                        Circle().fill(Color.yellow.opacity(0.5)).frame(width: 6.5, height: 6.5)
                        Circle().fill(Color.green.opacity(0.45)).frame(width: 6.5, height: 6.5)
                    }
                    Spacer()
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            darkCanvas.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(darkCanvas ? Color.white.opacity(0.8) : Color.black.opacity(0.55))
                                .frame(width: 6, height: 6)
                            Text(darkCanvas ? "Dark Canvas" : "Light Canvas")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(darkCanvas ? Color.white.opacity(0.65) : GazeTheme.inkTertiary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(darkCanvas ? Color.white.opacity(0.08) : GazeTheme.controlBg.opacity(0.8))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Toggle preview canvas background")
                }
                .padding(.horizontal, 11)
                .padding(.top, 8)
                Spacer()
            }

            // Live sample annotations
            HStack(spacing: 22) {
                // Sample rounded rect + step badge
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(strokeColor, lineWidth: strokeWidth)
                        .frame(width: 68, height: 38)
                    ZStack {
                        Circle()
                            .fill(strokeColor)
                            .frame(width: 18, height: 18)
                        Text("1")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(colorHex.caseInsensitiveCompare("#FFFFFF") == .orderedSame ? Color.black : Color.white)
                    }
                    .offset(x: -7, y: -7)
                }

                // Sample arrow stroke
                Canvas { ctx, size in
                    let start = CGPoint(x: 4, y: size.height * 0.65)
                    let end = CGPoint(x: size.width - 8, y: size.height * 0.35)
                    var path = Path()
                    path.move(to: start)
                    path.addLine(to: end)
                    ctx.stroke(path, with: .color(strokeColor), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))

                    let angle = atan2(end.y - start.y, end.x - start.x)
                    let headLen: CGFloat = max(9, strokeWidth * 2.4)
                    var head = Path()
                    head.move(to: end)
                    head.addLine(to: CGPoint(x: end.x - headLen * cos(angle - .pi / 6), y: end.y - headLen * sin(angle - .pi / 6)))
                    head.move(to: end)
                    head.addLine(to: CGPoint(x: end.x - headLen * cos(angle + .pi / 6), y: end.y - headLen * sin(angle + .pi / 6)))
                    ctx.stroke(head, with: .color(strokeColor), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
                }
                .frame(width: 64, height: 38)

                // Sample text
                Text("Gaze")
                    .font(.system(size: min(26, fontSize), weight: .semibold))
                    .foregroundStyle(strokeColor)
                    .shadow(
                        color: colorHex.caseInsensitiveCompare("#FFFFFF") == .orderedSame && !darkCanvas ? Color.black.opacity(0.35) : .clear,
                        radius: 2,
                        x: 0,
                        y: 1
                    )
            }
            .padding(.top, 14)
            .padding(.horizontal, 18)
        }
        .frame(height: 100)
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [darkCanvas ? Color.white.opacity(0.1) : GazeTheme.innerHighlight, .clear],
                        startPoint: .top,
                        endPoint: .center
                    ),
                    lineWidth: 0.5
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(GazeTheme.borderSubtle, lineWidth: 0.85)
        )
        .shadow(color: Color.black.opacity(0.03), radius: 2.5, x: 0, y: 1)
    }
}

/// Interactive macOS keycap shortcut recorder (click to record, Esc to cancel, Delete to clear).
private struct HotkeyRecorderControl: View {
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
                    KubaiIconView(name: .close, size: 10.5, strokeWidth: 2)
                        .foregroundStyle(GazeTheme.inkTertiary)
                        .frame(width: 18, height: 18)
                        .background(
                            Circle()
                                .fill(GazeTheme.controlBg)
                        )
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
                HStack(spacing: 3.5) {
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
                            Text(token)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(GazeTheme.inkPrimary)
                                .frame(minWidth: 20, minHeight: 20)
                                .padding(.horizontal, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                        .fill(GazeTheme.cardBg)
                                        .shadow(color: Color.black.opacity(0.09), radius: 0.7, x: 0, y: 0.8)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                        .stroke(GazeTheme.borderStrong.opacity(0.7), lineWidth: 0.5)
                                )
                        }
                    }
                }
                .padding(.horizontal, 7)
                .frame(minWidth: 94, minHeight: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .fill(
                            isRecording
                                ? GazeTheme.accent.opacity(0.10)
                                : GazeTheme.controlBg.opacity(isHovered ? 1.0 : 0.78)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .stroke(
                            isRecording ? GazeTheme.accent.opacity(0.65) : GazeTheme.borderSubtle,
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

        // Require at least one modifier for non-function keys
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

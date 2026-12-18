import AppKit
import Carbon
import SwiftUI

@MainActor
final class PreferencesWindowController {
    private var window: NSWindow?
    private let store: SettingsStore

    var preferencesWindow: NSWindow? { window }

    nonisolated static let windowWidth: CGFloat = 540
    nonisolated static let windowSize = NSSize(width: windowWidth, height: PrefTab.general.preferredHeight)

    init(store: SettingsStore) {
        self.store = store
    }

    func show() {
        if NSApp.isHidden {
            NSApp.unhideWithoutActivation()
        }
        if let existing = window {
            if existing.isMiniaturized {
                existing.deminiaturize(nil)
            }
            Self.ensureOnVisibleScreen(existing)
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            if !existing.isOnActiveSpace || !existing.isVisible {
                let orig = existing.collectionBehavior
                existing.collectionBehavior = orig
                    .subtracting([.canJoinAllSpaces, .stationary])
                    .union(.moveToActiveSpace)
                existing.orderOut(nil)
                existing.makeKeyAndOrderFront(nil)
                existing.collectionBehavior = orig
                NSApp.activate(ignoringOtherApps: true)
            }
            return
        }

        let initialSize = NSSize(width: Self.windowWidth, height: PrefTab.general.preferredHeight)
        let win = NSWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "Settings"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.backgroundColor = .windowBackgroundColor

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

    private static func ensureOnVisibleScreen(_ win: NSWindow) {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let frame = win.frame
        let minVisW = min(64, max(1, frame.width))
        let minVisH = min(64, max(1, frame.height))
        let topY = frame.maxY
        let reachable = screens.contains { screen in
            let vis = screen.visibleFrame
            guard topY >= vis.minY + 32 && topY <= vis.maxY + 24 else { return false }
            let inter = frame.intersection(vis)
            return !inter.isNull && inter.width >= minVisW && inter.height >= minVisH
        }
        if reachable { return }

        let cursor = NSEvent.mouseLocation
        let target = screens.first { $0.frame.contains(cursor) } ?? screens[0]
        let vis = target.visibleFrame
        let w = min(frame.width, vis.width)
        let h = min(frame.height, vis.height)
        let x = round(vis.minX + (vis.width - w) * 0.5)
        let y = round(vis.minY + (vis.height - h) * 0.5)
        win.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true, animate: false)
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
    case permissions = "Permissions"
    case about = "About"

    var id: String { rawValue }

    var icon: KubaiIconName {
        switch self {
        case .general: return .settings
        case .hotkeys: return .keyboard
        case .permissions: return .shieldCheck
        case .about: return .aperture
        }
    }

    var preferredHeight: CGFloat {
        switch self {
        case .general: return 462
        case .hotkeys: return 358
        case .permissions: return 286
        case .about: return 348
        }
    }
}

struct PreferencesRootView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: SettingsStore

    @State private var selectedTab: PrefTab
    @State private var hasScreenRecording = PermissionsManager.hasScreenRecording
    @State private var hasAccessibility = PermissionsManager.hasAccessibility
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

    private var canvasBackground: Color {
        colorScheme == .dark
            ? Color(nsColor: NSColor(srgbRed: 0.145, green: 0.145, blue: 0.155, alpha: 1))
            : Color.white
    }

    private var toolbarBackground: Color {
        colorScheme == .dark
            ? Color(nsColor: NSColor(srgbRed: 0.175, green: 0.175, blue: 0.188, alpha: 1))
            : Color(nsColor: NSColor(srgbRed: 0.968, green: 0.968, blue: 0.972, alpha: 1))
    }

    var body: some View {
        VStack(spacing: 0) {
            unifiedToolbarHeader

            Divider()

            Group {
                switch selectedTab {
                case .general:
                    generalSection
                case .hotkeys:
                    hotkeysSection
                case .permissions:
                    permissionsSection
                case .about:
                    aboutSection
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(canvasBackground)
        }
        .frame(
            width: PreferencesWindowController.windowWidth,
            height: selectedTab.preferredHeight
        )
        .background(canvasBackground)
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
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.4.2"
    }

    private func refreshPermissions() {
        hasScreenRecording = PermissionsManager.hasScreenRecording
        hasAccessibility = PermissionsManager.hasAccessibility
    }

    // MARK: - Native macOS Settings Toolbar (Shottr-inspired)

    private var unifiedToolbarHeader: some View {
        VStack(spacing: 6) {
            Text("Settings")
                .font(GazeTheme.font(size: 13, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.88))
                .frame(height: 18)
                .padding(.top, 8)

            HStack(spacing: 6) {
                ForEach(PrefTab.allCases) { tab in
                    NativeToolbarTabButton(
                        tab: tab,
                        isSelected: selectedTab == tab
                    ) {
                        withAnimation(.easeOut(duration: 0.12)) {
                            selectedTab = tab
                        }
                    }
                }
            }
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 94)
        .background(toolbarBackground)
    }

    // MARK: - General Tab (Airy Two-Column Native Form)

    private var generalSection: some View {
        VStack(spacing: 0) {
            // Section 1: Save & Image Format
            VStack(spacing: 12) {
                FormRow(label: "Save folder") {
                    HStack(spacing: 8) {
                        Button {
                            let url = store.ensureScreenshotsDirectory()
                            NSWorkspace.shared.open(url)
                        } label: {
                            HStack(spacing: 5) {
                                KubaiIconView(name: .folderOpen, size: 12.5, strokeWidth: 1.7)
                                    .foregroundStyle(Color.accentColor)
                                Text(abbreviatedPath(store.settings.screenshotsFolder))
                                    .font(GazeTheme.font(size: 12))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.04))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(Color.primary.opacity(0.12), lineWidth: 0.75)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Reveal screenshots folder in Finder")

                        Button("Change…") {
                            chooseFolder()
                        }
                        .controlSize(.regular)
                    }
                }

                FormRow(label: "Image format") {
                    HStack(spacing: 18) {
                        NativeRadioOption(
                            title: "PNG (Lossless)",
                            isSelected: store.settings.saveFormat == .png
                        ) {
                            store.settings.saveFormat = .png
                        }
                        NativeRadioOption(
                            title: "Auto (PNG / JPEG)",
                            isSelected: store.settings.saveFormat == .auto
                        ) {
                            store.settings.saveFormat = .auto
                        }
                    }
                }
            }

            sectionDivider

            // Section 2: Scrolling Screenshot
            VStack(spacing: 12) {
                FormRow(label: "Scrolling max height") {
                    HStack(spacing: 7) {
                        TextField(
                            "",
                            value: $store.settings.scrollingMaxHeight,
                            format: .number
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 88)
                        .multilineTextAlignment(.trailing)
                        .onChange(of: store.settings.scrollingMaxHeight) { _, newVal in
                            let clamped = max(2_000, min(50_000, newVal))
                            if clamped != newVal {
                                store.settings.scrollingMaxHeight = clamped
                            }
                        }

                        Text("px")
                            .font(GazeTheme.font(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                }

                FormRow(label: "Scrolling speed") {
                    HStack(spacing: 10) {
                        Slider(
                            value: Binding(
                                get: { store.settings.scrollingSpeed },
                                set: { store.settings.scrollingSpeed = (round($0 * 20) / 20) }
                            ),
                            in: 0...1
                        )
                        .frame(width: 196)
                        Text(scrollingSpeedLabel)
                            .font(GazeTheme.font(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 46, alignment: .leading)
                    }
                }
            }

            sectionDivider

            // Section 3: Selection & Floating Magnifier
            VStack(spacing: 11) {
                FormRow(label: "Floating magnifier", alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Show pixel lens", isOn: $store.settings.showMagnifier)
                            .toggleStyle(.checkbox)
                            .font(GazeTheme.font(size: 13))

                        Text("Displays an 11×11 pixel loupe and HEX color while selecting. Press C to copy color.")
                            .font(GazeTheme.font(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            sectionDivider

            // Section 4: Autostart & After Capture
            VStack(spacing: 10) {
                FormRow(label: "Autostart") {
                    Toggle("Launch at startup", isOn: $store.settings.launchAtLogin)
                        .toggleStyle(.checkbox)
                        .font(GazeTheme.font(size: 13))
                }

                FormRow(label: "After save") {
                    HStack(spacing: 16) {
                        Toggle("Copy to clipboard", isOn: $store.settings.copyAfterSave)
                            .toggleStyle(.checkbox)
                            .font(GazeTheme.font(size: 13))

                        Toggle("Downscale 1×", isOn: $store.settings.resizeRetina1x)
                            .toggleStyle(.checkbox)
                            .font(GazeTheme.font(size: 13))
                    }
                }

                FormRow(label: "Feedback") {
                    Toggle("Play shutter sound", isOn: $store.settings.playSound)
                        .toggleStyle(.checkbox)
                        .font(GazeTheme.font(size: 13))
                }
            }
        }
    }

    private var scrollingSpeedLabel: String {
        if store.settings.scrollingSpeed < 0.35 { return "Slow" }
        if store.settings.scrollingSpeed > 0.72 { return "Fast" }
        return "Normal"
    }

    // MARK: - Shortcuts Tab

    private var hotkeysSection: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                ShortcutFormRow(
                    label: "Capture Area",
                    shortcut: $store.settings.hotkeys.captureArea,
                    error: store.hotkeyErrors[.captureArea]
                )
                rowHairline
                ShortcutFormRow(
                    label: "Scrolling Capture",
                    shortcut: $store.settings.hotkeys.captureScrolling,
                    error: store.hotkeyErrors[.captureScrolling]
                )
                rowHairline
                ShortcutFormRow(
                    label: "Capture Text (OCR)",
                    shortcut: $store.settings.hotkeys.captureOCR,
                    error: store.hotkeyErrors[.captureOCR]
                )
                rowHairline
                ShortcutFormRow(
                    label: "Capture Fullscreen",
                    shortcut: $store.settings.hotkeys.captureFullscreen,
                    error: store.hotkeyErrors[.captureFullscreen]
                )
                rowHairline
                ShortcutFormRow(
                    label: "Pin Clipboard",
                    shortcut: $store.settings.hotkeys.openClipboard,
                    error: store.hotkeyErrors[.openClipboard]
                )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.045 : 0.025))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08), lineWidth: 0.75)
            )

            Spacer(minLength: 14)

            HStack {
                Text("Click a shortcut to record · Esc cancels · ⌫ clears")
                    .font(GazeTheme.font(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset Defaults") {
                    store.settings.hotkeys = HotkeyConfig()
                }
                .controlSize(.small)
            }
        }
    }

    private var rowHairline: some View {
        Divider()
            .opacity(colorScheme == .dark ? 0.5 : 0.7)
    }

    // MARK: - Permissions Tab

    private var permissionsSection: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                permissionRow(
                    icon: .monitor,
                    title: "Screen Recording",
                    description: "Required by ScreenCaptureKit to capture pixels and snap windows.",
                    granted: hasScreenRecording,
                    optionalLabel: nil
                ) {
                    PermissionsManager.requestScreenRecording()
                    PermissionsManager.openScreenRecordingSettings()
                }

                rowHairline

                permissionRow(
                    icon: .scroll,
                    title: "Accessibility",
                    description: "Enables automatic scrolling during Scrolling Capture (manual scroll works without it).",
                    granted: hasAccessibility,
                    optionalLabel: "Optional"
                ) {
                    PermissionsManager.openAccessibilitySettings()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(cardBackground)
            .overlay(cardBorder)

            Spacer(minLength: 12)

            HStack {
                Text("Updates automatically when Gaze becomes active.")
                    .font(GazeTheme.font(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Refresh Status") {
                    refreshPermissions()
                }
                .controlSize(.small)
            }
        }
    }

    private func permissionRow(
        icon: KubaiIconName,
        title: String,
        description: String,
        granted: Bool,
        optionalLabel: String?,
        openAction: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045))
                    .frame(width: 30, height: 30)
                KubaiIconView(name: icon, size: 15, strokeWidth: 1.7)
                    .foregroundStyle(granted ? Color.green : Color.secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(GazeTheme.font(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Text(description)
                    .font(GazeTheme.font(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 10)

            HStack(spacing: 8) {
                statusBadge(granted: granted, optionalLabel: optionalLabel)
                if !granted {
                    Button("Open…", action: openAction)
                        .controlSize(.small)
                }
            }
        }
        .padding(.vertical, 10)
    }

    private func statusBadge(granted: Bool, optionalLabel: String? = nil) -> some View {
        let tint: Color = granted ? .green : (optionalLabel != nil ? .orange : .red)
        return HStack(spacing: 5) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
            Text(granted ? "Granted" : (optionalLabel ?? "Not Granted"))
                .font(GazeTheme.font(size: 11.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.85))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(colorScheme == .dark ? 0.16 : 0.10))
        )
    }

    // MARK: - About Tab

    private var aboutSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                if let appIcon = NSApp.applicationIconImage {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 56, height: 56)
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 6, y: 2)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("Gaze")
                            .font(GazeTheme.font(size: 18, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text("v\(appVersion)")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                            )
                    }

                    Text("Native macOS screenshot, scrolling capture & Vision OCR.")
                        .font(GazeTheme.font(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 16)

            VStack(spacing: 0) {
                aboutLinkRow(
                    label: "Config file",
                    value: "settings.json",
                    icon: .folderOpen,
                    help: SettingsStore.defaultFileURL.path
                ) {
                    NSWorkspace.shared.activateFileViewerSelecting([SettingsStore.defaultFileURL])
                }

                rowHairline

                aboutLinkRow(
                    label: "Screenshots",
                    value: abbreviatedPath(store.settings.screenshotsFolder),
                    icon: .folderOpen,
                    help: store.settings.screenshotsFolder
                ) {
                    let url = store.ensureScreenshotsDirectory()
                    NSWorkspace.shared.open(url)
                }

                rowHairline

                aboutLinkRow(
                    label: "Source & Releases",
                    value: "github.com/abcdlsj/gaze",
                    icon: .arrow,
                    help: "Open GitHub repository"
                ) {
                    if let url = URL(string: "https://github.com/abcdlsj/gaze") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(cardBackground)
            .overlay(cardBorder)

            Spacer(minLength: 14)

            HStack {
                Text("MIT License · Built by abcdlsj")
                    .font(GazeTheme.font(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                if confirmResetAll {
                    HStack(spacing: 8) {
                        Text("Reset all settings?")
                            .font(GazeTheme.font(size: 12))
                            .foregroundStyle(.secondary)
                        Button("Cancel") { confirmResetAll = false }
                            .controlSize(.small)
                        Button("Reset") {
                            store.settings = AppSettings()
                            confirmResetAll = false
                        }
                        .controlSize(.small)
                    }
                } else {
                    Button("Reset All Settings…") {
                        confirmResetAll = true
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private func aboutLinkRow(
        label: String,
        value: String,
        icon: KubaiIconName,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(GazeTheme.font(size: 13))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 16)

            Button(action: action) {
                HStack(spacing: 5) {
                    Text(value)
                        .font(GazeTheme.font(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    KubaiIconView(name: icon, size: 12, strokeWidth: 1.7)
                        .foregroundStyle(Color.accentColor)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.075 : 0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color.primary.opacity(0.10), lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)
            .help(help)
        }
        .padding(.vertical, 8)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.primary.opacity(colorScheme == .dark ? 0.045 : 0.025))
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .stroke(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08), lineWidth: 0.75)
    }

    private var sectionDivider: some View {
        Divider()
            .padding(.vertical, 14)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: store.settings.screenshotsFolder, isDirectory: true)
        if panel.runModal() == .OK, let url = panel.url {
            store.settings.screenshotsFolder = url.path
        }
    }

    private func abbreviatedPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}

// MARK: - Native Form Helpers

private struct FormRow<Content: View>: View {
    let label: String
    var alignment: VerticalAlignment = .center
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: alignment, spacing: 14) {
            Text(label)
                .font(GazeTheme.font(size: 13))
                .foregroundStyle(.primary)
                .frame(width: 152, alignment: .trailing)
                .padding(.top, alignment == .top ? 1 : 0)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct NativeToolbarTabButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let tab: PrefTab
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                KubaiIconView(name: tab.icon, size: 20, strokeWidth: isSelected ? 1.85 : 1.55)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                Text(tab.rawValue)
                    .font(GazeTheme.font(size: 11, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
            .frame(width: 78, height: 52)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? (colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.06))
                            : (isHovered ? Color.primary.opacity(0.035) : Color.clear)
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct NativeRadioOption: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.08))
                        .frame(width: 15, height: 15)
                    Circle()
                        .stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.22), lineWidth: 0.75)
                        .frame(width: 15, height: 15)
                    if isSelected {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 5.5, height: 5.5)
                    }
                }
                Text(title)
                    .font(GazeTheme.font(size: 13))
                    .foregroundStyle(.primary)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Clean Native Hotkey Recorder Control

private struct ShortcutFormRow: View {
    let label: String
    @Binding var shortcut: String
    var error: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(GazeTheme.font(size: 13))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 16)

            VStack(alignment: .trailing, spacing: 3) {
                HotkeyRecorderControl(shortcut: $shortcut)
                if let error {
                    Text(error)
                        .font(GazeTheme.font(size: 10.5))
                        .foregroundStyle(.red)
                }
            }
        }
        .padding(.vertical, 7)
    }
}

private struct HotkeyRecorderControl: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var shortcut: String
    @State private var isRecording = false
    @State private var isHovered = false
    @State private var isClearHovered = false
    @State private var monitor: Any?

    private var hasShortcut: Bool {
        !shortcut.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                HStack(spacing: 4) {
                    Spacer(minLength: 0)

                    if isRecording {
                        Text("Press shortcut…")
                            .font(GazeTheme.font(size: 12, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    } else if !hasShortcut {
                        Text("Click to record")
                            .font(GazeTheme.font(size: 12))
                            .foregroundStyle(.tertiary)
                    } else {
                        HStack(spacing: 3) {
                            ForEach(Array(Self.displayTokens(for: shortcut).enumerated()), id: \.offset) { _, token in
                                Text(token)
                                    .font(GazeTheme.font(size: 11.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, token.count > 1 ? 5.5 : 4.5)
                                    .frame(minWidth: 20, minHeight: 19)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.065))
                                    )
                            }
                        }
                    }
                }
                .padding(.leading, hasShortcut && !isRecording ? 26 : 10)
                .padding(.trailing, 8)
                .frame(width: 164, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            isRecording
                                ? Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.08)
                                : Color.primary.opacity(colorScheme == .dark ? 0.075 : 0.035)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(
                            isRecording ? Color.accentColor : Color.primary.opacity(isHovered ? 0.24 : 0.13),
                            lineWidth: isRecording ? 1.5 : 0.75
                        )
                )
            }
            .buttonStyle(.plain)

            if hasShortcut && !isRecording {
                Button {
                    shortcut = ""
                } label: {
                    KubaiIconView(name: .close, size: 10.5, strokeWidth: 1.85)
                        .foregroundStyle(isClearHovered ? Color.primary : Color.secondary.opacity(isHovered ? 0.85 : 0.5))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 4)
                .onHover { isClearHovered = $0 }
                .help("Clear shortcut")
            }
        }
        .onHover { isHovered = $0 }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            if event.keyCode == 51 || event.keyCode == 117 {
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

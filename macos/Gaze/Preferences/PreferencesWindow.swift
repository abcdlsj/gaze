import AppKit
import Carbon
import SwiftUI

@MainActor
final class PreferencesWindowController {
    private var window: NSWindow?
    private let store: SettingsStore

    init(store: SettingsStore) {
        self.store = store
    }

    func show() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 396),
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

        let rootView = PreferencesRootView(store: store) { [weak win] targetHeight in
            guard let win else { return }
            let clamped = max(280, min(560, ceil(targetHeight)))
            let current = win.contentLayoutRect.height
            guard abs(current - clamped) >= 2 else { return }
            var frame = win.frame
            let delta = clamped - win.contentRect(forFrameRect: frame).height
            frame.origin.y -= delta
            frame.size.height += delta
            win.setFrame(frame, display: true, animate: true)
        }
        let hosting = NSHostingController(rootView: rootView)
        win.contentViewController = hosting
        win.setContentSize(NSSize(width: 480, height: 396))
        win.center()
        self.window = win

        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

enum PrefTab: String, CaseIterable, Identifiable {
    case general = "General"
    case hotkeys = "Hotkeys"
    case editor = "Annotation"
    case permissions = "Permissions"

    var id: String { rawValue }

    var icon: KubaiIconName {
        switch self {
        case .general: return .settings
        case .hotkeys: return .keyboard
        case .editor: return .sliders
        case .permissions: return .shieldCheck
        }
    }

    var preferredHeight: CGFloat {
        switch self {
        case .general: return 434
        case .hotkeys: return 336
        case .editor: return 422
        case .permissions: return 316
        }
    }
}

struct PreferencesRootView: View {
    @ObservedObject var store: SettingsStore
    var onPreferredHeightChange: ((CGFloat) -> Void)?

    @State private var selectedTab: PrefTab
    @State private var hasScreenRecording = PermissionsManager.hasScreenRecording
    @State private var hasAccessibility = PermissionsManager.hasAccessibility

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
            unifiedHeader

            Rectangle()
                .fill(GazeTheme.borderSubtle)
                .frame(height: 1)

            // Content Surface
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
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(GazeTheme.windowBg)
        }
        .frame(width: 480)
        .background(GazeTheme.windowBg)
        .onChange(of: selectedTab) { _, tab in
            onPreferredHeightChange?(tab.preferredHeight)
            if tab == .permissions {
                refreshPermissions()
            }
        }
        .onAppear {
            onPreferredHeightChange?(selectedTab.preferredHeight)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermissions()
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.4.0"
    }

    private func refreshPermissions() {
        hasScreenRecording = PermissionsManager.hasScreenRecording
        hasAccessibility = PermissionsManager.hasAccessibility
    }

    // MARK: - Unified macOS Top Icon-Tab Header

    private var unifiedHeader: some View {
        VStack(spacing: 8) {
            ZStack {
                Text("Preferences")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(GazeTheme.inkPrimary)

                HStack {
                    Spacer()
                    Text("v\(appVersion)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(GazeTheme.inkTertiary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(GazeTheme.controlBg.opacity(0.85))
                        )
                }
                .padding(.trailing, 14)
            }
            .padding(.top, 9)

            HStack(spacing: 4) {
                ForEach(PrefTab.allCases) { tab in
                    TopTabButton(
                        title: tab.rawValue,
                        icon: tab.icon,
                        isSelected: selectedTab == tab
                    ) {
                        withAnimation(.easeOut(duration: 0.14)) {
                            selectedTab = tab
                        }
                    }
                }
            }
            .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity)
        .background(GazeTheme.headerBg)
    }

    // MARK: - General Tab

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                VStack(spacing: 0) {
                    // Screenshots Folder row
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Screenshots Folder")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GazeTheme.inkPrimary)
                            Text(abbreviatedPath(store.settings.screenshotsFolder))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(GazeTheme.inkSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 8)
                        HStack(spacing: 6) {
                            SubtleActionButton(title: "Choose…") {
                                chooseFolder()
                            }
                            SubtleIconButton(icon: .folderOpen, tooltip: "Reveal in Finder") {
                                let url = store.ensureScreenshotsDirectory()
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    cardDivider

                    // Save Format row
                    HStack(spacing: 12) {
                        Text("Save Format")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GazeTheme.inkPrimary)
                        Spacer()
                        SegmentedFormatControl(selection: $store.settings.saveFormat)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }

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

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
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
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - Hotkeys Tab

    private var hotkeysSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsCard {
                VStack(spacing: 0) {
                    hotkeyRow(
                        title: "Capture Area & Annotate",
                        subtitle: "Snap windows or drag to select region",
                        shortcut: $store.settings.hotkeys.captureArea
                    )
                    cardDivider
                    hotkeyRow(
                        title: "Capture Fullscreen",
                        subtitle: "Freeze active display immediately",
                        shortcut: $store.settings.hotkeys.captureFullscreen
                    )
                    cardDivider
                    hotkeyRow(
                        title: "Pin Clipboard Image",
                        subtitle: "Float the current clipboard image on screen",
                        shortcut: $store.settings.hotkeys.openClipboard
                    )
                }
            }

            Text("Click a shortcut to record. Esc cancels · Delete clears.")
                .font(.system(size: 11))
                .foregroundStyle(GazeTheme.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private func hotkeyRow(title: String, subtitle: String, shortcut: Binding<String>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(GazeTheme.inkPrimary)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(GazeTheme.inkSecondary)
            }
            Spacer()
            HotkeyRecorderControl(shortcut: shortcut)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Annotation Tab

    private var editorSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Live miniature preview of chosen default style
            AnnotationStylePreviewCard(
                colorHex: store.settings.editor.defaultColorHex,
                strokeWidth: store.settings.editor.strokeWidth,
                fontSize: store.settings.editor.fontSize
            )

            SettingsCard {
                VStack(spacing: 0) {
                    // Default Color
                    HStack(spacing: 10) {
                        Text("Default Color")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GazeTheme.inkPrimary)
                        Spacer()
                        HStack(spacing: 7) {
                            ForEach(AnnotationColor.palette, id: \.hex) { swatch in
                                let isSelected = store.settings.editor.defaultColorHex
                                    .caseInsensitiveCompare(swatch.hex) == .orderedSame
                                Button {
                                    store.settings.editor.defaultColorHex = swatch.hex
                                } label: {
                                    ZStack {
                                        if isSelected {
                                            Circle()
                                                .stroke(GazeTheme.inkPrimary.opacity(0.75), lineWidth: 1.5)
                                                .frame(width: 22, height: 22)
                                        }
                                        Circle()
                                            .fill(Color(nsColor: swatch.nsColor))
                                            .frame(width: 16, height: 16)
                                            .overlay(
                                                Circle()
                                                    .stroke(Color.black.opacity(0.16), lineWidth: 0.75)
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
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    cardDivider

                    // Default Stroke Width
                    HStack(spacing: 12) {
                        Text("Stroke Width")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GazeTheme.inkPrimary)
                        Spacer()
                        HStack(spacing: 6) {
                            ForEach([2.0, 3.0, 5.0, 8.0], id: \.self) { w in
                                let active = abs(store.settings.editor.strokeWidth - w) < 0.5
                                Button {
                                    store.settings.editor.strokeWidth = w
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(active ? GazeTheme.accent.opacity(0.12) : GazeTheme.controlBg.opacity(0.7))
                                            .overlay(
                                                Circle()
                                                    .stroke(active ? GazeTheme.accent.opacity(0.32) : Color.clear, lineWidth: 1)
                                            )
                                            .frame(width: 26, height: 26)
                                        Circle()
                                            .fill(active ? GazeTheme.accentStrong : GazeTheme.inkPrimary.opacity(0.72))
                                            .frame(width: min(12, max(4.5, w + 2.5)), height: min(12, max(4.5, w + 2.5)))
                                    }
                                }
                                .buttonStyle(.plain)
                                .help("\(Int(w)) px")
                            }
                        }
                        Text("\(Int(store.settings.editor.strokeWidth)) px")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(GazeTheme.inkSecondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    cardDivider

                    // Default Font Size
                    HStack(spacing: 12) {
                        Text("Font Size")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GazeTheme.inkPrimary)
                        Spacer()
                        HStack(spacing: 4) {
                            ForEach([(label: "S", size: 13.0), (label: "M", size: 16.0), (label: "L", size: 22.0), (label: "XL", size: 30.0)], id: \.size) { item in
                                let active = abs(store.settings.editor.fontSize - item.size) < 1.0
                                Button {
                                    store.settings.editor.fontSize = item.size
                                } label: {
                                    Text(item.label)
                                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                                        .foregroundStyle(active ? GazeTheme.accentStrong : GazeTheme.inkSecondary)
                                        .frame(width: 30, height: 24)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6)
                                                .fill(active ? GazeTheme.accent.opacity(0.12) : GazeTheme.controlBg.opacity(0.7))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(active ? GazeTheme.accent.opacity(0.32) : Color.clear, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Text("\(Int(store.settings.editor.fontSize)) pt")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(GazeTheme.inkSecondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    // MARK: - Permissions Tab

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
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
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill((granted ? GazeTheme.statusGranted : (isOptional ? GazeTheme.inkTertiary : GazeTheme.statusPending)).opacity(0.12))
                    .frame(width: 32, height: 32)
                KubaiIconView(name: granted ? .shieldCheck : .shieldAlert, size: 16)
                    .foregroundStyle(granted ? GazeTheme.statusGranted : (isOptional ? GazeTheme.inkSecondary : GazeTheme.statusPending))
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GazeTheme.inkPrimary)
                    Text(granted ? "Granted" : (isOptional ? "Optional" : "Required"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(granted ? GazeTheme.statusGranted : (isOptional ? GazeTheme.inkSecondary : GazeTheme.statusPending))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule()
                                .fill((granted ? GazeTheme.statusGranted : (isOptional ? GazeTheme.inkTertiary : GazeTheme.statusPending)).opacity(0.12))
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
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Helpers

    private var cardDivider: some View {
        Rectangle()
            .fill(GazeTheme.borderSubtle)
            .frame(height: 1)
            .padding(.leading, 14)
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

// MARK: - Reusable Crafted Subcomponents

private struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(GazeTheme.cardBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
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
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(GazeTheme.borderSubtle, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.035), radius: 3, x: 0, y: 1)
    }
}

private struct TopTabButton: View {
    let title: String
    let icon: KubaiIconName
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                KubaiIconView(name: icon, size: 16.5, strokeWidth: isSelected ? 1.85 : 1.6)
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
            }
            .foregroundStyle(isSelected ? GazeTheme.inkPrimary : (isHovered ? GazeTheme.inkPrimary.opacity(0.85) : GazeTheme.inkSecondary))
            .frame(width: 78, height: 46)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? GazeTheme.cardBg : (isHovered ? Color(nsColor: GazeTheme.hoverFillNS) : Color.clear))
                    .shadow(color: isSelected ? Color.black.opacity(0.07) : .clear, radius: 2.5, x: 0, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [isSelected ? GazeTheme.innerHighlight : .clear, .clear],
                            startPoint: .top,
                            endPoint: .center
                        ),
                        lineWidth: 0.5
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? GazeTheme.borderSubtle : Color.clear, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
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
                .padding(.vertical, 5)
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

private struct SubtleIconButton: View {
    let icon: KubaiIconName
    let tooltip: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            KubaiIconView(name: icon, size: 13.5)
                .foregroundStyle(isHovered ? GazeTheme.inkPrimary : GazeTheme.inkSecondary)
                .frame(width: 26, height: 25)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered ? GazeTheme.controlBg : GazeTheme.cardBg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(GazeTheme.borderStrong, lineWidth: 0.75)
                )
        }
        .buttonStyle(.plain)
        .help(tooltip)
        .onHover { isHovered = $0 }
    }
}

private struct SegmentedFormatControl: View {
    @Binding var selection: SaveFormat

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SaveFormat.allCases, id: \.self) { fmt in
                let active = selection == fmt
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        selection = fmt
                    }
                } label: {
                    Text(fmt.displayName)
                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? GazeTheme.inkPrimary : GazeTheme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(active ? GazeTheme.cardBg : Color.clear)
                                .shadow(color: active ? Color.black.opacity(0.06) : .clear, radius: 1.5, x: 0, y: 0.5)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(GazeTheme.controlBg)
        )
    }
}

/// Live miniature canvas showing the selected annotation color, stroke width, and font size.
private struct AnnotationStylePreviewCard: View {
    let colorHex: String
    let strokeWidth: CGFloat
    let fontSize: CGFloat

    private var strokeColor: Color {
        Color(nsColor: NSColor(hex: colorHex) ?? .systemRed)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(GazeTheme.cardBg)

            // Subtle architectural dot grid
            Canvas { ctx, size in
                let step: CGFloat = 14
                var y: CGFloat = step
                while y < size.height {
                    var x: CGFloat = step
                    while x < size.width {
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5)),
                            with: .color(GazeTheme.inkTertiary.opacity(0.24))
                        )
                        x += step
                    }
                    y += step
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 22) {
                // Sample rounded rect + step badge
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(strokeColor, lineWidth: strokeWidth)
                        .frame(width: 74, height: 42)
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
                .frame(width: 68, height: 40)

                // Sample text
                Text("Gaze")
                    .font(.system(size: min(26, fontSize), weight: .semibold))
                    .foregroundStyle(strokeColor)
                    .shadow(
                        color: colorHex.caseInsensitiveCompare("#FFFFFF") == .orderedSame ? Color.black.opacity(0.35) : .clear,
                        radius: 2,
                        x: 0,
                        y: 1
                    )
            }
            .padding(.horizontal, 18)
        }
        .frame(height: 80)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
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
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(GazeTheme.borderSubtle, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.03), radius: 3, x: 0, y: 1)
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
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                HStack(spacing: 3) {
                    if isRecording {
                        Text("Press shortcut…")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(GazeTheme.accentStrong)
                    } else if shortcut.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text("Not Set")
                            .font(.system(size: 11))
                            .foregroundStyle(GazeTheme.inkTertiary)
                    } else {
                        ForEach(Self.displayTokens(for: shortcut), id: \.self) { token in
                            Text(token)
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(GazeTheme.inkPrimary)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                        .fill(GazeTheme.cardBg)
                                        .shadow(color: Color.black.opacity(0.06), radius: 0.8, x: 0, y: 0.5)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                        .stroke(GazeTheme.borderSubtle, lineWidth: 0.5)
                                )
                        }
                    }
                }
                .padding(.horizontal, 8)
                .frame(minWidth: 96, minHeight: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isRecording ? GazeTheme.accent.opacity(0.09) : GazeTheme.controlBg.opacity(isHovered ? 1.0 : 0.78))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(isRecording ? GazeTheme.accent.opacity(0.55) : GazeTheme.borderSubtle, lineWidth: isRecording ? 1.25 : 0.75)
                )
            }
            .buttonStyle(.plain)

            if !shortcut.isEmpty && !isRecording && isHovered {
                Button {
                    shortcut = ""
                } label: {
                    KubaiIconView(name: .close, size: 11, strokeWidth: 2)
                        .foregroundStyle(GazeTheme.inkTertiary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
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

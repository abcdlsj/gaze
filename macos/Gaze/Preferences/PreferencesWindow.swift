import AppKit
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

        let rootView = PreferencesRootView(store: store)
        let hosting = NSHostingController(rootView: rootView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "Gaze Preferences"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.setContentSize(NSSize(width: 560, height: 420))
        win.center()
        win.isReleasedWhenClosed = false
        self.window = win

        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private enum PrefTab: String, CaseIterable, Identifiable {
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
}

private struct PreferencesRootView: View {
    @ObservedObject var store: SettingsStore
    @State private var selectedTab: PrefTab = .general

    var body: some View {
        HStack(spacing: 0) {
            // Sidebar with Kubai Icons
            VStack(alignment: .leading, spacing: 4) {
                ForEach(PrefTab.allCases) { tab in
                    Button {
                        selectedTab = tab
                    } label: {
                        HStack(spacing: 9) {
                            KubaiIconView(name: tab.icon, size: 15)
                            Text(tab.rawValue)
                                .font(.system(size: 13, weight: selectedTab == tab ? .semibold : .regular))
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(selectedTab == tab ? Color.accentColor.opacity(0.14) : Color.clear)
                        )
                        .foregroundStyle(selectedTab == tab ? Color.accentColor : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                HStack(spacing: 6) {
                    KubaiIconView(name: .aperture, size: 13)
                    Text("Gaze Native \(appVersion)")
                        .font(.system(size: 11))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
            }
            .padding(10)
            .frame(width: 152)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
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
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 560, height: 420)
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.4.0"
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("General")
                .font(.title3.bold())

            VStack(alignment: .leading, spacing: 6) {
                Text("Screenshots Folder")
                    .font(.system(size: 12.5, weight: .medium))
                HStack {
                    TextField("", text: $store.settings.screenshotsFolder)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        chooseFolder()
                    } label: {
                        HStack(spacing: 5) {
                            KubaiIconView(name: .folderOpen, size: 14)
                            Text("Choose…")
                        }
                    }
                }
            }

            Picker("Save Format", selection: $store.settings.saveFormat) {
                ForEach(SaveFormat.allCases, id: \.self) { fmt in
                    Text(fmt.displayName).tag(fmt)
                }
            }
            .pickerStyle(.segmented)

            Toggle("Downscale Retina screenshots to 1×", isOn: $store.settings.resizeRetina1x)
            Toggle("Also copy to clipboard when saving to folder", isOn: $store.settings.copyAfterSave)
            Toggle("Play subtle sound feedback", isOn: $store.settings.playSound)
        }
    }

    private var hotkeysSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Global Hotkeys")
                .font(.title3.bold())
            Text("Changes apply immediately across all macOS Spaces and full-screen windows.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            hotkeyRow(title: "Capture Area & Annotate", text: $store.settings.hotkeys.captureArea)
            hotkeyRow(title: "Capture Fullscreen", text: $store.settings.hotkeys.captureFullscreen)
            hotkeyRow(title: "Pin Clipboard Image", text: $store.settings.hotkeys.openClipboard)
        }
    }

    private func hotkeyRow(title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 13))
            Spacer()
            TextField("e.g. F1", text: text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 170)
        }
    }

    private var editorSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("In-Place Annotation Defaults")
                .font(.title3.bold())

            HStack(spacing: 8) {
                Text("Default Color")
                    .font(.system(size: 13))
                Spacer()
                ForEach(AnnotationColor.palette, id: \.hex) { swatch in
                    Button {
                        store.settings.editor.defaultColorHex = swatch.hex
                    } label: {
                        Circle()
                            .fill(Color(nsColor: swatch.nsColor))
                            .frame(width: 20, height: 20)
                            .overlay(
                                Circle()
                                    .stroke(
                                        store.settings.editor.defaultColorHex.caseInsensitiveCompare(swatch.hex) == .orderedSame
                                            ? Color.accentColor
                                            : Color.black.opacity(0.18),
                                        lineWidth: store.settings.editor.defaultColorHex.caseInsensitiveCompare(swatch.hex) == .orderedSame ? 2.5 : 1
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Text("Default Stroke Width: \(Int(store.settings.editor.strokeWidth)) px")
                    .font(.system(size: 13))
                Spacer()
                Slider(value: $store.settings.editor.strokeWidth, in: 2...8, step: 1)
                    .frame(width: 180)
            }

            HStack {
                Text("Default Font Size: \(Int(store.settings.editor.fontSize)) pt")
                    .font(.system(size: 13))
                Spacer()
                Slider(value: $store.settings.editor.fontSize, in: 12...32, step: 2)
                    .frame(width: 180)
            }
        }
    }

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("macOS Permissions")
                .font(.title3.bold())

            permissionCard(
                title: "Screen Recording",
                subtitle: "Required by ScreenCaptureKit to capture pixels and snap windows.",
                granted: PermissionsManager.hasScreenRecording
            ) {
                PermissionsManager.openScreenRecordingSettings()
            }

            permissionCard(
                title: "Accessibility (Optional)",
                subtitle: "Only needed for upcoming scrolling capture auto-scroll.",
                granted: PermissionsManager.hasAccessibility
            ) {
                PermissionsManager.openAccessibilitySettings()
            }
        }
    }

    private func permissionCard(
        title: String,
        subtitle: String,
        granted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            KubaiIconView(name: granted ? .shieldCheck : .shieldAlert, size: 20)
                .foregroundStyle(granted ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(subtitle).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer()
            Button(granted ? "Granted" : "Open Settings", action: action)
                .disabled(granted)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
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

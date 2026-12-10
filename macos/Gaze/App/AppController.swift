import AppKit
import CoreGraphics
import UniformTypeIdentifiers

@MainActor
final class AppController {
    let settingsStore = SettingsStore()
    private let statusBar = StatusBarController()
    private let hotkeyManager = HotkeyManager()
    private lazy var preferencesController = PreferencesWindowController(store: settingsStore)

    private var activeOverlay: OverlayPanel?
    private var pinnedPanels: [PinPanel] = []
    private var isCapturing = false
    private var lastAppliedHotkeys: HotkeyConfig?

    func start() {
        statusBar.onCaptureArea = { [weak self] in self?.startAreaCapture() }
        statusBar.onCaptureFullscreen = { [weak self] in self?.startFullscreenCapture() }
        statusBar.onPinClipboard = { [weak self] in self?.pinClipboardImage() }
        statusBar.onOpenFolder = { [weak self] in self?.openScreenshotsFolder() }
        statusBar.onOpenPreferences = { [weak self] in self?.preferencesController.show() }
        statusBar.onQuit = { NSApp.terminate(nil) }

        hotkeyManager.onTrigger = { [weak self] action in
            switch action {
            case .captureArea:
                self?.startAreaCapture()
            case .captureFullscreen:
                self?.startFullscreenCapture()
            case .captureWindow:
                self?.startAreaCapture()
            case .openClipboard:
                self?.pinClipboardImage()
            }
        }
        hotkeyManager.onEscapePressed = { [weak self] in
            self?.activeOverlay?.handleEscapeKey()
        }

        settingsStore.onSettingsChanged = { [weak self] newSettings in
            guard let self else { return }
            if self.lastAppliedHotkeys != newSettings.hotkeys {
                self.lastAppliedHotkeys = newSettings.hotkeys
                self.hotkeyManager.apply(config: newSettings.hotkeys)
                self.statusBar.rebuildMenu(hotkeys: newSettings.hotkeys)
            }
        }

        lastAppliedHotkeys = settingsStore.settings.hotkeys
        hotkeyManager.apply(config: settingsStore.settings.hotkeys)
        statusBar.rebuildMenu(hotkeys: settingsStore.settings.hotkeys)

        // Support optional `--open-preferences` or `--demo-overlay` CLI flags for verification
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--open-preferences") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.preferencesController.show()
            }
        }
        if args.contains("--demo-overlay") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.startAreaCapture(demoSelection: true)
            }
        }
    }

    func startAreaCapture(demoSelection: Bool = false) {
        guard !isCapturing else { return }
        if activeOverlay != nil {
            dismissActiveOverlay()
            return
        }

        if !PermissionsManager.hasScreenRecording {
            PermissionsManager.requestScreenRecording()
            showPermissionAlert()
            return
        }

        isCapturing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isCapturing = false }
            do {
                let snapshot = try await CaptureEngine.captureActiveDisplay()
                let initialRect: CGRect? = demoSelection
                    ? CGRect(
                        x: round(snapshot.screenFrame.width * 0.22),
                        y: round(snapshot.screenFrame.height * 0.20),
                        width: round(snapshot.screenFrame.width * 0.56),
                        height: round(snapshot.screenFrame.height * 0.52)
                    )
                    : nil

                self.presentOverlay(snapshot: snapshot, initialSelection: initialRect)
            } catch {
                self.showErrorAlert(error.localizedDescription)
            }
        }
    }

    func startFullscreenCapture() {
        guard !isCapturing else { return }
        if activeOverlay != nil {
            dismissActiveOverlay()
        }
        if !PermissionsManager.hasScreenRecording {
            PermissionsManager.requestScreenRecording()
            showPermissionAlert()
            return
        }

        isCapturing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isCapturing = false }
            do {
                let snapshot = try await CaptureEngine.captureActiveDisplay()
                let fullRect = CGRect(origin: .zero, size: snapshot.screenFrame.size)
                self.presentOverlay(snapshot: snapshot, initialSelection: fullRect)
            } catch {
                self.showErrorAlert(error.localizedDescription)
            }
        }
    }

    private func presentOverlay(snapshot: DisplaySnapshot, initialSelection: CGRect?) {
        let panel = OverlayPanel(
            snapshot: snapshot,
            settings: settingsStore.settings,
            initialSelection: initialSelection
        ) { [weak self] action in
            self?.handleOverlayAction(action)
        }
        panel.canvasView.onInlineTextEditingChanged = { [weak self] isEditing in
            guard let self, self.activeOverlay === panel else { return }
            self.hotkeyManager.setEscapeInterceptEnabled(!isEditing)
        }
        panel.canvasView.onEditorDefaultsChanged = { [weak self] editorDefaults in
            guard let self else { return }
            if self.settingsStore.settings.editor != editorDefaults {
                self.settingsStore.settings.editor = editorDefaults
            }
        }
        activeOverlay = panel
        panel.present()
        hotkeyManager.setEscapeInterceptEnabled(true)
    }

    private func dismissActiveOverlay() {
        hotkeyManager.setEscapeInterceptEnabled(false)
        activeOverlay?.dismiss()
        activeOverlay = nil
    }

    private func handleOverlayAction(_ action: OverlayAction) {
        dismissActiveOverlay()

        switch action {
        case .cancel:
            break
        case .copy(let image, let pointSize):
            copyImageToPasteboard(image, pointSize: pointSize)
            playFeedbackSound()
        case .save(let image, let pointSize):
            saveImageToFolder(image)
            if settingsStore.settings.copyAfterSave {
                copyImageToPasteboard(image, pointSize: pointSize)
            }
            playFeedbackSound()
        case .pin(let image, let screenRect):
            spawnPinPanel(image: image, screenRect: screenRect)
            playFeedbackSound()
        }
    }

    func pinClipboardImage() {
        let pb = NSPasteboard.general
        guard let nsImage = NSImage(pasteboard: pb),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else {
            NSSound.beep()
            return
        }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let scale = screen?.backingScaleFactor ?? 2.0
        var w = CGFloat(cgImage.width) / scale
        var h = CGFloat(cgImage.height) / scale
        let maxW = screenFrame.width * 0.7
        let maxH = screenFrame.height * 0.7
        if w > maxW || h > maxH {
            let ratio = min(maxW / w, maxH / h)
            w *= ratio
            h *= ratio
        }
        let rect = CGRect(
            x: round(screenFrame.midX - w * 0.5),
            y: round(screenFrame.midY - h * 0.5),
            width: round(w),
            height: round(h)
        )
        spawnPinPanel(image: cgImage, screenRect: rect)
    }

    private func spawnPinPanel(image: CGImage, screenRect: CGRect) {
        let pin = PinPanel(image: image, screenRect: screenRect)
        pin.onCopy = { [weak self] img, size in
            self?.copyImageToPasteboard(img, pointSize: size)
            self?.playFeedbackSound()
        }
        pin.onSave = { [weak self] img, _ in
            self?.saveImageToFolder(img)
            self?.playFeedbackSound()
        }
        pin.onClosed = { [weak self] closed in
            self?.pinnedPanels.removeAll { $0 === closed }
        }
        pinnedPanels.append(pin)
        pin.present()
    }

    private func copyImageToPasteboard(_ image: CGImage, pointSize: NSSize) {
        Self.writeImage(image, pointSize: pointSize, to: .general)
    }

    static func writeImage(_ image: CGImage, pointSize: NSSize, to pb: NSPasteboard) {
        pb.clearContents()
        let item = NSPasteboardItem()
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = pointSize
        if let pngData = rep.representation(using: .png, properties: [:]) {
            item.setData(pngData, forType: .png)
        }
        if let tiffData = rep.tiffRepresentation {
            item.setData(tiffData, forType: .tiff)
        }
        pb.writeObjects([item])
    }

    private func saveImageToFolder(_ image: CGImage) {
        let dir = settingsStore.ensureScreenshotsDirectory()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let stamp = formatter.string(from: Date())
        let url = dir.appendingPathComponent("Gaze-\(stamp).png")

        let rep = NSBitmapImageRep(cgImage: image)
        if let pngData = rep.representation(using: .png, properties: [:]) {
            try? pngData.write(to: url, options: .atomic)
        }
    }

    private func openScreenshotsFolder() {
        let dir = settingsStore.ensureScreenshotsDirectory()
        NSWorkspace.shared.open(dir)
    }

    private func playFeedbackSound() {
        guard settingsStore.settings.playSound else { return }
        NSSound(named: NSSound.Name("Pop"))?.play()
    }

    private func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "Screen Recording Permission Required"
        alert.informativeText = "Gaze uses macOS ScreenCaptureKit to capture screenshots and detect windows. Enable Gaze in System Settings → Privacy & Security → Screen Recording, then retry."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            PermissionsManager.openScreenRecordingSettings()
        }
    }

    private func showErrorAlert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Gaze Capture Error"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

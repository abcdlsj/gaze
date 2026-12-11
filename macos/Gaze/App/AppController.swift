import AppKit
import CoreGraphics
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class AppController {
    let settingsStore = SettingsStore()
    private let statusBar = StatusBarController()
    private let hotkeyManager = HotkeyManager()
    private lazy var preferencesController = PreferencesWindowController(store: settingsStore)

    private var activeOverlay: OverlayPanel?
    private var activeSnapshot: DisplaySnapshot?
    private var activeScrollingController: ScrollingCaptureController?
    private var timedCaptureTask: Task<Void, Never>?
    private var pinnedPanels: [PinPanel] = []
    private var isCapturing = false
    private var lastAppliedHotkeys: HotkeyConfig?
    private var lastAppliedLaunchAtLogin: Bool?

    func start() {
        statusBar.setScreenshotsFolderProvider { [weak self] in
            self?.settingsStore.settings.screenshotsFolder ?? AppSettings.defaultScreenshotsFolder
        }
        statusBar.onCaptureArea = { [weak self] in self?.startAreaCapture() }
        statusBar.onCaptureFullscreen = { [weak self] in self?.startFullscreenCapture() }
        statusBar.onCaptureScrolling = { [weak self] in self?.startScrollingCapture() }
        statusBar.onCaptureOCR = { [weak self] in self?.startOCRCapture() }
        statusBar.onTimedCapture = { [weak self] seconds in self?.startTimedCapture(seconds: seconds) }
        statusBar.onPinClipboard = { [weak self] in self?.pinClipboardImage() }
        statusBar.onOpenFolder = { [weak self] in self?.openScreenshotsFolder() }
        statusBar.onOpenRecentFile = { url in NSWorkspace.shared.open(url) }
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
            case .captureScrolling:
                self?.startScrollingCapture()
            case .captureOCR:
                self?.startOCRCapture()
            case .openClipboard:
                self?.pinClipboardImage()
            }
        }
        hotkeyManager.onEscapePressed = { [weak self] in
            if let scrolling = self?.activeScrollingController {
                scrolling.stop(discard: false)
                return
            }
            self?.activeOverlay?.handleEscapeKey()
        }

        settingsStore.onSettingsChanged = { [weak self] newSettings in
            guard let self else { return }
            if self.lastAppliedHotkeys != newSettings.hotkeys {
                self.lastAppliedHotkeys = newSettings.hotkeys
                self.settingsStore.hotkeyErrors = self.hotkeyManager.apply(config: newSettings.hotkeys)
                self.statusBar.rebuildMenu(hotkeys: newSettings.hotkeys)
            }
            if self.lastAppliedLaunchAtLogin != newSettings.launchAtLogin {
                self.lastAppliedLaunchAtLogin = newSettings.launchAtLogin
                Self.syncLaunchAtLogin(newSettings.launchAtLogin)
            }
        }

        lastAppliedHotkeys = settingsStore.settings.hotkeys
        lastAppliedLaunchAtLogin = settingsStore.settings.launchAtLogin
        settingsStore.hotkeyErrors = hotkeyManager.apply(config: settingsStore.settings.hotkeys)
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

    func startAreaCapture(demoSelection: Bool = false, mode: OverlayMode = .annotate) {
        guard !isCapturing else { return }
        if let scrolling = activeScrollingController {
            scrolling.stop(discard: true)
            return
        }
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
                let excludedIDs = self.ownCaptureChromeWindowIDs()
                let snapshot = try await CaptureEngine.captureActiveDisplay(excludingWindowIDs: excludedIDs)
                let initialRect: CGRect? = demoSelection
                    ? CGRect(
                        x: round(snapshot.screenFrame.width * 0.22),
                        y: round(snapshot.screenFrame.height * 0.20),
                        width: round(snapshot.screenFrame.width * 0.56),
                        height: round(snapshot.screenFrame.height * 0.52)
                    )
                    : nil

                self.presentOverlay(snapshot: snapshot, mode: mode, initialSelection: initialRect)
            } catch {
                self.showErrorAlert(error.localizedDescription)
            }
        }
    }

    func startScrollingCapture() {
        startAreaCapture(mode: .scrolling)
    }

    func startOCRCapture() {
        startAreaCapture(mode: .ocr)
    }

    func startTimedCapture(seconds: Int) {
        timedCaptureTask?.cancel()
        let clamped = max(1, min(30, seconds))
        timedCaptureTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for remaining in stride(from: clamped, through: 1, by: -1) {
                guard !Task.isCancelled else {
                    CaptureHUDToast.shared.hide()
                    return
                }
                CaptureHUDToast.shared.showPersistent(
                    message: "Capturing in \(remaining)…",
                    icon: .camera
                )
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            CaptureHUDToast.shared.hide()
            guard !Task.isCancelled else { return }
            // Brief settle so HUD is completely off-screen before snapshot
            try? await Task.sleep(nanoseconds: 80_000_000)
            self.startAreaCapture()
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
                let excludedIDs = self.ownCaptureChromeWindowIDs()
                let snapshot = try await CaptureEngine.captureActiveDisplay(excludingWindowIDs: excludedIDs)
                let fullRect = CGRect(origin: .zero, size: snapshot.screenFrame.size)
                self.presentOverlay(snapshot: snapshot, mode: .annotate, initialSelection: fullRect)
            } catch {
                self.showErrorAlert(error.localizedDescription)
            }
        }
    }

    private func presentOverlay(
        snapshot: DisplaySnapshot,
        mode: OverlayMode,
        initialSelection: CGRect?,
        overrideSourceImage: CGImage? = nil
    ) {
        activeSnapshot = snapshot
        let panel = OverlayPanel(
            snapshot: snapshot,
            settings: settingsStore.settings,
            mode: mode,
            initialSelection: initialSelection,
            overrideSourceImage: overrideSourceImage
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

    nonisolated static func validWindowID(from windowNumber: Int) -> CGWindowID? {
        guard windowNumber > 0 else { return nil }
        return CGWindowID(exactly: windowNumber)
    }

    private func ownCaptureChromeWindowIDs() -> Set<CGWindowID> {
        var keepWindows = Set<ObjectIdentifier>()
        if let prefsWindow = preferencesController.preferencesWindow {
            keepWindows.insert(ObjectIdentifier(prefsWindow))
        }
        for pin in pinnedPanels {
            keepWindows.insert(ObjectIdentifier(pin))
        }

        var excluded = Set<CGWindowID>()
        for win in NSApp.windows {
            guard !keepWindows.contains(ObjectIdentifier(win)),
                  let wid = Self.validWindowID(from: win.windowNumber)
            else {
                continue
            }
            excluded.insert(wid)
        }
        if let hudID = CaptureHUDToast.shared.windowID {
            excluded.insert(hudID)
        }
        return excluded
    }

    private func dismissActiveOverlay() {
        hotkeyManager.setEscapeInterceptEnabled(false)
        activeOverlay?.dismiss()
        activeOverlay = nil
    }

    private func handleOverlayAction(_ action: OverlayAction) {
        let snapshot = activeSnapshot
        dismissActiveOverlay()
        activeSnapshot = nil

        switch action {
        case .cancel:
            break
        case .copy(let image, let pointSize):
            copyImageToPasteboard(image, pointSize: pointSize)
            playFeedbackSound()
            CaptureHUDToast.shared.show(message: "Copied to Clipboard", icon: .copy)
        case .save(let image, let pointSize):
            switch saveImageToFolder(image) {
            case .success(let filename):
                if settingsStore.settings.copyAfterSave {
                    copyImageToPasteboard(image, pointSize: pointSize)
                }
                playFeedbackSound()
                CaptureHUDToast.shared.show(message: "Saved \(filename)", icon: .save)
            case .failure(let error):
                // Preserve the screenshot on the clipboard so a disk write failure never drops it.
                copyImageToPasteboard(image, pointSize: pointSize)
                NSSound.beep()
                CaptureHUDToast.shared.show(
                    message: "Save failed (copied to clipboard): \(error.localizedDescription)",
                    icon: .close,
                    duration: 3.2
                )
            }
        case .pin(let image, let screenRect):
            spawnPinPanel(image: image, screenRect: screenRect)
            playFeedbackSound()
        case .ocr(let image):
            runOCRAndCopy(image)
        case .scrollingRegion(let regionLocal):
            guard let snapshot else { return }
            beginScrollingSession(snapshot: snapshot, regionLocal: regionLocal)
        case .copiedColor(let hex):
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(hex, forType: .string)
            playFeedbackSound()
            CaptureHUDToast.shared.show(message: "Copied \(hex)", icon: .palette)
        }
    }

    private func runOCRAndCopy(_ image: CGImage) {
        CaptureHUDToast.shared.showPersistent(message: "Recognizing text…", icon: .scan)
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let text = try await OCREngine.recognizeText(in: image)
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
                self.playFeedbackSound()
                let preview = text.count > 28 ? "\(text.count) chars copied (OCR)" : "Copied: \(text)"
                CaptureHUDToast.shared.show(message: preview, icon: .scan, duration: 2.0)
            } catch {
                CaptureHUDToast.shared.show(
                    message: error.localizedDescription,
                    icon: .shieldAlert,
                    duration: 2.2
                )
            }
        }
    }

    private func beginScrollingSession(snapshot: DisplaySnapshot, regionLocal: CGRect) {
        let controller = ScrollingCaptureController(
            displayID: snapshot.displayID,
            screenFrame: snapshot.screenFrame,
            backingScale: snapshot.backingScale,
            regionLocal: regionLocal,
            maxHeightPixels: settingsStore.settings.scrollingMaxHeight,
            speed: settingsStore.settings.scrollingSpeed
        ) { [weak self] stitched in
            guard let self else { return }
            self.activeScrollingController = nil
            self.hotkeyManager.setEscapeInterceptEnabled(false)
            guard let image = stitched else { return }

            let scale = max(1.0, snapshot.backingScale)
            let imgW = CGFloat(image.width) / scale
            let imgH = CGFloat(image.height) / scale
            let screenSize = snapshot.screenFrame.size
            // Fit stitched scrolling capture comfortably inside the display with room for the floating toolbar
            let maxW = screenSize.width * 0.78
            let maxH = screenSize.height * 0.76
            let fitScale = min(1.0, min(maxW / max(1, imgW), maxH / max(1, imgH)))
            let displayW = round(max(120, imgW * fitScale))
            let displayH = round(max(120, imgH * fitScale))
            let fittedSelection = CGRect(
                x: round((screenSize.width - displayW) * 0.5),
                y: round(max(36, (screenSize.height - displayH) * 0.5 - 18)),
                width: displayW,
                height: displayH
            )

            self.playFeedbackSound()
            self.presentOverlay(
                snapshot: snapshot,
                mode: .annotate,
                initialSelection: fittedSelection,
                overrideSourceImage: image
            )
        }

        activeScrollingController = controller
        hotkeyManager.setEscapeInterceptEnabled(true)
        controller.start()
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
            CaptureHUDToast.shared.show(message: "Copied to Clipboard", icon: .copy)
        }
        pin.onSave = { [weak self] img, size in
            guard let self else { return }
            switch self.saveImageToFolder(img) {
            case .success(let name):
                self.playFeedbackSound()
                CaptureHUDToast.shared.show(message: "Saved \(name)", icon: .save)
            case .failure(let error):
                self.copyImageToPasteboard(img, pointSize: size)
                NSSound.beep()
                CaptureHUDToast.shared.show(
                    message: "Save failed (copied to clipboard): \(error.localizedDescription)",
                    icon: .close,
                    duration: 3.2
                )
            }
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

    private func saveImageToFolder(_ image: CGImage) -> Result<String, Error> {
        let dir = URL(fileURLWithPath: settingsStore.settings.screenshotsFolder, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd-HHmmss"
            let stamp = formatter.string(from: Date())
            let filename = "Gaze-\(stamp).png"
            let url = dir.appendingPathComponent(filename)

            let rep = NSBitmapImageRep(cgImage: image)
            guard let pngData = rep.representation(using: .png, properties: [:]) else {
                throw NSError(
                    domain: "dev.abcdlsj.gaze",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"]
                )
            }
            try pngData.write(to: url, options: .atomic)
            return .success(filename)
        } catch {
            return .failure(error)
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

    private static func syncLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled {
                    try service.register()
                }
            } else {
                if service.status == .enabled {
                    try service.unregister()
                }
            }
        } catch {
            // Silently ignore when running from unsigned dev/test bundles
        }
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

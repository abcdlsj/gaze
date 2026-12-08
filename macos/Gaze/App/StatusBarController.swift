import AppKit

@MainActor
final class StatusBarController {
    private let statusItem: NSStatusItem
    var onCaptureArea: (() -> Void)?
    var onCaptureFullscreen: (() -> Void)?
    var onPinClipboard: (() -> Void)?
    var onOpenFolder: (() -> Void)?
    var onOpenPreferences: (() -> Void)?
    var onQuit: (() -> Void)?

    init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = Self.makeTrayIcon()
            button.toolTip = "Gaze — Screenshot & In-Place Annotation"
        }
        rebuildMenu(hotkeys: HotkeyConfig())
    }

    private static func makeTrayIcon() -> NSImage {
        if let url = Bundle.main.url(forResource: "TrayIcon", withExtension: "png"),
           let image = NSImage(contentsOf: url)
        {
            image.size = NSSize(width: 22, height: 22)
            image.isTemplate = true
            return image
        }
        return KubaiIcon.image(.aperture, size: 17, strokeWidth: 1.8)
    }

    func rebuildMenu(hotkeys: HotkeyConfig) {
        let menu = NSMenu()

        let areaTitle = hotkeys.captureArea.isEmpty
            ? "Capture Area & Annotate"
            : "Capture Area & Annotate   (\(hotkeys.captureArea))"
        let areaItem = NSMenuItem(title: areaTitle, action: #selector(handleCaptureArea), keyEquivalent: "")
        areaItem.target = self
        areaItem.image = KubaiIcon.image(.crop, size: 15)
        menu.addItem(areaItem)

        let fullItem = NSMenuItem(title: "Capture Fullscreen", action: #selector(handleCaptureFullscreen), keyEquivalent: "")
        fullItem.target = self
        fullItem.image = KubaiIcon.image(.monitor, size: 15)
        menu.addItem(fullItem)

        let clipItem = NSMenuItem(title: "Pin Clipboard Image", action: #selector(handlePinClipboard), keyEquivalent: "")
        clipItem.target = self
        clipItem.image = KubaiIcon.image(.clipboard, size: 15)
        menu.addItem(clipItem)

        menu.addItem(.separator())

        let folderItem = NSMenuItem(title: "Open Screenshots Folder", action: #selector(handleOpenFolder), keyEquivalent: "")
        folderItem.target = self
        folderItem.image = KubaiIcon.image(.folderOpen, size: 15)
        menu.addItem(folderItem)

        let prefsItem = NSMenuItem(title: "Preferences…", action: #selector(handlePreferences), keyEquivalent: ",")
        prefsItem.target = self
        prefsItem.image = KubaiIcon.image(.settings, size: 15)
        menu.addItem(prefsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Gaze", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func handleCaptureArea() { onCaptureArea?() }
    @objc private func handleCaptureFullscreen() { onCaptureFullscreen?() }
    @objc private func handlePinClipboard() { onPinClipboard?() }
    @objc private func handleOpenFolder() { onOpenFolder?() }
    @objc private func handlePreferences() { onOpenPreferences?() }
    @objc private func handleQuit() { onQuit?() }
}

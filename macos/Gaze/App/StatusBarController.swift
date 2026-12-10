import AppKit

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var recentSubmenu = NSMenu()
    private var screenshotsFolderProvider: (() -> String)?

    var onCaptureArea: (() -> Void)?
    var onCaptureFullscreen: (() -> Void)?
    var onCaptureScrolling: (() -> Void)?
    var onCaptureOCR: (() -> Void)?
    var onTimedCapture: ((Int) -> Void)?
    var onPinClipboard: (() -> Void)?
    var onOpenFolder: (() -> Void)?
    var onOpenRecentFile: ((URL) -> Void)?
    var onOpenPreferences: (() -> Void)?
    var onQuit: (() -> Void)?

    init(screenshotsFolderProvider: (() -> String)? = nil) {
        self.screenshotsFolderProvider = screenshotsFolderProvider
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        if let button = statusItem.button {
            button.image = Self.makeTrayIcon()
            button.toolTip = "Gaze — Screenshot, Scrolling & OCR"
        }
        menu.delegate = self
        menu.autoenablesItems = false
        rebuildMenu(hotkeys: HotkeyConfig())
        statusItem.menu = menu
    }

    func setScreenshotsFolderProvider(_ provider: @escaping () -> String) {
        self.screenshotsFolderProvider = provider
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

    private static let menuIconSize: CGFloat = 13.5

    func rebuildMenu(hotkeys: HotkeyConfig) {
        menu.removeAllItems()

        // Group 1: Capture modes
        menu.addItem(makeItem(
            title: "Area",
            icon: .crop,
            shortcut: hotkeys.captureArea,
            action: #selector(handleCaptureArea)
        ))
        menu.addItem(makeItem(
            title: "Fullscreen",
            icon: .monitor,
            shortcut: hotkeys.captureFullscreen,
            action: #selector(handleCaptureFullscreen)
        ))
        menu.addItem(makeItem(
            title: "Scrolling",
            icon: .scroll,
            shortcut: hotkeys.captureScrolling,
            action: #selector(handleCaptureScrolling)
        ))
        menu.addItem(makeItem(
            title: "OCR",
            icon: .scan,
            shortcut: hotkeys.captureOCR,
            action: #selector(handleCaptureOCR)
        ))

        // Timed Capture submenu
        let timedItem = NSMenuItem(title: "Timer", action: nil, keyEquivalent: "")
        timedItem.image = KubaiIcon.image(.camera, size: Self.menuIconSize)
        let timedMenu = NSMenu()
        for seconds in [3, 5, 10] {
            let item = NSMenuItem(
                title: "\(seconds)s",
                action: #selector(handleTimedCapture(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = seconds
            timedMenu.addItem(item)
        }
        timedItem.submenu = timedMenu
        menu.addItem(timedItem)

        menu.addItem(.separator())

        // Group 2: Clipboard & Recents
        menu.addItem(makeItem(
            title: "Pin Clipboard",
            icon: .pin,
            shortcut: hotkeys.openClipboard,
            action: #selector(handlePinClipboard)
        ))

        let recentItem = NSMenuItem(title: "Recent", action: nil, keyEquivalent: "")
        recentItem.image = KubaiIcon.image(.eye, size: Self.menuIconSize)
        recentSubmenu = NSMenu()
        recentItem.submenu = recentSubmenu
        menu.addItem(recentItem)

        let folderItem = NSMenuItem(
            title: "Open Folder",
            action: #selector(handleOpenFolder),
            keyEquivalent: ""
        )
        folderItem.target = self
        folderItem.image = KubaiIcon.image(.folderOpen, size: Self.menuIconSize)
        menu.addItem(folderItem)

        menu.addItem(.separator())

        // Group 3: App
        let prefsItem = NSMenuItem(title: "Settings…", action: #selector(handlePreferences), keyEquivalent: ",")
        prefsItem.target = self
        prefsItem.image = KubaiIcon.image(.settings, size: Self.menuIconSize)
        menu.addItem(prefsItem)

        let quitItem = NSMenuItem(title: "Quit", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        populateRecentCaptures()
    }

    private func populateRecentCaptures() {
        recentSubmenu.removeAllItems()
        guard let folderPath = screenshotsFolderProvider?() else {
            addEmptyRecentItem()
            return
        }
        let dirURL = URL(fileURLWithPath: folderPath, isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            addEmptyRecentItem()
            return
        }

        let imageExts: Set<String> = ["png", "jpg", "jpeg", "webp"]
        let recent = files
            .filter { imageExts.contains($0.pathExtension.lowercased()) }
            .sorted { lhs, rhs in
                let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return lDate > rDate
            }
            .prefix(6)

        if recent.isEmpty {
            addEmptyRecentItem()
            return
        }

        for fileURL in recent {
            let item = NSMenuItem(
                title: fileURL.lastPathComponent,
                action: #selector(handleOpenRecent(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = fileURL
            recentSubmenu.addItem(item)
        }
    }

    private func addEmptyRecentItem() {
        let empty = NSMenuItem(title: "Empty", action: nil, keyEquivalent: "")
        empty.isEnabled = false
        recentSubmenu.addItem(empty)
    }

    private func makeItem(
        title: String,
        icon: KubaiIconName,
        shortcut: String,
        action: Selector
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = KubaiIcon.image(icon, size: Self.menuIconSize)
        if let parsed = HotkeyManager.menuKeyEquivalent(for: shortcut) {
            item.keyEquivalent = parsed.key
            item.keyEquivalentModifierMask = parsed.modifiers
        }
        return item
    }

    @objc private func handleCaptureArea() { onCaptureArea?() }
    @objc private func handleCaptureFullscreen() { onCaptureFullscreen?() }
    @objc private func handleCaptureScrolling() { onCaptureScrolling?() }
    @objc private func handleCaptureOCR() { onCaptureOCR?() }
    @objc private func handleTimedCapture(_ sender: NSMenuItem) { onTimedCapture?(sender.tag) }
    @objc private func handlePinClipboard() { onPinClipboard?() }
    @objc private func handleOpenFolder() { onOpenFolder?() }
    @objc private func handleOpenRecent(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL {
            onOpenRecentFile?(url)
        }
    }
    @objc private func handlePreferences() { onOpenPreferences?() }
    @objc private func handleQuit() { onQuit?() }
}

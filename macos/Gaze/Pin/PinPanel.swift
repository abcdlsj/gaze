import AppKit
import CoreGraphics

/// Always-on-top native floating `NSPanel` for pinned screenshots.
/// Supports drag-to-move, scroll-to-zoom, opacity toggle, context menu (Copy / Save / Close), and Esc to dismiss.
@MainActor
final class PinPanel: NSPanel {
    let cgImage: CGImage
    private let baseSize: NSSize
    private var zoomScale: CGFloat = 1.0
    var onCopy: ((CGImage, NSSize) -> Void)?
    var onSave: ((CGImage, NSSize) -> Void)?
    var onClosed: ((PinPanel) -> Void)?

    init(image: CGImage, screenRect: CGRect) {
        self.cgImage = image
        self.baseSize = screenRect.size

        super.init(
            contentRect: screenRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false

        let content = PinContentView(image: image, panel: self)
        content.frame = NSRect(origin: .zero, size: screenRect.size)
        content.autoresizingMask = [.width, .height]
        contentView = content
        self.pinContentView = content
    }

    private weak var pinContentView: PinContentView?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func present() {
        orderFrontRegardless()
    }

    func adjustZoom(deltaY: CGFloat) {
        let factor: CGFloat = deltaY > 0 ? 1.06 : 0.94
        let next = max(0.25, min(3.5, zoomScale * factor))
        guard abs(next - zoomScale) > 0.001 else { return }
        zoomScale = next

        let newSize = NSSize(width: round(baseSize.width * zoomScale), height: round(baseSize.height * zoomScale))
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let newFrame = NSRect(
            x: round(center.x - newSize.width * 0.5),
            y: round(center.y - newSize.height * 0.5),
            width: newSize.width,
            height: newSize.height
        )
        setFrame(newFrame, display: true)
        pinContentView?.showZoomBadge(percent: Int(round(zoomScale * 100)))
    }

    func dismissPin() {
        orderOut(nil)
        close()
        onClosed?(self)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            dismissPin()
            return
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags.contains(.command) {
            if key == "c" {
                onCopy?(cgImage, baseSize)
                return
            }
            if key == "s" {
                onSave?(cgImage, baseSize)
                return
            }
            if key == "w" {
                dismissPin()
                return
            }
        }
        super.keyDown(with: event)
    }
}

@MainActor
private final class PinContentView: NSView {
    private let image: NSImage
    private weak var panel: PinPanel?
    private let zoomBadge = NSTextField(labelWithString: "")
    private var hideBadgeWorkItem: DispatchWorkItem?

    init(image cgImage: CGImage, panel: PinPanel) {
        self.image = NSImage(cgImage: cgImage, size: panel.frame.size)
        self.panel = panel
        super.init(frame: NSRect(origin: .zero, size: panel.frame.size))
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor

        zoomBadge.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        zoomBadge.textColor = GazeTheme.hudPillTextNS
        zoomBadge.alignment = .center
        zoomBadge.wantsLayer = true
        zoomBadge.layer?.backgroundColor = GazeTheme.hudPillBgNS.cgColor
        zoomBadge.layer?.cornerRadius = 6
        zoomBadge.layer?.borderWidth = 0.5
        zoomBadge.layer?.borderColor = GazeTheme.hudPillBorderNS.cgColor
        zoomBadge.alphaValue = 0
        addSubview(zoomBadge)
    }

    func showZoomBadge(percent: Int) {
        zoomBadge.stringValue = " \(percent)% "
        zoomBadge.sizeToFit()
        let w = zoomBadge.frame.width + 10
        let h: CGFloat = 22
        zoomBadge.frame = NSRect(x: 10, y: 10, width: w, height: h)
        zoomBadge.alphaValue = 1

        hideBadgeWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                self?.zoomBadge.animator().alphaValue = 0
            }
        }
        hideBadgeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: work)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        image.draw(in: bounds)
    }

    override func scrollWheel(with event: NSEvent) {
        panel?.adjustZoom(deltaY: event.scrollingDeltaY)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            panel?.dismissPin()
            return
        }
        super.mouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()

        let copyItem = NSMenuItem(title: "Copy Image", action: #selector(handleCopy), keyEquivalent: "c")
        copyItem.target = self
        copyItem.image = KubaiIcon.image(.copy, size: 15)
        menu.addItem(copyItem)

        let saveItem = NSMenuItem(title: "Save to Folder", action: #selector(handleSave), keyEquivalent: "s")
        saveItem.target = self
        saveItem.image = KubaiIcon.image(.save, size: 15)
        menu.addItem(saveItem)

        menu.addItem(.separator())

        let opacityMenu = NSMenu()
        for pct in [100, 85, 65, 45] {
            let item = NSMenuItem(title: "\(pct)%", action: #selector(handleOpacity(_:)), keyEquivalent: "")
            item.tag = pct
            item.target = self
            opacityMenu.addItem(item)
        }
        let opacityRoot = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
        opacityRoot.submenu = opacityMenu
        opacityRoot.image = KubaiIcon.image(.eye, size: 15)
        menu.addItem(opacityRoot)

        menu.addItem(.separator())

        let closeItem = NSMenuItem(title: "Close Pin", action: #selector(handleClose), keyEquivalent: "w")
        closeItem.target = self
        closeItem.image = KubaiIcon.image(.close, size: 15)
        menu.addItem(closeItem)

        return menu
    }

    @objc private func handleCopy() {
        guard let panel else { return }
        panel.onCopy?(panel.cgImage, bounds.size)
    }

    @objc private func handleSave() {
        guard let panel else { return }
        panel.onSave?(panel.cgImage, bounds.size)
    }

    @objc private func handleOpacity(_ sender: NSMenuItem) {
        panel?.alphaValue = CGFloat(sender.tag) / 100.0
    }

    @objc private func handleClose() {
        panel?.dismissPin()
    }
}

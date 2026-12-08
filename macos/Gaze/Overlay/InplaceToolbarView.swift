import AppKit

/// Compact macOS icon button with Kubai vector icon, smooth hover & active pill ring.
final class KubaiToolbarButton: NSView {
    let iconName: KubaiIconName
    var onClick: (() -> Void)?

    var isActive: Bool = false { didSet { needsDisplay = true } }
    var isEnabled: Bool = true { didSet { needsDisplay = true } }
    var isAccent: Bool = false { didSet { needsDisplay = true } }
    var isDestructiveHover: Bool = false { didSet { needsDisplay = true } }

    private var isHovered = false
    private var isPressed = false
    private var trackingArea: NSTrackingArea?

    init(
        icon: KubaiIconName,
        tooltip: String,
        size: CGFloat = 30,
        isAccent: Bool = false,
        isDestructiveHover: Bool = false,
        onClick: (() -> Void)? = nil
    ) {
        self.iconName = icon
        self.isAccent = isAccent
        self.isDestructiveHover = isDestructiveHover
        self.onClick = onClick
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        self.toolTip = tooltip
        self.wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { frame.size }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        isPressed = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isPressed = true
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if inside {
            onClick?()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let radius: CGFloat = 7
        let pill = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)

        let accentBlue = NSColor(srgbRed: 0.0, green: 0.478, blue: 1.0, alpha: 1.0)
        let accentBlueDark = NSColor(srgbRed: 0.0, green: 0.40, blue: 0.84, alpha: 1.0)
        let destructiveRed = NSColor(srgbRed: 0.843, green: 0.0, blue: 0.082, alpha: 1.0)

        var bgColor: NSColor?
        var ringColor: NSColor?
        var iconColor: NSColor

        if !isEnabled {
            iconColor = NSColor.labelColor.withAlphaComponent(0.26)
        } else if isActive {
            bgColor = accentBlue.withAlphaComponent(0.14)
            ringColor = accentBlue.withAlphaComponent(0.28)
            iconColor = accentBlueDark
        } else if isAccent {
            bgColor = isHovered ? accentBlue.withAlphaComponent(0.13) : nil
            iconColor = accentBlueDark
        } else if isDestructiveHover && isHovered {
            bgColor = NSColor.systemRed.withAlphaComponent(0.11)
            iconColor = destructiveRed
        } else {
            bgColor = isPressed
                ? NSColor.labelColor.withAlphaComponent(0.12)
                : (isHovered ? NSColor.labelColor.withAlphaComponent(0.075) : nil)
            iconColor = NSColor.labelColor.withAlphaComponent(0.88)
        }

        if let bgColor {
            ctx.addPath(pill)
            ctx.setFillColor(bgColor.cgColor)
            ctx.fillPath()
        }
        if let ringColor {
            let insetPill = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: radius - 0.5, cornerHeight: radius - 0.5, transform: nil)
            ctx.addPath(insetPill)
            ctx.setStrokeColor(ringColor.cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()
        }

        let iconSize: CGFloat = 17
        let img = KubaiIcon.image(iconName, size: iconSize, strokeWidth: 1.75, tint: iconColor)
        let drawRect = NSRect(
            x: round((bounds.width - iconSize) * 0.5),
            y: round((bounds.height - iconSize) * 0.5),
            width: iconSize,
            height: iconSize
        )
        img.draw(in: drawRect)
    }
}

/// Floating frosted-glass toolbar for in-place annotation, styled with Kubai Icons.
@MainActor
final class InplaceToolbarView: NSVisualEffectView {
    var onSelectTool: ((AnnotationTool) -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onPin: (() -> Void)?
    var onSave: (() -> Void)?
    var onCopy: (() -> Void)?
    var onCancel: (() -> Void)?

    private var toolButtons: [AnnotationTool: KubaiToolbarButton] = [:]
    private var undoButton: KubaiToolbarButton!
    private var redoButton: KubaiToolbarButton!

    static let barHeight: CGFloat = 40

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 520, height: Self.barHeight))
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.22
        layer?.shadowRadius = 14
        layer?.shadowOffset = CGSize(width: 0, height: -4)

        buildContents()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func buildContents() {
        let paddingX: CGFloat = 7
        let btnSize: CGFloat = 30
        let gap: CGFloat = 2
        let dividerWidth: CGFloat = 11

        var x = paddingX
        let y = round((Self.barHeight - btnSize) * 0.5)

        func addButton(_ button: KubaiToolbarButton) {
            button.frame = NSRect(x: x, y: y, width: btnSize, height: btnSize)
            addSubview(button)
            x += btnSize + gap
        }

        func addDivider() {
            x += 3
            let div = NSView(frame: NSRect(x: x, y: 11, width: 1, height: Self.barHeight - 22))
            div.wantsLayer = true
            div.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
            addSubview(div)
            x += dividerWidth - 3
        }

        // 8 canonical annotation tools (Kubai Icons)
        for tool in AnnotationTool.drawingTools {
            let btn = KubaiToolbarButton(
                icon: tool.icon,
                tooltip: "\(tool.label) (\(tool.shortcut))"
            ) { [weak self] in
                self?.onSelectTool?(tool)
            }
            toolButtons[tool] = btn
            addButton(btn)
        }

        addDivider()

        // Undo / Redo
        undoButton = KubaiToolbarButton(icon: .undo, tooltip: "Undo (⌘Z)") { [weak self] in
            self?.onUndo?()
        }
        redoButton = KubaiToolbarButton(icon: .redo, tooltip: "Redo (⌘⇧Z)") { [weak self] in
            self?.onRedo?()
        }
        addButton(undoButton)
        addButton(redoButton)

        addDivider()

        // Actions: Pin, Save, Cancel, Copy (primary accent)
        let pinBtn = KubaiToolbarButton(icon: .pin, tooltip: "Pin to Screen (⌘P)") { [weak self] in
            self?.onPin?()
        }
        let saveBtn = KubaiToolbarButton(icon: .save, tooltip: "Save to Folder (⌘S)") { [weak self] in
            self?.onSave?()
        }
        let cancelBtn = KubaiToolbarButton(
            icon: .close,
            tooltip: "Cancel (Esc)",
            isDestructiveHover: true
        ) { [weak self] in
            self?.onCancel?()
        }
        let copyBtn = KubaiToolbarButton(
            icon: .check,
            tooltip: "Copy to Clipboard (Enter / ⌘C)",
            isAccent: true
        ) { [weak self] in
            self?.onCopy?()
        }

        addButton(pinBtn)
        addButton(saveBtn)
        addButton(cancelBtn)
        addButton(copyBtn)

        let totalWidth = x - gap + paddingX
        frame = NSRect(x: 0, y: 0, width: totalWidth, height: Self.barHeight)
    }

    func sync(activeTool: AnnotationTool, canUndo: Bool, canRedo: Bool) {
        for (tool, btn) in toolButtons {
            btn.isActive = (tool == activeTool)
        }
        undoButton.isEnabled = canUndo
        redoButton.isEnabled = canRedo
    }
}

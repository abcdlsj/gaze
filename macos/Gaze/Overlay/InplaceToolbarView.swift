import AppKit

/// Compact macOS icon button with Kubai vector icon, smooth hover & refined active state.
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
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(false)
        NSCursor.arrow.set()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        NSCursor.setHiddenUntilMouseMoves(false)
        NSCursor.arrow.set()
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
        let radius: CGFloat = 7.5
        let pill = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)

        var bgColor: NSColor?
        var ringColor: NSColor?
        var iconColor: NSColor

        if !isEnabled {
            iconColor = GazeTheme.inkPrimaryNS.withAlphaComponent(0.24)
        } else if isAccent {
            bgColor = isPressed
                ? GazeTheme.accentNS.withAlphaComponent(0.18)
                : (isHovered ? GazeTheme.accentNS.withAlphaComponent(0.12) : nil)
            iconColor = GazeTheme.accentStrongNS
        } else if isActive {
            bgColor = GazeTheme.accentNS.withAlphaComponent(0.12)
            ringColor = GazeTheme.accentNS.withAlphaComponent(0.26)
            iconColor = GazeTheme.accentStrongNS
        } else if isDestructiveHover && isHovered {
            bgColor = GazeTheme.destructiveNS.withAlphaComponent(0.12)
            iconColor = GazeTheme.destructiveNS
        } else {
            bgColor = isPressed
                ? GazeTheme.pressFillNS
                : (isHovered ? GazeTheme.hoverFillNS : nil)
            iconColor = isHovered
                ? GazeTheme.inkPrimaryNS
                : GazeTheme.inkPrimaryNS.withAlphaComponent(0.82)
        }

        if let bgColor {
            ctx.addPath(pill)
            ctx.setFillColor(bgColor.cgColor)
            ctx.fillPath()
        }
        if let ringColor {
            let insetPill = CGPath(
                roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                cornerWidth: radius - 0.5,
                cornerHeight: radius - 0.5,
                transform: nil
            )
            ctx.addPath(insetPill)
            ctx.setStrokeColor(ringColor.cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()
        }

        let iconSize: CGFloat = 16.5
        let stroke: CGFloat = isAccent ? 2.1 : 1.7
        let img = KubaiIcon.image(iconName, size: iconSize, strokeWidth: stroke, tint: iconColor)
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
    var onOCR: (() -> Void)?
    var onScrollCapture: (() -> Void)?
    var onPin: (() -> Void)?
    var onSave: (() -> Void)?
    var onCopy: (() -> Void)?
    var onCancel: (() -> Void)?

    private var toolButtons: [AnnotationTool: KubaiToolbarButton] = [:]
    private var undoButton: KubaiToolbarButton!
    private var redoButton: KubaiToolbarButton!
    private let tintOverlay = NSView()

    static let barHeight: CGFloat = 42

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 520, height: Self.barHeight))
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        layer?.borderColor = GazeTheme.borderStrongNS.cgColor

        tintOverlay.wantsLayer = true
        tintOverlay.autoresizingMask = [.width, .height]
        addSubview(tintOverlay)

        buildContents()
        updateChromeAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateChromeAppearance()
    }

    private func updateChromeAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = GazeTheme.borderStrongNS.cgColor
            tintOverlay.layer?.backgroundColor = GazeTheme.toolbarTintNS.cgColor
        }
    }

    private func buildContents() {
        let paddingX: CGFloat = 7
        let btnSize: CGFloat = 30
        let gap: CGFloat = 2
        let dividerWidth: CGFloat = 13

        var x = paddingX
        let y = round((Self.barHeight - btnSize) * 0.5)

        func addButton(_ button: KubaiToolbarButton) {
            button.frame = NSRect(x: x, y: y, width: btnSize, height: btnSize)
            addSubview(button)
            x += btnSize + gap
        }

        func addDivider() {
            x += 4
            let div = NSView(frame: NSRect(x: x, y: 12, width: 1, height: Self.barHeight - 24))
            div.wantsLayer = true
            div.layer?.backgroundColor = GazeTheme.borderSubtleNS.cgColor
            addSubview(div)
            x += dividerWidth - 4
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

        // Actions: OCR, Scrolling Capture, Pin, Save, Cancel, Copy (clean accent checkmark without solid fill)
        let ocrBtn = KubaiToolbarButton(icon: .scan, tooltip: "Recognize Text / OCR (⌘O)") { [weak self] in
            self?.onOCR?()
        }
        let scrollBtn = KubaiToolbarButton(icon: .scroll, tooltip: "Scrolling Capture") { [weak self] in
            self?.onScrollCapture?()
        }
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

        addButton(ocrBtn)
        addButton(scrollBtn)
        addButton(pinBtn)
        addButton(saveBtn)
        addButton(cancelBtn)
        addButton(copyBtn)

        let totalWidth = x - gap + paddingX
        frame = NSRect(x: 0, y: 0, width: totalWidth, height: Self.barHeight)
        tintOverlay.frame = bounds
    }

    func sync(activeTool: AnnotationTool, canUndo: Bool, canRedo: Bool) {
        for (tool, btn) in toolButtons {
            btn.isActive = (tool == activeTool)
        }
        undoButton.isEnabled = canUndo
        redoButton.isEnabled = canRedo
    }
}

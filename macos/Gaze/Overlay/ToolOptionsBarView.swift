import AppKit

/// Floating frosted-glass tool options pill (color swatches, stroke widths, tool-specific toggles).
@MainActor
final class ToolOptionsBarView: NSVisualEffectView {
    var onColorChange: ((String) -> Void)?
    var onStrokeWidthChange: ((CGFloat) -> Void)?
    var onFilledChange: ((Bool) -> Void)?
    var onPenStyleChange: ((PenStyle) -> Void)?
    var onBlurStyleChange: ((BlurStyle) -> Void)?
    var onBlurStrengthChange: ((CGFloat) -> Void)?
    var onFontSizeChange: ((CGFloat) -> Void)?

    static let barHeight: CGFloat = 36

    private let tintOverlay = NSView()
    private var currentTool: AnnotationTool = .select
    private var currentColorHex: String = "#EF4444"
    private var currentStrokeWidth: CGFloat = 3
    private var currentFilled: Bool = false
    private var currentPenStyle: PenStyle = .pen
    private var currentBlurStyle: BlurStyle = .mosaic
    private var currentBlurStrength: CGFloat = 12
    private var currentFontSize: CGFloat = 16

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 320, height: Self.barHeight))
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = Self.barHeight * 0.5
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        layer?.borderColor = GazeTheme.borderStrongNS.cgColor

        tintOverlay.wantsLayer = true
        tintOverlay.autoresizingMask = [.width, .height]
        addSubview(tintOverlay)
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

    func configure(
        tool: AnnotationTool,
        colorHex: String,
        strokeWidth: CGFloat,
        filled: Bool,
        penStyle: PenStyle,
        blurStyle: BlurStyle,
        blurStrength: CGFloat,
        fontSize: CGFloat
    ) {
        currentTool = tool
        currentColorHex = colorHex
        currentStrokeWidth = strokeWidth
        currentFilled = filled
        currentPenStyle = penStyle
        currentBlurStyle = blurStyle
        currentBlurStrength = blurStrength
        currentFontSize = fontSize
        rebuild()
    }

    private func rebuild() {
        subviews.filter { $0 !== tintOverlay }.forEach { $0.removeFromSuperview() }

        var x: CGFloat = 10
        let h = Self.barHeight

        func addDivider() {
            x += 4
            let div = NSView(frame: NSRect(x: x, y: 10, width: 1, height: h - 20))
            div.wantsLayer = true
            div.layer?.backgroundColor = GazeTheme.borderSubtleNS.cgColor
            addSubview(div)
            x += 9
        }

        if currentTool == .blur {
            for style in BlurStyle.allCases {
                let pill = OptionPillButton(
                    title: style.label,
                    active: currentBlurStyle == style
                ) { [weak self] in
                    self?.currentBlurStyle = style
                    self?.onBlurStyleChange?(style)
                    self?.rebuild()
                }
                pill.frame = NSRect(x: x, y: round((h - 24) * 0.5), width: pill.intrinsicContentSize.width, height: 24)
                addSubview(pill)
                x += pill.frame.width + 4
            }

            if currentBlurStyle != .blackout {
                addDivider()
                let slider = FirstMouseSlider(value: Double(currentBlurStrength), minValue: 4, maxValue: 28, target: self, action: #selector(blurSliderChanged(_:)))
                slider.frame = NSRect(x: x, y: round((h - 20) * 0.5), width: 92, height: 20)
                slider.controlSize = .small
                addSubview(slider)
                x += 96
            }
        } else {
            // Stroke width dots (for shapes / arrows / lines / pen)
            if [.rect, .ellipse, .arrow, .line, .pen].contains(currentTool) {
                let widths: [CGFloat] = [2, 3, 5, 8]
                for w in widths {
                    let dotBtn = StrokeDotButton(
                        dotDiameter: min(12, max(4.5, w + 2.5)),
                        active: abs(currentStrokeWidth - w) < 0.5
                    ) { [weak self] in
                        self?.currentStrokeWidth = w
                        self?.onStrokeWidthChange?(w)
                        self?.rebuild()
                    }
                    dotBtn.frame = NSRect(x: x, y: round((h - 24) * 0.5), width: 24, height: 24)
                    addSubview(dotBtn)
                    x += 25
                }
                addDivider()
            }

            // Fill toggle for rect/ellipse
            if currentTool == .rect || currentTool == .ellipse {
                let fillBtn = OptionPillButton(
                    title: currentFilled ? "Filled" : "Outline",
                    active: currentFilled
                ) { [weak self] in
                    guard let self else { return }
                    self.currentFilled.toggle()
                    self.onFilledChange?(self.currentFilled)
                    self.rebuild()
                }
                fillBtn.frame = NSRect(x: x, y: round((h - 24) * 0.5), width: fillBtn.intrinsicContentSize.width, height: 24)
                addSubview(fillBtn)
                x += fillBtn.frame.width + 4
                addDivider()
            }

            // Pen / Highlighter toggle
            if currentTool == .pen {
                for style in PenStyle.allCases {
                    let pill = OptionPillButton(
                        title: style.label,
                        active: currentPenStyle == style
                    ) { [weak self] in
                        self?.currentPenStyle = style
                        self?.onPenStyleChange?(style)
                        self?.rebuild()
                    }
                    pill.frame = NSRect(x: x, y: round((h - 24) * 0.5), width: pill.intrinsicContentSize.width, height: 24)
                    addSubview(pill)
                    x += pill.frame.width + 4
                }
                addDivider()
            }

            // Font size pills for text
            if currentTool == .text {
                let sizes: [(String, CGFloat)] = [("S", 13), ("M", 16), ("L", 22), ("XL", 30)]
                for (label, sz) in sizes {
                    let pill = OptionPillButton(
                        title: label,
                        active: abs(currentFontSize - sz) < 1
                    ) { [weak self] in
                        self?.currentFontSize = sz
                        self?.onFontSizeChange?(sz)
                        self?.rebuild()
                    }
                    pill.frame = NSRect(x: x, y: round((h - 24) * 0.5), width: max(26, pill.intrinsicContentSize.width), height: 24)
                    addSubview(pill)
                    x += pill.frame.width + 3
                }
                addDivider()
            }

            // Color swatches
            for swatch in AnnotationColor.palette {
                let btn = ColorSwatchButton(
                    color: swatch.nsColor,
                    tooltip: swatch.name,
                    active: currentColorHex.caseInsensitiveCompare(swatch.hex) == .orderedSame
                ) { [weak self] in
                    self?.currentColorHex = swatch.hex
                    self?.onColorChange?(swatch.hex)
                    self?.rebuild()
                }
                btn.frame = NSRect(x: x, y: round((h - 22) * 0.5), width: 22, height: 22)
                addSubview(btn)
                x += 24
            }
        }

        frame = NSRect(x: frame.minX, y: frame.minY, width: x + 8, height: h)
        tintOverlay.frame = bounds
    }

    @objc private func blurSliderChanged(_ sender: NSSlider) {
        currentBlurStrength = CGFloat(sender.doubleValue)
        onBlurStrengthChange?(currentBlurStrength)
    }
}

private final class ColorSwatchButton: NSView {
    let color: NSColor
    let active: Bool
    let onClick: () -> Void
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    init(color: NSColor, tooltip: String, active: Bool, onClick: @escaping () -> Void) {
        self.color = color
        self.active = active
        self.onClick = onClick
        super.init(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        self.toolTip = tooltip
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        if active {
            ctx.setStrokeColor(GazeTheme.inkPrimaryNS.withAlphaComponent(0.75).cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: bounds.insetBy(dx: 1.25, dy: 1.25))
        } else if isHovered {
            ctx.setStrokeColor(GazeTheme.inkPrimaryNS.withAlphaComponent(0.28).cgColor)
            ctx.setLineWidth(1.2)
            ctx.strokeEllipse(in: bounds.insetBy(dx: 1.5, dy: 1.5))
        }

        let inset: CGFloat = active ? 3.8 : (isHovered ? 3.2 : 3.6)
        let circleRect = bounds.insetBy(dx: inset, dy: inset)
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: circleRect)
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.16).cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokeEllipse(in: circleRect)
    }
}

private final class StrokeDotButton: NSView {
    let dotDiameter: CGFloat
    let active: Bool
    let onClick: () -> Void
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    init(dotDiameter: CGFloat, active: Bool, onClick: @escaping () -> Void) {
        self.dotDiameter = dotDiameter
        self.active = active
        self.onClick = onClick
        super.init(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        if active {
            ctx.setFillColor(GazeTheme.accentNS.withAlphaComponent(0.12).cgColor)
            ctx.fillEllipse(in: bounds.insetBy(dx: 1.5, dy: 1.5))
            ctx.setStrokeColor(GazeTheme.accentNS.withAlphaComponent(0.28).cgColor)
            ctx.setLineWidth(1)
            ctx.strokeEllipse(in: bounds.insetBy(dx: 1.5, dy: 1.5))
        } else if isHovered {
            ctx.setFillColor(GazeTheme.hoverFillNS.cgColor)
            ctx.fillEllipse(in: bounds.insetBy(dx: 1.5, dy: 1.5))
        }

        let r = dotDiameter * 0.5
        let dotRect = CGRect(x: bounds.midX - r, y: bounds.midY - r, width: dotDiameter, height: dotDiameter)
        let dotColor = active
            ? GazeTheme.accentStrongNS
            : (isHovered ? GazeTheme.inkPrimaryNS : GazeTheme.inkPrimaryNS.withAlphaComponent(0.72))
        ctx.setFillColor(dotColor.cgColor)
        ctx.fillEllipse(in: dotRect)
    }
}

private final class OptionPillButton: NSView {
    let title: String
    let active: Bool
    let onClick: () -> Void
    private let font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    init(title: String, active: Bool, onClick: @escaping () -> Void) {
        self.title = title
        self.active = active
        self.onClick = onClick
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let size = (title as NSString).size(withAttributes: [.font: font])
        return NSSize(width: ceil(size.width) + 18, height: 24)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let radius = bounds.height * 0.5
        let pill = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let bg: NSColor
        if active {
            bg = GazeTheme.accentNS.withAlphaComponent(0.12)
        } else if isHovered {
            bg = GazeTheme.hoverFillNS
        } else {
            bg = GazeTheme.inkPrimaryNS.withAlphaComponent(0.045)
        }
        ctx.addPath(pill)
        ctx.setFillColor(bg.cgColor)
        ctx.fillPath()

        if active {
            let ring = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: radius - 0.5, cornerHeight: radius - 0.5, transform: nil)
            ctx.addPath(ring)
            ctx.setStrokeColor(GazeTheme.accentNS.withAlphaComponent(0.28).cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()
        }

        let fg = active
            ? GazeTheme.accentStrongNS
            : (isHovered ? GazeTheme.inkPrimaryNS : GazeTheme.inkPrimaryNS.withAlphaComponent(0.78))
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg]
        let textSize = (title as NSString).size(withAttributes: attrs)
        let origin = CGPoint(
            x: round((bounds.width - textSize.width) * 0.5),
            y: round((bounds.height - textSize.height) * 0.5)
        )
        (title as NSString).draw(at: origin, withAttributes: attrs)
    }
}

private final class FirstMouseSlider: NSSlider {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

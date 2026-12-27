import AppKit
import CoreGraphics

/// Single-surface native overlay view: handles window-snap selection, resize, and zero-handoff in-place annotation.
@MainActor
final class OverlayCanvasView: NSView, NSTextFieldDelegate {
    private let snapshot: DisplaySnapshot
    private let settings: AppSettings
    private let mode: OverlayMode
    private let overrideSourceImage: CGImage?
    private let document: AnnotationDocument
    private let onComplete: (OverlayAction) -> Void

    private let toolbarView = InplaceToolbarView()
    private let optionsBarView = ToolOptionsBarView()

    // Selection state (display-local Y-down point coordinates)
    private var selectionRect: CGRect?
    private var hoveredWindow: DetectedWindow?
    private var windowSnapEnabled = true
    private var lastMousePoint: CGPoint?
    private var cachedCroppedBase: CGImage?
    private var cachedCropRect: CGRect = .zero

    // Interaction state
    private enum DragMode {
        case none
        case creatingSelection(anchor: CGPoint)
        case movingSelection(startMouse: CGPoint, startRect: CGRect)
        case resizingSelection(handle: ResizeHandle, startMouse: CGPoint, startRect: CGRect)
        case drawingAnnotation(Annotation)
        case movingAnnotation(lastPoint: CGPoint, pushedUndo: Bool)
    }

    enum ResizeHandle: CaseIterable, Equatable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    private var dragMode: DragMode = .none
    private var activeTextField: NSTextField?
    private var activeTextPoint: CGPoint?
    private var trackingArea: NSTrackingArea?

    var onInlineTextEditingChanged: ((Bool) -> Void)?
    var onEditorDefaultsChanged: ((EditorDefaults) -> Void)?
    var isEditingInlineText: Bool { activeTextField != nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(
        snapshot: DisplaySnapshot,
        settings: AppSettings,
        mode: OverlayMode = .annotate,
        initialSelection: CGRect? = nil,
        overrideSourceImage: CGImage? = nil,
        onComplete: @escaping (OverlayAction) -> Void
    ) {
        self.snapshot = snapshot
        self.settings = settings
        self.mode = mode
        self.overrideSourceImage = overrideSourceImage
        self.document = AnnotationDocument(defaults: settings.editor)
        self.onComplete = onComplete
        self.selectionRect = initialSelection
        super.init(frame: NSRect(origin: .zero, size: snapshot.screenFrame.size))

        wantsLayer = true
        setupFloatingBars()

        if selectionRect != nil {
            updateFloatingBars()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func setupFloatingBars() {
        toolbarView.isHidden = true
        optionsBarView.isHidden = true
        addSubview(toolbarView)
        addSubview(optionsBarView)

        toolbarView.onSelectTool = { [weak self] tool in
            guard let self else { return }
            self.commitInlineTextIfNeeded()
            if self.document.activeTool == tool {
                self.document.activeTool = .select
            } else {
                self.document.activeTool = tool
                self.document.selectedAnnotationID = nil
            }
            self.updateFloatingBars()
            self.updateCursor(for: self.currentMousePoint())
            self.needsDisplay = true
        }

        toolbarView.onUndo = { [weak self] in
            guard let self else { return }
            self.commitInlineTextIfNeeded()
            if self.document.undo() {
                self.updateFloatingBars()
                self.needsDisplay = true
            }
        }

        toolbarView.onRedo = { [weak self] in
            guard let self else { return }
            self.commitInlineTextIfNeeded()
            if self.document.redo() {
                self.updateFloatingBars()
                self.needsDisplay = true
            }
        }

        toolbarView.onOCR = { [weak self] in self?.performOCR() }
        toolbarView.onScrollCapture = { [weak self] in self?.performScrollCapture() }
        toolbarView.onPin = { [weak self] in self?.performPin() }
        toolbarView.onSave = { [weak self] in self?.performSave() }
        toolbarView.onCopy = { [weak self] in self?.performCopy() }
        toolbarView.onCancel = { [weak self] in self?.onComplete(.cancel) }

        optionsBarView.onColorChange = { [weak self] hex in
            guard let self else { return }
            self.document.colorHex = hex
            self.document.applyCurrentStyleToSelection()
            self.persistEditorDefaults()
            self.needsDisplay = true
        }
        optionsBarView.onStrokeWidthChange = { [weak self] width in
            guard let self else { return }
            self.document.strokeWidth = width
            self.document.applyCurrentStyleToSelection()
            self.persistEditorDefaults()
            self.needsDisplay = true
        }
        optionsBarView.onFilledChange = { [weak self] filled in
            guard let self else { return }
            self.document.filled = filled
            self.document.applyCurrentStyleToSelection()
            self.persistEditorDefaults()
            self.needsDisplay = true
        }
        optionsBarView.onPenStyleChange = { [weak self] style in
            guard let self else { return }
            self.document.penStyle = style
            self.document.applyCurrentStyleToSelection()
            self.persistEditorDefaults()
            self.needsDisplay = true
        }
        optionsBarView.onBlurStyleChange = { [weak self] style in
            guard let self else { return }
            self.document.blurStyle = style
            self.document.applyCurrentStyleToSelection()
            self.persistEditorDefaults()
            self.needsDisplay = true
        }
        optionsBarView.onBlurStrengthChange = { [weak self] strength in
            guard let self else { return }
            self.document.blurStrength = strength
            self.document.applyCurrentStyleToSelection()
            self.persistEditorDefaults()
            self.needsDisplay = true
        }
        optionsBarView.onFontSizeChange = { [weak self] fontSize in
            guard let self else { return }
            self.document.fontSize = fontSize
            self.document.applyCurrentStyleToSelection()
            self.persistEditorDefaults()
            self.needsDisplay = true
        }
    }

    private func persistEditorDefaults() {
        let updated = document.persistedEditorDefaults(merging: settings.editor)
        onEditorDefaultsChanged?(updated)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(false)
        let pt = convert(event.locationInWindow, from: nil)
        updateCursor(for: pt)
    }

    override func mouseEntered(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(false)
        let pt = convert(event.locationInWindow, from: nil)
        lastMousePoint = pt
        updateCursor(for: pt)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        let pt = currentMousePoint()
        lastMousePoint = pt
        if selectionRect == nil && windowSnapEnabled {
            hoveredWindow = snapshot.windows.first(where: { $0.localRect.contains(pt) })
        }
        NSCursor.setHiddenUntilMouseMoves(false)
        updateCursor(for: pt)
        needsDisplay = true
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // 1. Draw frozen desktop capture right-side-up inside flipped NSView
        ctx.saveGState()
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(snapshot.image, in: bounds)
        ctx.restoreGState()

        // 2. Dim scrim outside selection (or outside hovered window)
        let activeRect = selectionRect ?? hoveredWindow?.localRect
        ctx.saveGState()
        let scrimColor = NSColor.black.withAlphaComponent(selectionRect != nil ? 0.44 : 0.30).cgColor
        if let activeRect, activeRect.width > 1, activeRect.height > 1 {
            ctx.beginPath()
            ctx.addRect(bounds)
            ctx.addRect(activeRect)
            ctx.setFillColor(scrimColor)
            ctx.fillPath(using: .evenOdd)
        } else {
            ctx.setFillColor(scrimColor)
            ctx.fill(bounds)
        }
        ctx.restoreGState()

        // 3. Draw override source image (e.g. stitched scrolling capture) & in-place annotations clipped to selectionRect
        if let sel = selectionRect, sel.width > 1, sel.height > 1 {
            if let overrideSourceImage {
                ctx.saveGState()
                ctx.setShadow(
                    offset: CGSize(width: 0, height: 10),
                    blur: 28,
                    color: NSColor.black.withAlphaComponent(0.45).cgColor
                )
                ctx.setFillColor(NSColor.black.withAlphaComponent(0.25).cgColor)
                ctx.fill(sel)
                ctx.restoreGState()

                ctx.saveGState()
                ctx.clip(to: sel)
                ctx.translateBy(x: sel.minX, y: sel.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.interpolationQuality = .high
                ctx.draw(overrideSourceImage, in: CGRect(origin: .zero, size: sel.size))
                ctx.restoreGState()
            }

            let croppedBase = overrideSourceImage ?? croppedBaseImage(for: sel)

            ctx.saveGState()
            ctx.clip(to: sel)
            ctx.translateBy(x: sel.minX, y: sel.minY)

            var toDraw = document.annotations
            if case .drawingAnnotation(let live) = dragMode {
                toDraw.append(live)
            }

            AnnotationRenderer.drawAnnotations(
                toDraw,
                in: ctx,
                sourceImage: croppedBase,
                cropSizePoints: sel.size,
                backingScale: snapshot.backingScale,
                selectedID: document.selectedAnnotationID
            )
            ctx.restoreGState()

            // 4. Selection border + handles + dimension badge
            drawSelectionChrome(sel, in: ctx)
        } else if let hovered = hoveredWindow {
            drawHoveredWindowHighlight(hovered, in: ctx)
        }

        // 5. Mode hint banner for OCR / Scrolling selection
        if mode != .annotate && selectionRect == nil {
            drawModeBanner(in: ctx)
        }

        // 6. Floating pixel magnifier & color picker loupe during selection
        if settings.showMagnifier, let mousePt = lastMousePoint {
            let showLoupe: Bool
            if selectionRect == nil {
                showLoupe = true
            } else if case .creatingSelection = dragMode {
                showLoupe = true
            } else if case .resizingSelection = dragMode {
                showLoupe = true
            } else {
                showLoupe = false
            }
            if showLoupe {
                drawMagnifierLoupe(at: mousePt, in: ctx)
            }
        }
    }

    private func drawSelectionChrome(_ rect: CGRect, in ctx: CGContext) {
        ctx.saveGState()

        // Outer soft dark hairline so selection reads crisply over both light and dark wallpapers
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.32).cgColor)
        ctx.setLineWidth(2.5)
        ctx.stroke(rect)

        // Crisp luminous white inner border
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.96).cgColor)
        ctx.setLineWidth(1.25)
        ctx.stroke(rect)

        // Subtle optical viewfinder corner L-brackets
        let arm: CGFloat = min(11, min(rect.width, rect.height) * 0.22)
        if arm >= 5 {
            let bracketPath = CGMutablePath()
            let r = rect.insetBy(dx: -1.5, dy: -1.5)
            // Top-left
            bracketPath.move(to: CGPoint(x: r.minX, y: r.minY + arm))
            bracketPath.addLine(to: CGPoint(x: r.minX, y: r.minY))
            bracketPath.addLine(to: CGPoint(x: r.minX + arm, y: r.minY))
            // Top-right
            bracketPath.move(to: CGPoint(x: r.maxX - arm, y: r.minY))
            bracketPath.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            bracketPath.addLine(to: CGPoint(x: r.maxX, y: r.minY + arm))
            // Bottom-right
            bracketPath.move(to: CGPoint(x: r.maxX, y: r.maxY - arm))
            bracketPath.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            bracketPath.addLine(to: CGPoint(x: r.maxX - arm, y: r.maxY))
            // Bottom-left
            bracketPath.move(to: CGPoint(x: r.minX + arm, y: r.maxY))
            bracketPath.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            bracketPath.addLine(to: CGPoint(x: r.minX, y: r.maxY - arm))

            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(bracketPath)
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.35).cgColor)
            ctx.setLineWidth(3.5)
            ctx.strokePath()

            ctx.addPath(bracketPath)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.98).cgColor)
            ctx.setLineWidth(2.0)
            ctx.strokePath()
        }

        // Resize handles when in select mode (no active drawing tool, and not editing a standalone stitched image)
        if document.activeTool == .select && overrideSourceImage == nil {
            for handle in ResizeHandle.allCases {
                let pt = handlePoint(handle, for: rect)
                let handleRect = CGRect(x: pt.x - 4.25, y: pt.y - 4.25, width: 8.5, height: 8.5)
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: NSColor.black.withAlphaComponent(0.32).cgColor)
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fillEllipse(in: handleRect)
                ctx.restoreGState()

                ctx.setStrokeColor(NSColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 0.68).cgColor)
                ctx.setLineWidth(1.2)
                ctx.strokeEllipse(in: handleRect)
            }
        }

        // Refined frosted obsidian dimension pill (e.g. "1280 × 720")
        let pxW = overrideSourceImage?.width ?? Int(round(rect.width * snapshot.backingScale))
        let pxH = overrideSourceImage?.height ?? Int(round(rect.height * snapshot.backingScale))
        let badgeText = "\(pxW) × \(pxH)"
        let font = GazeTheme.nsFont(size: 11, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: GazeTheme.hudPillTextNS,
        ]
        let textSize = (badgeText as NSString).size(withAttributes: attrs)
        let pillSize = CGSize(width: textSize.width + 16, height: 22)
        let badgeY = rect.minY >= pillSize.height + 10 ? rect.minY - pillSize.height - 8 : rect.minY + 8
        let badgeX = max(8, min(bounds.width - pillSize.width - 8, rect.minX))
        let pillRect = CGRect(x: badgeX, y: badgeY, width: pillSize.width, height: pillSize.height)

        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 6.5, cornerHeight: 6.5, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 8, color: NSColor.black.withAlphaComponent(0.26).cgColor)
        ctx.addPath(pillPath)
        ctx.setFillColor(GazeTheme.hudPillBgNS.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.addPath(CGPath(roundedRect: pillRect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.setStrokeColor(GazeTheme.hudPillBorderNS.cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()

        (badgeText as NSString).draw(
            at: CGPoint(x: pillRect.minX + 8, y: pillRect.minY + (pillSize.height - textSize.height) * 0.5),
            withAttributes: attrs
        )

        ctx.restoreGState()
    }

    private func drawHoveredWindowHighlight(_ win: DetectedWindow, in ctx: CGContext) {
        ctx.saveGState()
        let rect = win.localRect

        // Subtle interior lift + crisp double-stroke border
        ctx.setFillColor(GazeTheme.accentNS.withAlphaComponent(0.045).cgColor)
        ctx.fill(rect)

        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.28).cgColor)
        ctx.setLineWidth(3.0)
        ctx.stroke(rect)

        ctx.setStrokeColor(GazeTheme.accentNS.withAlphaComponent(0.92).cgColor)
        ctx.setLineWidth(1.75)
        ctx.stroke(rect)

        let label = win.ownerName.isEmpty ? "Window" : win.ownerName
        let pxW = Int(round(rect.width * snapshot.backingScale))
        let pxH = Int(round(rect.height * snapshot.backingScale))
        let titleAttr = NSMutableAttributedString(
            string: label,
            attributes: [
                .font: GazeTheme.nsFont(size: 11.5, weight: .semibold),
                .foregroundColor: GazeTheme.hudPillTextNS,
            ]
        )
        titleAttr.append(NSAttributedString(
            string: "  \(pxW) × \(pxH)",
            attributes: [
                .font: GazeTheme.nsFont(size: 11, weight: .regular),
                .foregroundColor: GazeTheme.hudPillSubtextNS,
            ]
        ))
        let sz = titleAttr.size()
        let pill = CGRect(
            x: max(12, min(bounds.width - sz.width - 28, rect.minX + 10)),
            y: max(12, rect.minY + 10),
            width: ceil(sz.width) + 18,
            height: 24
        )
        let pillPath = CGPath(roundedRect: pill, cornerWidth: 7, cornerHeight: 7, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 8, color: NSColor.black.withAlphaComponent(0.28).cgColor)
        ctx.addPath(pillPath)
        ctx.setFillColor(GazeTheme.hudPillBgNS.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.addPath(CGPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 6.5, cornerHeight: 6.5, transform: nil))
        ctx.setStrokeColor(GazeTheme.hudPillBorderNS.cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()

        titleAttr.draw(at: CGPoint(x: pill.minX + 9, y: pill.minY + (pill.height - sz.height) * 0.5))
        ctx.restoreGState()
    }

    // MARK: - Mouse Handling

    override func mouseMoved(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(false)
        let pt = convert(event.locationInWindow, from: nil)
        lastMousePoint = pt
        if selectionRect == nil && windowSnapEnabled {
            hoveredWindow = snapshot.windows.first(where: { $0.localRect.contains(pt) })
            needsDisplay = true
        } else if settings.showMagnifier && selectionRect == nil {
            needsDisplay = true
        }
        updateCursor(for: pt)
    }

    override func mouseDown(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(false)
        let pt = convert(event.locationInWindow, from: nil)
        lastMousePoint = pt
        if window?.isKeyWindow == false {
            window?.makeKey()
        }

        // Ignore clicks on floating bars (handled by subviews)
        if !toolbarView.isHidden && toolbarView.frame.contains(pt) { return }
        if !optionsBarView.isHidden && optionsBarView.frame.contains(pt) { return }

        commitInlineTextIfNeeded()
        if window?.firstResponder !== self {
            window?.makeFirstResponder(self)
        }

        guard let sel = selectionRect else {
            dragMode = .creatingSelection(anchor: pt)
            return
        }

        // If a drawing tool is active and click is inside (or on the border of) selection, start drawing!
        if document.activeTool != .select && sel.insetBy(dx: -2, dy: -2).contains(pt) {
            let local = CGPoint(
                x: max(0, min(sel.width, pt.x - sel.minX)),
                y: max(0, min(sel.height, pt.y - sel.minY))
            )
            switch document.activeTool {
            case .text:
                beginInlineText(at: local, selectionOrigin: sel.origin)
                return
            case .counter:
                let counter = Annotation(
                    kind: .counter,
                    start: local,
                    colorHex: document.colorHex,
                    stepNumber: document.nextStepNumber
                )
                document.add(counter)
                updateFloatingBars()
                needsDisplay = true
                return
            case .pen:
                let pen = Annotation(
                    kind: .pen,
                    start: local,
                    points: [local],
                    colorHex: document.colorHex,
                    strokeWidth: document.strokeWidth,
                    penStyle: document.penStyle
                )
                dragMode = .drawingAnnotation(pen)
                needsDisplay = true
                return
            default:
                let shape = Annotation(
                    kind: document.activeTool,
                    start: local,
                    end: local,
                    colorHex: document.colorHex,
                    strokeWidth: document.strokeWidth,
                    filled: document.filled,
                    blurStyle: document.blurStyle,
                    blurStrength: document.blurStrength
                )
                dragMode = .drawingAnnotation(shape)
                needsDisplay = true
                return
            }
        }

        // Select mode: check resize handles -> existing annotation -> move selection
        if document.activeTool == .select {
            if let handle = Self.hitTestResizeHandle(at: pt, in: sel) {
                dragMode = .resizingSelection(handle: handle, startMouse: pt, startRect: sel)
                updateCursor(for: pt)
                return
            }

            if sel.contains(pt) {
                let local = CGPoint(x: pt.x - sel.minX, y: pt.y - sel.minY)
                if let hit = document.hitTest(at: local) {
                    document.selectedAnnotationID = hit.id
                    dragMode = .movingAnnotation(lastPoint: local, pushedUndo: false)
                    updateCursor(for: pt)
                    needsDisplay = true
                    return
                } else {
                    document.selectedAnnotationID = nil
                    dragMode = .movingSelection(startMouse: pt, startRect: sel)
                    updateCursor(for: pt)
                    needsDisplay = true
                    return
                }
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = clampedToBounds(convert(event.locationInWindow, from: nil))
        lastMousePoint = pt

        switch dragMode {
        case .none:
            break

        case .creatingSelection(let anchor):
            let rect = CGRect(
                x: min(anchor.x, pt.x),
                y: min(anchor.y, pt.y),
                width: abs(pt.x - anchor.x),
                height: abs(pt.y - anchor.y)
            )
            if rect.width >= 4 || rect.height >= 4 {
                selectionRect = rect
                hoveredWindow = nil
                toolbarView.isHidden = true
                optionsBarView.isHidden = true
                needsDisplay = true
            }

        case .movingSelection(let startMouse, let startRect):
            let dx = pt.x - startMouse.x
            let dy = pt.y - startMouse.y
            var moved = startRect.offsetBy(dx: dx, dy: dy)
            moved.origin.x = max(0, min(bounds.width - moved.width, moved.origin.x))
            moved.origin.y = max(0, min(bounds.height - moved.height, moved.origin.y))
            selectionRect = moved
            updateFloatingBars()
            needsDisplay = true

        case .resizingSelection(let handle, let startMouse, let startRect):
            let dx = pt.x - startMouse.x
            let dy = pt.y - startMouse.y
            selectionRect = resizedRect(startRect, handle: handle, dx: dx, dy: dy)
            updateFloatingBars()
            needsDisplay = true

        case .drawingAnnotation(var ann):
            guard let sel = selectionRect else { return }
            let local = CGPoint(
                x: max(0, min(sel.width, pt.x - sel.minX)),
                y: max(0, min(sel.height, pt.y - sel.minY))
            )
            if ann.kind == .pen {
                ann.points.append(local)
            } else {
                ann.end = local
            }
            dragMode = .drawingAnnotation(ann)
            needsDisplay = true

        case .movingAnnotation(let lastPoint, var pushedUndo):
            guard let sel = selectionRect else { return }
            let local = CGPoint(x: pt.x - sel.minX, y: pt.y - sel.minY)
            if !pushedUndo {
                document.pushUndoCheckpoint()
                pushedUndo = true
            }
            document.translateSelected(dx: local.x - lastPoint.x, dy: local.y - lastPoint.y)
            dragMode = .movingAnnotation(lastPoint: local, pushedUndo: pushedUndo)
            updateFloatingBars()
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(false)
        let pt = clampedToBounds(convert(event.locationInWindow, from: nil))
        lastMousePoint = pt

        switch dragMode {
        case .creatingSelection(let anchor):
            let dragDist = hypot(pt.x - anchor.x, pt.y - anchor.y)
            if dragDist < 5 {
                if windowSnapEnabled,
                   let snapped = snapshot.windows.first(where: { $0.localRect.contains(pt) }) ?? hoveredWindow {
                    selectionRect = snapped.localRect
                    hoveredWindow = nil
                }
            } else {
                selectionRect = CGRect(
                    x: min(anchor.x, pt.x),
                    y: min(anchor.y, pt.y),
                    width: abs(pt.x - anchor.x),
                    height: abs(pt.y - anchor.y)
                )
                hoveredWindow = nil
            }
            if let sel = selectionRect, sel.width < 8 || sel.height < 8 {
                selectionRect = nil
            }
            dragMode = .none

            // Immediate completion modes (OCR / Scrolling Capture)
            if let sel = selectionRect {
                if mode == .ocr {
                    performOCR()
                    return
                } else if mode == .scrolling {
                    onComplete(.scrollingRegion(sel))
                    return
                }
            }

            updateFloatingBars()
            updateCursor(for: pt)
            needsDisplay = true

        case .drawingAnnotation(var ann):
            if let sel = selectionRect {
                let local = CGPoint(
                    x: max(0, min(sel.width, pt.x - sel.minX)),
                    y: max(0, min(sel.height, pt.y - sel.minY))
                )
                if ann.kind == .pen {
                    if ann.points.last != local {
                        ann.points.append(local)
                    }
                } else {
                    ann.end = local
                }
            }
            let valid: Bool
            switch ann.kind {
            case .pen:
                valid = ann.points.count >= 2
            case .arrow, .line:
                valid = hypot(ann.end.x - ann.start.x, ann.end.y - ann.start.y) >= 4
            default:
                valid = ann.boundingBox.width >= 4 && ann.boundingBox.height >= 4
            }
            if valid {
                document.add(ann)
            }
            dragMode = .none
            updateFloatingBars()
            updateCursor(for: pt)
            needsDisplay = true

        case .movingSelection(let startMouse, let startRect):
            let dx = pt.x - startMouse.x
            let dy = pt.y - startMouse.y
            var moved = startRect.offsetBy(dx: dx, dy: dy)
            moved.origin.x = max(0, min(bounds.width - moved.width, moved.origin.x))
            moved.origin.y = max(0, min(bounds.height - moved.height, moved.origin.y))
            selectionRect = moved
            dragMode = .none
            updateFloatingBars()
            updateCursor(for: pt)
            needsDisplay = true

        case .resizingSelection(let handle, let startMouse, let startRect):
            let dx = pt.x - startMouse.x
            let dy = pt.y - startMouse.y
            selectionRect = resizedRect(startRect, handle: handle, dx: dx, dy: dy)
            dragMode = .none
            updateFloatingBars()
            updateCursor(for: pt)
            needsDisplay = true

        case .movingAnnotation(let lastPoint, var pushedUndo):
            if let sel = selectionRect {
                let local = CGPoint(x: pt.x - sel.minX, y: pt.y - sel.minY)
                if local != lastPoint {
                    if !pushedUndo {
                        document.pushUndoCheckpoint()
                        pushedUndo = true
                    }
                    document.translateSelected(dx: local.x - lastPoint.x, dy: local.y - lastPoint.y)
                }
            }
            dragMode = .none
            updateFloatingBars()
            updateCursor(for: pt)
            needsDisplay = true

        case .none:
            updateCursor(for: pt)
        }
    }

    // MARK: - Inline Text Editing

    private func beginInlineText(at localPoint: CGPoint, selectionOrigin: CGPoint) {
        commitInlineTextIfNeeded()

        let field = NSTextField(frame: NSRect(
            x: selectionOrigin.x + localPoint.x - 6,
            y: selectionOrigin.y + localPoint.y - 6,
            width: 248,
            height: max(30, document.fontSize + 14)
        ))
        field.font = NSFont.systemFont(ofSize: document.fontSize, weight: .semibold)
        field.textColor = NSColor(hex: document.colorHex) ?? .systemRed
        field.backgroundColor = GazeTheme.hudPillBgNS
        field.drawsBackground = true
        field.isBezeled = false
        field.isBordered = false
        field.focusRingType = .none
        field.wantsLayer = true
        field.layer?.cornerRadius = 7
        field.layer?.borderWidth = 1
        field.layer?.borderColor = GazeTheme.hudPillBorderNS.cgColor
        field.placeholderString = "Type text…"
        field.delegate = self

        addSubview(field)
        window?.makeFirstResponder(field)
        activeTextField = field
        activeTextPoint = localPoint
        onInlineTextEditingChanged?(true)
    }

    private func commitInlineTextIfNeeded() {
        guard let field = activeTextField, let pt = activeTextPoint else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()
        activeTextField = nil
        activeTextPoint = nil
        window?.makeFirstResponder(self)
        onInlineTextEditingChanged?(false)

        if !text.isEmpty {
            let ann = Annotation(
                kind: .text,
                start: pt,
                text: text,
                colorHex: document.colorHex,
                fontSize: document.fontSize
            )
            document.add(ann)
            updateFloatingBars()
            needsDisplay = true
        }
    }

    private func cancelInlineText() {
        guard activeTextField != nil else { return }
        activeTextField?.removeFromSuperview()
        activeTextField = nil
        activeTextPoint = nil
        window?.makeFirstResponder(self)
        onInlineTextEditingChanged?(false)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(insertNewline(_:)) {
            commitInlineTextIfNeeded()
            return true
        }
        if commandSelector == #selector(cancelOperation(_:)) {
            cancelInlineText()
            return true
        }
        return false
    }

    // MARK: - Keyboard Shortcuts

    override func cancelOperation(_ sender: Any?) {
        handleEscape()
    }

    func handleEscape() {
        if activeTextField != nil {
            cancelInlineText()
            return
        }
        if document.activeTool != .select {
            document.activeTool = .select
            updateFloatingBars()
            updateCursor(for: currentMousePoint())
            needsDisplay = true
            return
        }
        onComplete(.cancel)
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if event.keyCode == 53 { // Escape
            handleEscape()
            return
        }

        if event.keyCode == 36 || event.keyCode == 76 { // Enter / Return
            if selectionRect != nil {
                performCopy()
            }
            return
        }

        if event.keyCode == 51 || event.keyCode == 117 { // Backspace / Delete
            if document.deleteSelected() {
                updateFloatingBars()
                needsDisplay = true
            }
            return
        }

        if event.keyCode == 49 && selectionRect == nil { // Space toggles window snap
            windowSnapEnabled.toggle()
            if !windowSnapEnabled { hoveredWindow = nil }
            needsDisplay = true
            return
        }

        // Press C while selecting to copy hovered pixel HEX color
        if flags.isEmpty, selectionRect == nil, key == "c", let mousePt = lastMousePoint {
            if let hex = samplePixelHex(at: mousePt) {
                onComplete(.copiedColor(hex))
                return
            }
        }

        if flags.contains(.command) {
            switch key {
            case "z":
                if flags.contains(.shift) {
                    if document.redo() { updateFloatingBars(); needsDisplay = true }
                } else {
                    if document.undo() { updateFloatingBars(); needsDisplay = true }
                }
                return
            case "c":
                if selectionRect != nil { performCopy() }
                return
            case "s":
                if selectionRect != nil { performSave() }
                return
            case "p":
                if selectionRect != nil { performPin() }
                return
            case "o":
                if selectionRect != nil { performOCR() }
                return
            default:
                break
            }
        }

        // Single-key tool shortcuts once a selection exists
        if flags.isEmpty, selectionRect != nil {
            let toolByKey: [String: AnnotationTool] = [
                "v": .select, "s": .rect, "o": .ellipse, "a": .arrow,
                "l": .line, "p": .pen, "t": .text, "b": .blur, "n": .counter,
            ]
            if let tool = toolByKey[key] {
                document.activeTool = (document.activeTool == tool && tool != .select) ? .select : tool
                updateFloatingBars()
                updateCursor(for: currentMousePoint())
                needsDisplay = true
                return
            }
        }
    }

    // MARK: - Actions & Export

    private func renderExport() -> (CGImage, NSSize, CGRect)? {
        commitInlineTextIfNeeded()
        guard let sel = selectionRect, sel.width >= 2, sel.height >= 2 else { return nil }
        if let overrideSourceImage {
            guard let finalImage = AnnotationRenderer.renderFinalImage(
                sourceImage: overrideSourceImage,
                displayRectSizePoints: sel.size,
                annotations: document.annotations,
                backingScale: snapshot.backingScale,
                resizeTo1x: settings.resizeRetina1x
            ) else { return nil }
            let scale = max(1.0, snapshot.backingScale)
            let pointSize = NSSize(
                width: round(CGFloat(finalImage.width) / scale),
                height: round(CGFloat(finalImage.height) / scale)
            )
            return (finalImage, pointSize, sel)
        }
        guard let finalImage = AnnotationRenderer.renderFinalImage(
            fullImage: snapshot.image,
            displaySizePoints: bounds.size,
            selectionRectTopLeft: sel,
            annotations: document.annotations,
            backingScale: snapshot.backingScale,
            resizeTo1x: settings.resizeRetina1x
        ) else { return nil }
        return (finalImage, sel.size, sel)
    }

    private func performCopy() {
        guard let (image, size, _) = renderExport() else { return }
        onComplete(.copy(image, size))
    }

    private func performSave() {
        guard let (image, size, _) = renderExport() else { return }
        onComplete(.save(image, size))
    }

    private func performPin() {
        guard let (image, _, sel) = renderExport() else { return }
        // Convert display-local top-left selection rect to AppKit global bottom-left screen rect
        let screenRect = CGRect(
            x: snapshot.screenFrame.minX + sel.minX,
            y: snapshot.screenFrame.maxY - sel.maxY,
            width: sel.width,
            height: sel.height
        )
        onComplete(.pin(image, screenRect))
    }

    private func performOCR() {
        guard let (image, _, _) = renderExport() else { return }
        onComplete(.ocr(image))
    }

    private func performScrollCapture() {
        commitInlineTextIfNeeded()
        guard let sel = selectionRect else { return }
        onComplete(.scrollingRegion(sel))
    }

    // MARK: - Mode Banner & Floating Pixel Magnifier

    private func drawModeBanner(in ctx: CGContext) {
        let title = mode == .ocr
            ? "Drag or click a window to recognize text (OCR) · Esc to cancel"
            : "Drag or click a window to start scrolling capture · Esc to cancel"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: GazeTheme.nsFont(size: 12.5, weight: .medium),
            .foregroundColor: GazeTheme.hudPillTextNS,
        ]
        let sz = (title as NSString).size(withAttributes: attrs)
        let pill = CGRect(
            x: round((bounds.width - sz.width - 26) * 0.5),
            y: 36,
            width: round(sz.width + 26),
            height: 30
        )
        ctx.saveGState()
        let path = CGPath(roundedRect: pill, cornerWidth: 15, cornerHeight: 15, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(GazeTheme.hudPillBgNS.cgColor)
        ctx.fillPath()
        ctx.addPath(CGPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 14.5, cornerHeight: 14.5, transform: nil))
        ctx.setStrokeColor(GazeTheme.hudPillBorderNS.cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()
        (title as NSString).draw(at: CGPoint(x: pill.minX + 13, y: pill.minY + (pill.height - sz.height) * 0.5), withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawMagnifierLoupe(at pt: CGPoint, in ctx: CGContext) {
        let gridCount = 11 // 11×11 logical/pixel samples
        let cellSize: CGFloat = 10
        let previewSize = CGFloat(gridCount) * cellSize // 110×110
        let footerH: CGFloat = 38
        let loupeW = previewSize
        let loupeH = previewSize + footerH
        let offset: CGFloat = 22

        var originX = pt.x + offset
        var originY = pt.y + offset
        if originX + loupeW + 12 > bounds.width {
            originX = pt.x - loupeW - offset
        }
        if originY + loupeH + 12 > bounds.height {
            originY = pt.y - loupeH - offset
        }
        let loupeRect = CGRect(x: round(originX), y: round(originY), width: loupeW, height: loupeH)
        let previewRect = CGRect(x: loupeRect.minX, y: loupeRect.minY, width: previewSize, height: previewSize)

        let scale = snapshot.backingScale
        let pxX = Int(round(pt.x * scale))
        let pxY = Int(round(pt.y * scale))
        let half = gridCount / 2
        let cropRect = CGRect(
            x: max(0, min(snapshot.image.width - gridCount, pxX - half)),
            y: max(0, min(snapshot.image.height - gridCount, pxY - half)),
            width: gridCount,
            height: gridCount
        )

        ctx.saveGState()
        let outerPath = CGPath(roundedRect: loupeRect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 14, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.addPath(outerPath)
        ctx.setFillColor(GazeTheme.hudPillBgNS.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(outerPath)
        ctx.clip()

        // Pixel-sharp zoomed crop
        if let patch = snapshot.image.cropping(to: cropRect) {
            ctx.saveGState()
            ctx.interpolationQuality = .none
            ctx.translateBy(x: previewRect.minX, y: previewRect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(patch, in: CGRect(origin: .zero, size: previewRect.size))
            ctx.restoreGState()
        }

        // Subtle pixel grid
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
        ctx.setLineWidth(0.5)
        for i in 1..<gridCount {
            let x = previewRect.minX + CGFloat(i) * cellSize
            let y = previewRect.minY + CGFloat(i) * cellSize
            ctx.move(to: CGPoint(x: x, y: previewRect.minY))
            ctx.addLine(to: CGPoint(x: x, y: previewRect.maxY))
            ctx.move(to: CGPoint(x: previewRect.minX, y: y))
            ctx.addLine(to: CGPoint(x: previewRect.maxX, y: y))
        }
        ctx.strokePath()

        // Center pixel highlight box
        let centerBox = CGRect(
            x: previewRect.minX + CGFloat(half) * cellSize,
            y: previewRect.minY + CGFloat(half) * cellSize,
            width: cellSize,
            height: cellSize
        )
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.7).cgColor)
        ctx.setLineWidth(2.0)
        ctx.stroke(centerBox)
        ctx.setStrokeColor(GazeTheme.accentNS.cgColor)
        ctx.setLineWidth(1.25)
        ctx.stroke(centerBox)

        // Footer separator & info (coords + HEX color)
        let footerRect = CGRect(x: loupeRect.minX, y: previewRect.maxY, width: loupeW, height: footerH)
        ctx.setFillColor(GazeTheme.hudPillBgNS.cgColor)
        ctx.fill(footerRect)

        let hex = samplePixelHex(at: pt) ?? "#000000"
        let sampleColor = NSColor(hex: hex) ?? .black

        let coordText = "\(pxX), \(pxY)"
        (coordText as NSString).draw(at: CGPoint(x: footerRect.minX + 8, y: footerRect.minY + 4), withAttributes: LoupeText.coord)

        let swatchRect = CGRect(x: footerRect.minX + 8, y: footerRect.minY + 20, width: 10, height: 10)
        ctx.setFillColor(sampleColor.cgColor)
        ctx.fillEllipse(in: swatchRect)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokeEllipse(in: swatchRect)

        (hex as NSString).draw(at: CGPoint(x: swatchRect.maxX + 6, y: footerRect.minY + 18.5), withAttributes: LoupeText.hex)

        ("C" as NSString).draw(at: CGPoint(x: footerRect.maxX - 15, y: footerRect.minY + 19), withAttributes: LoupeText.hint)

        ctx.restoreGState()

        // Crisp outer rim
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: loupeRect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 9.5, cornerHeight: 9.5, transform: nil))
        ctx.setStrokeColor(GazeTheme.hudPillBorderNS.cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func samplePixelHex(at pt: CGPoint) -> String? {
        let scale = snapshot.backingScale
        let pxX = max(0, min(snapshot.image.width - 1, Int(round(pt.x * scale))))
        let pxY = max(0, min(snapshot.image.height - 1, Int(round(pt.y * scale))))
        guard let onePx = snapshot.image.cropping(to: CGRect(x: pxX, y: pxY, width: 1, height: 1)) else {
            return nil
        }
        var rgba = [UInt8](repeating: 0, count: 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(onePx, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return String(format: "#%02X%02X%02X", rgba[0], rgba[1], rgba[2])
    }

    // MARK: - Layout & Helpers

    private func updateFloatingBars() {
        guard let sel = selectionRect, sel.width >= 8, sel.height >= 8 else {
            toolbarView.isHidden = true
            optionsBarView.isHidden = true
            return
        }

        toolbarView.sync(
            activeTool: document.activeTool,
            canUndo: document.canUndo,
            canRedo: document.canRedo
        )

        let showOptions = document.activeTool != .select
        if showOptions {
            optionsBarView.configure(
                tool: document.activeTool,
                colorHex: document.colorHex,
                strokeWidth: document.strokeWidth,
                filled: document.filled,
                penStyle: document.penStyle,
                blurStyle: document.blurStyle,
                blurStrength: document.blurStrength,
                fontSize: document.fontSize
            )
        }

        let placement = InplaceToolbarLayout.compute(
            selectionRect: sel,
            canvasBounds: bounds,
            toolbarSize: toolbarView.frame.size,
            optionsSize: showOptions ? optionsBarView.frame.size : nil
        )

        toolbarView.frame = placement.toolbarFrame
        toolbarView.isHidden = false

        if let optFrame = placement.optionsFrame, showOptions {
            optionsBarView.frame = optFrame
            optionsBarView.isHidden = false
        } else {
            optionsBarView.isHidden = true
        }
    }

    private func croppedBaseImage(for sel: CGRect) -> CGImage? {
        if cachedCropRect == sel, let cached = cachedCroppedBase {
            return cached
        }
        let scaleX = CGFloat(snapshot.image.width) / max(1, bounds.width)
        let scaleY = CGFloat(snapshot.image.height) / max(1, bounds.height)
        let cropPixels = CGRect(
            x: max(0, sel.minX * scaleX),
            y: max(0, sel.minY * scaleY),
            width: min(CGFloat(snapshot.image.width), sel.width * scaleX),
            height: min(CGFloat(snapshot.image.height), sel.height * scaleY)
        ).integral
        let cropped = snapshot.image.cropping(to: cropPixels)
        cachedCropRect = sel
        cachedCroppedBase = cropped
        return cropped
    }

    private func handlePoint(_ handle: ResizeHandle, for rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .top: return CGPoint(x: rect.midX, y: rect.minY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .right: return CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottom: return CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        case .left: return CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    static func hitTestResizeHandle(at point: CGPoint, in rect: CGRect) -> ResizeHandle? {
        let cornerRadius: CGFloat = 9
        let corners: [(ResizeHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
        ]
        for (handle, hp) in corners {
            if hypot(point.x - hp.x, point.y - hp.y) <= cornerRadius {
                return handle
            }
        }

        // Edge midpoints and full border strips so hovering anywhere along an edge resizes smoothly
        let edgeMargin: CGFloat = 6
        let midRadius: CGFloat = 9
        let mids: [(ResizeHandle, CGPoint)] = [
            (.top, CGPoint(x: rect.midX, y: rect.minY)),
            (.bottom, CGPoint(x: rect.midX, y: rect.maxY)),
            (.left, CGPoint(x: rect.minX, y: rect.midY)),
            (.right, CGPoint(x: rect.maxX, y: rect.midY)),
        ]
        for (handle, hp) in mids {
            if hypot(point.x - hp.x, point.y - hp.y) <= midRadius {
                return handle
            }
        }

        if abs(point.y - rect.minY) <= edgeMargin && point.x >= rect.minX - edgeMargin && point.x <= rect.maxX + edgeMargin {
            return .top
        }
        if abs(point.y - rect.maxY) <= edgeMargin && point.x >= rect.minX - edgeMargin && point.x <= rect.maxX + edgeMargin {
            return .bottom
        }
        if abs(point.x - rect.minX) <= edgeMargin && point.y >= rect.minY - edgeMargin && point.y <= rect.maxY + edgeMargin {
            return .left
        }
        if abs(point.x - rect.maxX) <= edgeMargin && point.y >= rect.minY - edgeMargin && point.y <= rect.maxY + edgeMargin {
            return .right
        }
        return nil
    }

    private static let nwseFallbackCursor: NSCursor = makeDiagonalResizeCursor(nwse: true)
    private static let neswFallbackCursor: NSCursor = makeDiagonalResizeCursor(nwse: false)

    private static func makeDiagonalResizeCursor(nwse: Bool) -> NSCursor {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size)
        img.lockFocus()
        defer { img.unlockFocus() }

        let ctx = NSGraphicsContext.current?.cgContext
        ctx?.saveGState()
        ctx?.translateBy(x: 9, y: 9)
        ctx?.rotate(by: nwse ? .pi / 4 : -.pi / 4)

        let path = NSBezierPath()
        // Double-headed horizontal arrow (rotated ±45° into NW-SE or NE-SW)
        path.move(to: NSPoint(x: -7, y: 0))
        path.line(to: NSPoint(x: -3.5, y: 3.2))
        path.line(to: NSPoint(x: -3.5, y: 1.1))
        path.line(to: NSPoint(x: 3.5, y: 1.1))
        path.line(to: NSPoint(x: 3.5, y: 3.2))
        path.line(to: NSPoint(x: 7, y: 0))
        path.line(to: NSPoint(x: 3.5, y: -3.2))
        path.line(to: NSPoint(x: 3.5, y: -1.1))
        path.line(to: NSPoint(x: -3.5, y: -1.1))
        path.line(to: NSPoint(x: -3.5, y: -3.2))
        path.close()

        NSColor.white.setStroke()
        path.lineWidth = 2.0
        path.lineJoinStyle = .round
        path.stroke()

        NSColor.black.setFill()
        path.fill()
        ctx?.restoreGState()

        return NSCursor(image: img, hotSpot: NSPoint(x: 9, y: 9))
    }

    static func resizeCursor(for handle: ResizeHandle) -> NSCursor {
        if #available(macOS 15.0, *) {
            switch handle {
            case .topLeft, .bottomRight:
                return .frameResize(position: .topLeft, directions: .all)
            case .topRight, .bottomLeft:
                return .frameResize(position: .topRight, directions: .all)
            case .left, .right:
                return .frameResize(position: .left, directions: .all)
            case .top, .bottom:
                return .frameResize(position: .top, directions: .all)
            }
        }
        switch handle {
        case .left, .right:
            return .resizeLeftRight
        case .top, .bottom:
            return .resizeUpDown
        case .topLeft, .bottomRight:
            return nwseFallbackCursor
        case .topRight, .bottomLeft:
            return neswFallbackCursor
        }
    }

    private func resizedRect(_ r: CGRect, handle: ResizeHandle, dx: CGFloat, dy: CGFloat) -> CGRect {
        var minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
        switch handle {
        case .topLeft: minX += dx; minY += dy
        case .top: minY += dy
        case .topRight: maxX += dx; minY += dy
        case .right: maxX += dx
        case .bottomRight: maxX += dx; maxY += dy
        case .bottom: maxY += dy
        case .bottomLeft: minX += dx; maxY += dy
        case .left: minX += dx
        }
        let x1 = max(0, min(minX, maxX - 16))
        let y1 = max(0, min(minY, maxY - 16))
        let x2 = min(bounds.width, max(maxX, x1 + 16))
        let y2 = min(bounds.height, max(maxY, y1 + 16))
        return CGRect(x: x1, y: y1, width: x2 - x1, height: y2 - y1)
    }

    private func clampedToBounds(_ pt: CGPoint) -> CGPoint {
        CGPoint(
            x: max(0, min(bounds.width, pt.x)),
            y: max(0, min(bounds.height, pt.y))
        )
    }

    private func currentMousePoint() -> CGPoint {
        guard let win = window else { return .zero }
        let screenPt = NSEvent.mouseLocation
        let winPt = win.convertPoint(fromScreen: screenPt)
        return convert(winPt, from: nil)
    }

    private func updateCursor(for pt: CGPoint) {
        NSCursor.setHiddenUntilMouseMoves(false)

        switch dragMode {
        case .resizingSelection(let handle, _, _):
            Self.resizeCursor(for: handle).set()
            return
        case .movingSelection, .movingAnnotation:
            NSCursor.closedHand.set()
            return
        case .creatingSelection:
            NSCursor.crosshair.set()
            return
        case .drawingAnnotation:
            NSCursor.crosshair.set()
            return
        case .none:
            break
        }

        if !toolbarView.isHidden && toolbarView.frame.contains(pt) {
            NSCursor.arrow.set()
            return
        }
        if !optionsBarView.isHidden && optionsBarView.frame.contains(pt) {
            NSCursor.arrow.set()
            return
        }
        guard let sel = selectionRect else {
            NSCursor.crosshair.set()
            return
        }
        if document.activeTool != .select {
            if document.activeTool == .text {
                NSCursor.iBeam.set()
            } else {
                NSCursor.crosshair.set()
            }
            return
        }
        if let handle = Self.hitTestResizeHandle(at: pt, in: sel) {
            Self.resizeCursor(for: handle).set()
        } else if sel.contains(pt) {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }
}

/// Loupe footer text attributes, resolved once.
///
/// The loupe redraws on every mouse move. Building system monospaced fonts per
/// frame crashed a 3-day-old process inside CoreText (`ApplyFont` inserted a nil
/// object into an attribute dictionary). Resolving the fonts once removes the
/// per-frame font lookup and keeps a strong reference for the app lifetime.
@MainActor
private enum LoupeText {
    static let coord: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .medium),
        .foregroundColor: GazeTheme.hudPillSubtextNS,
    ]
    static let hex: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold),
        .foregroundColor: GazeTheme.hudPillTextNS,
    ]
    static let hint: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 9, weight: .medium),
        .foregroundColor: GazeTheme.hudPillSubtextNS,
    ]
}

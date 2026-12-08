import AppKit
import CoreGraphics

/// Single-surface native overlay view: handles window-snap selection, resize, and zero-handoff in-place annotation.
@MainActor
final class OverlayCanvasView: NSView, NSTextFieldDelegate {
    private let snapshot: DisplaySnapshot
    private let settings: AppSettings
    private let document: AnnotationDocument
    private let onComplete: (OverlayAction) -> Void

    private let toolbarView = InplaceToolbarView()
    private let optionsBarView = ToolOptionsBarView()

    // Selection state (display-local Y-down point coordinates)
    private var selectionRect: CGRect?
    private var hoveredWindow: DetectedWindow?
    private var windowSnapEnabled = true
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

    private enum ResizeHandle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    private var dragMode: DragMode = .none
    private var activeTextField: NSTextField?
    private var activeTextPoint: CGPoint?
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(
        snapshot: DisplaySnapshot,
        settings: AppSettings,
        initialSelection: CGRect? = nil,
        onComplete: @escaping (OverlayAction) -> Void
    ) {
        self.snapshot = snapshot
        self.settings = settings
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

        toolbarView.onPin = { [weak self] in self?.performPin() }
        toolbarView.onSave = { [weak self] in self?.performSave() }
        toolbarView.onCopy = { [weak self] in self?.performCopy() }
        toolbarView.onCancel = { [weak self] in self?.onComplete(.cancel) }

        optionsBarView.onColorChange = { [weak self] hex in
            guard let self else { return }
            self.document.colorHex = hex
            self.document.applyCurrentStyleToSelection()
            self.needsDisplay = true
        }
        optionsBarView.onStrokeWidthChange = { [weak self] width in
            guard let self else { return }
            self.document.strokeWidth = width
            self.document.applyCurrentStyleToSelection()
            self.needsDisplay = true
        }
        optionsBarView.onFilledChange = { [weak self] filled in
            guard let self else { return }
            self.document.filled = filled
            self.document.applyCurrentStyleToSelection()
            self.needsDisplay = true
        }
        optionsBarView.onPenStyleChange = { [weak self] style in
            guard let self else { return }
            self.document.penStyle = style
            self.document.applyCurrentStyleToSelection()
            self.needsDisplay = true
        }
        optionsBarView.onBlurStyleChange = { [weak self] style in
            guard let self else { return }
            self.document.blurStyle = style
            self.document.applyCurrentStyleToSelection()
            self.needsDisplay = true
        }
        optionsBarView.onBlurStrengthChange = { [weak self] strength in
            guard let self else { return }
            self.document.blurStrength = strength
            self.document.applyCurrentStyleToSelection()
            self.needsDisplay = true
        }
        optionsBarView.onFontSizeChange = { [weak self] fontSize in
            guard let self else { return }
            self.document.fontSize = fontSize
            self.document.applyCurrentStyleToSelection()
            self.needsDisplay = true
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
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

        // 3. Draw in-place annotations clipped to selectionRect
        if let sel = selectionRect, sel.width > 1, sel.height > 1 {
            let croppedBase = croppedBaseImage(for: sel)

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
    }

    private func drawSelectionChrome(_ rect: CGRect, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
        ctx.setLineWidth(1.5)
        ctx.stroke(rect)

        // Subtle outer blue accent hairline
        ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(rect.insetBy(dx: -1, dy: -1))

        // Resize handles when in select mode (no active drawing tool)
        if document.activeTool == .select {
            for handle in ResizeHandle.allCases {
                let pt = handlePoint(handle, for: rect)
                let handleRect = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fillEllipse(in: handleRect)
                ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokeEllipse(in: handleRect)
            }
        }

        // Dimension badge (e.g. "1280 × 720")
        let pxW = Int(round(rect.width * snapshot.backingScale))
        let pxH = Int(round(rect.height * snapshot.backingScale))
        let badgeText = "\(pxW) × \(pxH)"
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white,
        ]
        let textSize = (badgeText as NSString).size(withAttributes: attrs)
        let pillSize = CGSize(width: textSize.width + 14, height: 22)
        let badgeY = rect.minY >= pillSize.height + 8 ? rect.minY - pillSize.height - 6 : rect.minY + 6
        let badgeX = max(8, min(bounds.width - pillSize.width - 8, rect.minX))
        let pillRect = CGRect(x: badgeX, y: badgeY, width: pillSize.width, height: pillSize.height)

        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.addPath(pillPath)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.72).cgColor)
        ctx.fillPath()

        (badgeText as NSString).draw(
            at: CGPoint(x: pillRect.minX + 7, y: pillRect.minY + (pillSize.height - textSize.height) * 0.5),
            withAttributes: attrs
        )

        ctx.restoreGState()
    }

    private func drawHoveredWindowHighlight(_ win: DetectedWindow, in ctx: CGContext) {
        ctx.saveGState()
        let rect = win.localRect
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(2.5)
        ctx.stroke(rect)

        let label = win.ownerName.isEmpty ? "Window" : win.ownerName
        let pxW = Int(round(rect.width * snapshot.backingScale))
        let pxH = Int(round(rect.height * snapshot.backingScale))
        let title = "\(label) · \(pxW) × \(pxH)  (Click to capture, drag for area)"
        let font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let sz = (title as NSString).size(withAttributes: attrs)
        let pill = CGRect(
            x: max(12, min(bounds.width - sz.width - 28, rect.minX + 8)),
            y: max(12, rect.minY + 8),
            width: sz.width + 16,
            height: 24
        )
        ctx.addPath(CGPath(roundedRect: pill, cornerWidth: 7, cornerHeight: 7, transform: nil))
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.75).cgColor)
        ctx.fillPath()
        (title as NSString).draw(
            at: CGPoint(x: pill.minX + 8, y: pill.minY + (pill.height - sz.height) * 0.5),
            withAttributes: attrs
        )
        ctx.restoreGState()
    }

    // MARK: - Mouse Handling

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if selectionRect == nil && windowSnapEnabled {
            hoveredWindow = snapshot.windows.first(where: { $0.localRect.contains(pt) })
            needsDisplay = true
        }
        updateCursor(for: pt)
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)

        // Ignore clicks on floating bars (handled by subviews)
        if !toolbarView.isHidden && toolbarView.frame.contains(pt) { return }
        if !optionsBarView.isHidden && optionsBarView.frame.contains(pt) { return }

        commitInlineTextIfNeeded()

        guard let sel = selectionRect else {
            dragMode = .creatingSelection(anchor: pt)
            return
        }

        // If a drawing tool is active and click is inside selection, start drawing!
        if document.activeTool != .select && sel.contains(pt) {
            let local = CGPoint(x: pt.x - sel.minX, y: pt.y - sel.minY)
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
            if let handle = hitTestResizeHandle(at: pt, in: sel) {
                dragMode = .resizingSelection(handle: handle, startMouse: pt, startRect: sel)
                return
            }

            if sel.contains(pt) {
                let local = CGPoint(x: pt.x - sel.minX, y: pt.y - sel.minY)
                if let hit = document.hitTest(at: local) {
                    document.selectedAnnotationID = hit.id
                    dragMode = .movingAnnotation(lastPoint: local, pushedUndo: false)
                    needsDisplay = true
                    return
                } else {
                    document.selectedAnnotationID = nil
                    dragMode = .movingSelection(startMouse: pt, startRect: sel)
                    needsDisplay = true
                    return
                }
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = clampedToBounds(convert(event.locationInWindow, from: nil))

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
        let pt = convert(event.locationInWindow, from: nil)

        switch dragMode {
        case .creatingSelection(let anchor):
            let dragDist = hypot(pt.x - anchor.x, pt.y - anchor.y)
            if dragDist < 5, let hovered = hoveredWindow {
                selectionRect = hovered.localRect
                hoveredWindow = nil
            }
            if let sel = selectionRect, sel.width < 8 || sel.height < 8 {
                selectionRect = nil
            }
            dragMode = .none
            updateFloatingBars()
            needsDisplay = true

        case .drawingAnnotation(let ann):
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
            needsDisplay = true

        case .movingSelection, .resizingSelection, .movingAnnotation:
            dragMode = .none
            updateFloatingBars()
            needsDisplay = true

        case .none:
            break
        }
    }

    // MARK: - Inline Text Editing

    private func beginInlineText(at localPoint: CGPoint, selectionOrigin: CGPoint) {
        commitInlineTextIfNeeded()

        let field = NSTextField(frame: NSRect(
            x: selectionOrigin.x + localPoint.x - 4,
            y: selectionOrigin.y + localPoint.y - 4,
            width: 240,
            height: max(28, document.fontSize + 12)
        ))
        field.font = NSFont.systemFont(ofSize: document.fontSize, weight: .semibold)
        field.textColor = NSColor(hex: document.colorHex) ?? .systemRed
        field.backgroundColor = NSColor.black.withAlphaComponent(0.28)
        field.isBezeled = false
        field.isBordered = true
        field.focusRingType = .none
        field.placeholderString = "Type text…"
        field.delegate = self

        addSubview(field)
        window?.makeFirstResponder(field)
        activeTextField = field
        activeTextPoint = localPoint
    }

    private func commitInlineTextIfNeeded() {
        guard let field = activeTextField, let pt = activeTextPoint else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()
        activeTextField = nil
        activeTextPoint = nil
        window?.makeFirstResponder(self)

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

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(insertNewline(_:)) {
            commitInlineTextIfNeeded()
            return true
        }
        if commandSelector == #selector(cancelOperation(_:)) {
            activeTextField?.removeFromSuperview()
            activeTextField = nil
            activeTextPoint = nil
            window?.makeFirstResponder(self)
            return true
        }
        return false
    }

    // MARK: - Keyboard Shortcuts

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if event.keyCode == 53 { // Escape
            if activeTextField != nil {
                activeTextField?.removeFromSuperview()
                activeTextField = nil
                activeTextPoint = nil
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

    private func hitTestResizeHandle(at point: CGPoint, in rect: CGRect) -> ResizeHandle? {
        for handle in ResizeHandle.allCases {
            let hp = handlePoint(handle, for: rect)
            if hypot(point.x - hp.x, point.y - hp.y) <= 9 {
                return handle
            }
        }
        return nil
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
        if hitTestResizeHandle(at: pt, in: sel) != nil {
            NSCursor.pointingHand.set()
        } else if sel.contains(pt) {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }
}

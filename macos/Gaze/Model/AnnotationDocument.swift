import CoreGraphics
import Foundation

/// Manages annotations, undo/redo history, active tool, and drawing options.
final class AnnotationDocument {
    private(set) var annotations: [Annotation] = []
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []

    var activeTool: AnnotationTool = .select
    var selectedAnnotationID: UUID?

    // Tool options
    var colorHex: String = "#EF4444"
    var strokeWidth: CGFloat = 3
    var filled: Bool = false
    var penStyle: PenStyle = .pen
    var blurStyle: BlurStyle = .mosaic
    var blurStrength: CGFloat = 12
    var fontSize: CGFloat = 16

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var nextStepNumber: Int {
        let maxExisting = annotations
            .filter { $0.kind == .counter }
            .map(\.stepNumber)
            .max() ?? 0
        return maxExisting + 1
    }

    init(defaults: EditorDefaults = EditorDefaults()) {
        self.colorHex = defaults.defaultColorHex
        self.strokeWidth = defaults.strokeWidth
        self.fontSize = defaults.fontSize
        self.filled = defaults.filled
        self.penStyle = defaults.penStyle
        self.blurStyle = defaults.blurStyle
        self.blurStrength = defaults.blurStrength
    }

    func persistedEditorDefaults(merging base: EditorDefaults = EditorDefaults()) -> EditorDefaults {
        var next = base
        next.defaultColorHex = colorHex
        next.strokeWidth = strokeWidth
        next.fontSize = fontSize
        next.filled = filled
        next.penStyle = penStyle
        next.blurStyle = blurStyle
        next.blurStrength = blurStrength
        return next
    }

    func pushUndoCheckpoint() {
        undoStack.append(annotations)
        if undoStack.count > 80 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    func add(_ annotation: Annotation) {
        pushUndoCheckpoint()
        annotations.append(annotation)
        selectedAnnotationID = annotation.id
    }

    func update(_ annotation: Annotation, recordUndo: Bool = false) {
        guard let idx = annotations.firstIndex(where: { $0.id == annotation.id }) else { return }
        if recordUndo {
            pushUndoCheckpoint()
        }
        annotations[idx] = annotation
    }

    func deleteSelected() -> Bool {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id })
        else { return false }
        pushUndoCheckpoint()
        annotations.remove(at: idx)
        selectedAnnotationID = nil
        return true
    }

    @discardableResult
    func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(annotations)
        annotations = previous
        if let id = selectedAnnotationID, !annotations.contains(where: { $0.id == id }) {
            selectedAnnotationID = nil
        }
        return true
    }

    @discardableResult
    func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(annotations)
        annotations = next
        if let id = selectedAnnotationID, !annotations.contains(where: { $0.id == id }) {
            selectedAnnotationID = nil
        }
        return true
    }

    func hitTest(at point: CGPoint) -> Annotation? {
        for annotation in annotations.reversed() {
            if annotation.hitTest(point: point) {
                return annotation
            }
        }
        return nil
    }

    func selectedAnnotation() -> Annotation? {
        guard let id = selectedAnnotationID else { return nil }
        return annotations.first(where: { $0.id == id })
    }

    func translateSelected(dx: CGFloat, dy: CGFloat) {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id })
        else { return }
        annotations[idx].translate(dx: dx, dy: dy)
    }

    func applyCurrentStyleToSelection() {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id })
        else { return }
        pushUndoCheckpoint()
        annotations[idx].colorHex = colorHex
        annotations[idx].strokeWidth = strokeWidth
        annotations[idx].filled = filled
        annotations[idx].penStyle = penStyle
        annotations[idx].blurStyle = blurStyle
        annotations[idx].blurStrength = blurStrength
        annotations[idx].fontSize = fontSize
    }
}

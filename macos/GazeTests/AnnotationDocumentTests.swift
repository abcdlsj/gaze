import XCTest
@testable import Gaze

final class AnnotationDocumentTests: XCTestCase {
    func testAddUndoRedoAndDelete() {
        let doc = AnnotationDocument()
        XCTAssertFalse(doc.canUndo)
        XCTAssertFalse(doc.canRedo)

        let rect = Annotation(kind: .rect, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 110, y: 90))
        doc.add(rect)
        XCTAssertEqual(doc.annotations.count, 1)
        XCTAssertTrue(doc.canUndo)

        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.annotations.count, 0)
        XCTAssertTrue(doc.canRedo)

        XCTAssertTrue(doc.redo())
        XCTAssertEqual(doc.annotations.count, 1)

        doc.selectedAnnotationID = rect.id
        XCTAssertTrue(doc.deleteSelected())
        XCTAssertEqual(doc.annotations.count, 0)
    }

    func testStepCounterIncrements() {
        let doc = AnnotationDocument()
        XCTAssertEqual(doc.nextStepNumber, 1)
        doc.add(Annotation(kind: .counter, start: CGPoint(x: 20, y: 20), stepNumber: doc.nextStepNumber))
        XCTAssertEqual(doc.nextStepNumber, 2)
        doc.add(Annotation(kind: .counter, start: CGPoint(x: 60, y: 40), stepNumber: doc.nextStepNumber))
        XCTAssertEqual(doc.nextStepNumber, 3)
    }

    func testHitTestingAndTranslation() {
        let doc = AnnotationDocument()
        let arrow = Annotation(kind: .arrow, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 110, y: 10))
        doc.add(arrow)

        XCTAssertEqual(doc.hitTest(at: CGPoint(x: 60, y: 12))?.id, arrow.id)
        XCTAssertNil(doc.hitTest(at: CGPoint(x: 60, y: 50)))

        doc.selectedAnnotationID = arrow.id
        doc.translateSelected(dx: 0, dy: 40)
        XCTAssertEqual(doc.hitTest(at: CGPoint(x: 60, y: 50))?.id, arrow.id)
    }
}

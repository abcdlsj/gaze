import XCTest
@testable import Gaze

final class ToolbarLayoutTests: XCTestCase {
    let canvas = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let toolbarSize = CGSize(width: 480, height: 40)
    let optionsSize = CGSize(width: 340, height: 36)

    func testPlacesBelowSelectionWhenRoomAvailable() {
        let selection = CGRect(x: 200, y: 150, width: 600, height: 400)
        let placement = InplaceToolbarLayout.compute(
            selectionRect: selection,
            canvasBounds: canvas,
            toolbarSize: toolbarSize,
            optionsSize: optionsSize
        )
        XCTAssertEqual(placement.toolbarFrame.minY, selection.maxY + 10)
        XCTAssertEqual(placement.toolbarFrame.maxX, selection.maxX)
        XCTAssertNotNil(placement.optionsFrame)
        XCTAssertGreaterThan(placement.optionsFrame!.minY, placement.toolbarFrame.maxY)
    }

    func testFlipsAboveSelectionWhenNearBottomEdge() {
        let selection = CGRect(x: 200, y: 500, width: 600, height: 370)
        let placement = InplaceToolbarLayout.compute(
            selectionRect: selection,
            canvasBounds: canvas,
            toolbarSize: toolbarSize,
            optionsSize: optionsSize
        )
        XCTAssertLessThan(placement.toolbarFrame.maxY, selection.minY)
        XCTAssertNotNil(placement.optionsFrame)
        XCTAssertLessThan(placement.optionsFrame!.maxY, placement.toolbarFrame.minY)
    }

    func testFloatsInsideBottomWhenSelectionIsFullscreen() {
        let placement = InplaceToolbarLayout.compute(
            selectionRect: canvas,
            canvasBounds: canvas,
            toolbarSize: toolbarSize,
            optionsSize: optionsSize
        )
        XCTAssertTrue(canvas.contains(placement.toolbarFrame))
        XCTAssertNotNil(placement.optionsFrame)
        XCTAssertTrue(canvas.contains(placement.optionsFrame!))
    }

    @MainActor
    func testResizeHandleHitTestingAndDirectionalCursors() {
        let sel = CGRect(x: 100, y: 100, width: 300, height: 200)

        // Corners win over adjacent edges
        XCTAssertEqual(OverlayCanvasView.hitTestResizeHandle(at: CGPoint(x: 100, y: 100), in: sel), .topLeft)
        XCTAssertEqual(OverlayCanvasView.hitTestResizeHandle(at: CGPoint(x: 400, y: 100), in: sel), .topRight)
        XCTAssertEqual(OverlayCanvasView.hitTestResizeHandle(at: CGPoint(x: 400, y: 300), in: sel), .bottomRight)
        XCTAssertEqual(OverlayCanvasView.hitTestResizeHandle(at: CGPoint(x: 100, y: 300), in: sel), .bottomLeft)

        // Full-edge strips (not just midpoints) hit the corresponding edge handle
        XCTAssertEqual(OverlayCanvasView.hitTestResizeHandle(at: CGPoint(x: 180, y: 100), in: sel), .top)
        XCTAssertEqual(OverlayCanvasView.hitTestResizeHandle(at: CGPoint(x: 320, y: 300), in: sel), .bottom)
        XCTAssertEqual(OverlayCanvasView.hitTestResizeHandle(at: CGPoint(x: 100, y: 160), in: sel), .left)
        XCTAssertEqual(OverlayCanvasView.hitTestResizeHandle(at: CGPoint(x: 400, y: 240), in: sel), .right)

        // Interior returns nil (drag/move region)
        XCTAssertNil(OverlayCanvasView.hitTestResizeHandle(at: CGPoint(x: 250, y: 200), in: sel))

        // Every resize handle uses a directional resize cursor, never pointingHand/openHand
        for handle in OverlayCanvasView.ResizeHandle.allCases {
            let cursor = OverlayCanvasView.resizeCursor(for: handle)
            XCTAssertNotEqual(cursor, NSCursor.pointingHand)
            XCTAssertNotEqual(cursor, NSCursor.openHand)
            XCTAssertNotEqual(cursor, NSCursor.arrow)
        }
    }
}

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
}

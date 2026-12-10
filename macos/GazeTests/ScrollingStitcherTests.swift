import AppKit
import CoreGraphics
import XCTest
@testable import Gaze

final class ScrollingStitcherTests: XCTestCase {
    /// Generates a synthetic tall document image with distinct horizontal colored/patterned bands
    /// so any vertical crop has unique vertical texture.
    private func makeTallDocumentImage(width: Int, totalHeight: Int) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: totalHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        // Fill white background
        ctx.setFillColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: totalHeight))

        // Draw unique horizontal content rows every 18px
        let bandH = 18
        var idx = 0
        for y in stride(from: 0, to: totalHeight, by: bandH) {
            let r = CGFloat((idx * 53 + 31) % 200) / 255.0
            let g = CGFloat((idx * 97 + 67) % 200) / 255.0
            let b = CGFloat((idx * 139 + 19) % 200) / 255.0
            ctx.setFillColor(red: r, green: g, blue: b, alpha: 1)
            let barW = CGFloat(width / 3 + ((idx * 37) % (width / 2)))
            let rectY = CGFloat(totalHeight - y - bandH + 3)
            let rectH = CGFloat(bandH - 6)
            ctx.fill(CGRect(x: 24, y: rectY, width: barW, height: rectH))
            idx += 1
        }
        return ctx.makeImage()!
    }

    func testExactVerticalShiftAndStitch() throws {
        let width = 320
        let viewportH = 260
        let shift = 90
        let doc = makeTallDocumentImage(width: width, totalHeight: 700)

        let frame1 = try XCTUnwrap(doc.cropping(to: CGRect(x: 0, y: 0, width: width, height: viewportH)))
        let frame2 = try XCTUnwrap(doc.cropping(to: CGRect(x: 0, y: shift, width: width, height: viewportH)))

        let result = ImageStitcher.stitch(accumulated: frame1, nextFrame: frame2, maxHeight: 5000)
        switch result {
        case .stitched(let combined, let added):
            XCTAssertTrue(abs(added - shift) <= 2, "Expected shift ~\(shift), got \(added)")
            XCTAssertEqual(combined.height, viewportH + added)
            XCTAssertEqual(combined.width, width)
        default:
            XCTFail("Expected .stitched result")
        }
    }

    func testIdenticalFrameReturnsNoMovement() throws {
        let doc = makeTallDocumentImage(width: 240, totalHeight: 400)
        let frame = try XCTUnwrap(doc.cropping(to: CGRect(x: 0, y: 0, width: 240, height: 220)))

        let result = ImageStitcher.stitch(accumulated: frame, nextFrame: frame, maxHeight: 5000)
        if case .noMovement = result {
            // Expected
        } else {
            XCTFail("Expected .noMovement for identical frames")
        }
    }

    func testMaxHeightClamping() throws {
        let width = 240
        let viewportH = 220
        let doc = makeTallDocumentImage(width: width, totalHeight: 600)
        let frame1 = try XCTUnwrap(doc.cropping(to: CGRect(x: 0, y: 0, width: width, height: viewportH)))
        let frame2 = try XCTUnwrap(doc.cropping(to: CGRect(x: 0, y: 100, width: width, height: viewportH)))

        let result = ImageStitcher.stitch(accumulated: frame1, nextFrame: frame2, maxHeight: 260)
        switch result {
        case .maxHeightReached(let finalImage):
            XCTAssertEqual(finalImage.height, 260)
        default:
            XCTFail("Expected .maxHeightReached when cap is exceeded")
        }
    }

    func testMenuKeyEquivalentParsing() {
        let f1 = HotkeyManager.menuKeyEquivalent(for: "F1")
        XCTAssertEqual(f1?.key, String(UnicodeScalar(NSF1FunctionKey)!))
        XCTAssertEqual(f1?.modifiers, [])

        let shiftF1 = HotkeyManager.menuKeyEquivalent(for: "Shift+F1")
        XCTAssertEqual(shiftF1?.key, String(UnicodeScalar(NSF1FunctionKey)!))
        XCTAssertEqual(shiftF1?.modifiers, [.shift])

        let cmdShiftV = HotkeyManager.menuKeyEquivalent(for: "Command+Shift+V")
        XCTAssertEqual(cmdShiftV?.key, "v")
        XCTAssertEqual(cmdShiftV?.modifiers, [.command, .shift])

        XCTAssertNil(HotkeyManager.menuKeyEquivalent(for: ""))
    }
}

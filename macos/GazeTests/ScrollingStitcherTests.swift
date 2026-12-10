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

    /// Generates a viewport frame from a tall document with an optional sticky header & sticky footer.
    private func makeViewportFrame(
        doc: CGImage,
        scrollOffset: Int,
        viewportH: Int,
        stickyHeaderH: Int = 0,
        stickyFooterH: Int = 0
    ) -> CGImage {
        let width = doc.width
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: viewportH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let bodyH = viewportH - stickyHeaderH - stickyFooterH
        if let bodyCrop = doc.cropping(to: CGRect(x: 0, y: scrollOffset, width: width, height: bodyH)) {
            ctx.draw(bodyCrop, in: CGRect(x: 0, y: stickyFooterH, width: width, height: bodyH))
        }
        if stickyHeaderH > 0 {
            ctx.setFillColor(red: 0.14, green: 0.16, blue: 0.22, alpha: 1)
            ctx.fill(CGRect(x: 0, y: viewportH - stickyHeaderH, width: width, height: stickyHeaderH))
        }
        if stickyFooterH > 0 {
            ctx.setFillColor(red: 0.20, green: 0.20, blue: 0.24, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: stickyFooterH))
        }
        return ctx.makeImage()!
    }

    func testStatefulStitcherWithStickyHeaderAndFooter() throws {
        let width = 360
        let viewportH = 300
        let headerH = 44
        let footerH = 32
        let doc = makeTallDocumentImage(width: width, totalHeight: 1200)

        let f0 = makeViewportFrame(doc: doc, scrollOffset: 0, viewportH: viewportH, stickyHeaderH: headerH, stickyFooterH: footerH)
        let f1 = makeViewportFrame(doc: doc, scrollOffset: 110, viewportH: viewportH, stickyHeaderH: headerH, stickyFooterH: footerH)
        let f2 = makeViewportFrame(doc: doc, scrollOffset: 220, viewportH: viewportH, stickyHeaderH: headerH, stickyFooterH: footerH)

        let stitcher = try XCTUnwrap(ScrollingStitcher(firstFrame: f0, maxHeight: 5000))
        let o1 = stitcher.pushFrame(f1)
        let o2 = stitcher.pushFrame(f2)

        guard case .appended(let added1, _) = o1,
              case .appended(let added2, _) = o2
        else {
            XCTFail("Expected both frames to stitch cleanly with sticky header & footer")
            return
        }

        XCTAssertTrue(abs(added1 - 110) <= 2, "Expected ~110, got \(added1)")
        XCTAssertTrue(abs(added2 - 110) <= 2, "Expected ~110, got \(added2)")

        let finalImage = try XCTUnwrap(stitcher.finalize())
        let expectedH = viewportH + added1 + added2
        XCTAssertEqual(finalImage.height, expectedH)
        XCTAssertEqual(finalImage.width, width)
    }

    func testStitcherHandlesLargeBlankWhitespaceBand() throws {
        let width = 320
        let totalH = 900
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: totalH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(red: 0.98, green: 0.98, blue: 0.99, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: totalH))

        // Leave a huge blank band across top-middle (y=40..180 in top-down space),
        // with distinct content only in the lower half of the viewport.
        for i in 0..<24 {
            let yTop = 200 + i * 24
            let cgY = CGFloat(totalH - yTop - 14)
            ctx.setFillColor(
                red: CGFloat((i * 41 + 20) % 210) / 255.0,
                green: CGFloat((i * 83 + 50) % 210) / 255.0,
                blue: CGFloat((i * 127 + 30) % 210) / 255.0,
                alpha: 1
            )
            ctx.fill(CGRect(x: 20, y: cgY, width: CGFloat(100 + (i * 29) % 160), height: 12))
        }
        let doc = ctx.makeImage()!

        let f0 = try XCTUnwrap(doc.cropping(to: CGRect(x: 0, y: 0, width: width, height: 320)))
        let f1 = try XCTUnwrap(doc.cropping(to: CGRect(x: 0, y: 95, width: width, height: 320)))

        let stitcher = try XCTUnwrap(ScrollingStitcher(firstFrame: f0, maxHeight: 5000))
        let outcome = stitcher.pushFrame(f1)
        switch outcome {
        case .appended(let added, _):
            XCTAssertTrue(abs(added - 95) <= 2, "Expected ~95, got \(added)")
        default:
            XCTFail("Expected stitcher to find high-variance band despite large whitespace")
        }
    }
}

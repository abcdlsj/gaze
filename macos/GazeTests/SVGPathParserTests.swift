import AppKit
import XCTest
@testable import Gaze

final class SVGPathParserTests: XCTestCase {
    func testAllGeneratedKubaiIconsParseToValidPaths() {
        for icon in KubaiIconName.allCases {
            XCTAssertFalse(icon.primitives.isEmpty, "Icon \(icon.rawValue) has no primitives")
            for primitive in icon.primitives {
                let path = SVGPathParser.parse(primitive.pathData)
                XCTAssertFalse(path.isEmpty, "Icon \(icon.rawValue) produced an empty CGPath")
                let box = path.boundingBoxOfPath
                XCTAssertGreaterThanOrEqual(box.minX, -4, "Icon \(icon.rawValue) out of bounds minX")
                XCTAssertGreaterThanOrEqual(box.minY, -4, "Icon \(icon.rawValue) out of bounds minY")
                XCTAssertLessThanOrEqual(box.maxX, 28, "Icon \(icon.rawValue) out of bounds maxX")
                XCTAssertLessThanOrEqual(box.maxY, 28, "Icon \(icon.rawValue) out of bounds maxY")
            }
        }
    }

    func testKubaiIconRendersTemplateAndTintedImages() {
        let template = KubaiIcon.image(.aperture, size: 18)
        XCTAssertTrue(template.isTemplate)
        XCTAssertEqual(template.size, NSSize(width: 18, height: 18))

        let tinted = KubaiIcon.image(.pin, size: 17, tint: .systemBlue)
        XCTAssertFalse(tinted.isTemplate)
        XCTAssertEqual(tinted.size, NSSize(width: 17, height: 17))
    }

    func testArcPathProducesExpectedCircleBounds() {
        let path = SVGPathParser.parse("M4 12A8 8 0 1 0 20 12A8 8 0 1 0 4 12Z")
        let box = path.boundingBoxOfPath
        XCTAssertEqual(box.minX, 4, accuracy: 0.5)
        XCTAssertEqual(box.maxX, 20, accuracy: 0.5)
        XCTAssertEqual(box.minY, 4, accuracy: 0.5)
        XCTAssertEqual(box.maxY, 20, accuracy: 0.5)
    }
}

import XCTest
@testable import Gaze

final class SettingsStoreTests: XCTestCase {
    @MainActor
    func testSettingsPersistenceRoundTrip() {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("gaze-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = SettingsStore(fileURL: tmp)
        store.settings.resizeRetina1x = true
        store.settings.showMagnifier = false
        store.settings.launchAtLogin = true
        store.settings.scrollingMaxHeight = 20_000
        store.settings.scrollingSpeed = 0.85
        store.settings.hotkeys.captureArea = "Command+Shift+4"
        store.settings.hotkeys.captureOCR = "Command+Shift+O"
        store.settings.editor.defaultColorHex = "#007AFF"
        store.settings.editor.strokeWidth = 5
        store.settings.editor.fontSize = 22
        store.settings.editor.filled = true
        store.settings.editor.penStyle = .highlighter
        store.settings.editor.blurStyle = .gaussian
        store.settings.editor.blurStrength = 18

        let reloaded = SettingsStore(fileURL: tmp)
        XCTAssertTrue(reloaded.settings.resizeRetina1x)
        XCTAssertFalse(reloaded.settings.showMagnifier)
        XCTAssertTrue(reloaded.settings.launchAtLogin)
        XCTAssertEqual(reloaded.settings.scrollingMaxHeight, 20_000)
        XCTAssertEqual(reloaded.settings.scrollingSpeed, 0.85, accuracy: 0.001)
        XCTAssertEqual(reloaded.settings.hotkeys.captureArea, "Command+Shift+4")
        XCTAssertEqual(reloaded.settings.hotkeys.captureOCR, "Command+Shift+O")
        XCTAssertEqual(reloaded.settings.editor.defaultColorHex, "#007AFF")
        XCTAssertEqual(reloaded.settings.editor.strokeWidth, 5)
        XCTAssertEqual(reloaded.settings.editor.fontSize, 22)
        XCTAssertTrue(reloaded.settings.editor.filled)
        XCTAssertEqual(reloaded.settings.editor.penStyle, .highlighter)
        XCTAssertEqual(reloaded.settings.editor.blurStyle, .gaussian)
        XCTAssertEqual(reloaded.settings.editor.blurStrength, 18)
    }

    func testEditorDefaultsBackwardCompatibleDecodeAndDocumentRoundTrip() throws {
        let legacyJSON = """
        {
          "default_color": "#22C55E",
          "stroke_width": 8,
          "font_size": 30
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(EditorDefaults.self, from: legacyJSON)
        XCTAssertEqual(decoded.defaultColorHex, "#22C55E")
        XCTAssertEqual(decoded.strokeWidth, 8)
        XCTAssertEqual(decoded.fontSize, 30)
        XCTAssertFalse(decoded.filled)
        XCTAssertEqual(decoded.penStyle, .pen)
        XCTAssertEqual(decoded.blurStyle, .mosaic)

        let doc = AnnotationDocument(defaults: decoded)
        XCTAssertEqual(doc.colorHex, "#22C55E")
        XCTAssertEqual(doc.strokeWidth, 8)
        XCTAssertEqual(doc.fontSize, 30)

        doc.colorHex = "#F59E0B"
        doc.strokeWidth = 2
        doc.fontSize = 13
        doc.filled = true
        doc.penStyle = .highlighter
        doc.blurStyle = .blackout
        doc.blurStrength = 20

        let next = doc.persistedEditorDefaults(merging: decoded)
        XCTAssertEqual(next.defaultColorHex, "#F59E0B")
        XCTAssertEqual(next.strokeWidth, 2)
        XCTAssertEqual(next.fontSize, 13)
        XCTAssertTrue(next.filled)
        XCTAssertEqual(next.penStyle, .highlighter)
        XCTAssertEqual(next.blurStyle, .blackout)
        XCTAssertEqual(next.blurStrength, 20)
        XCTAssertEqual(next.copyClosesOverlay, decoded.copyClosesOverlay)
        XCTAssertEqual(next.saveClosesOverlay, decoded.saveClosesOverlay)
    }

    func testHotkeyParser() {
        XCTAssertNotNil(HotkeyManager.parseShortcut("F1"))
        XCTAssertNotNil(HotkeyManager.parseShortcut("Shift+F1"))
        XCTAssertNotNil(HotkeyManager.parseShortcut("Command+Shift+V"))
        XCTAssertNil(HotkeyManager.parseShortcut(""))
    }

    func testColorHexRoundTrip() {
        let color = NSColor(hex: "#EF4444")
        XCTAssertNotNil(color)
        XCTAssertEqual(color?.hexString, "#EF4444")
    }

    func testPlaySoundDefaultsToFalse() {
        XCTAssertFalse(AppSettings().playSound)
    }

    @MainActor
    func testWriteImageProducesSinglePasteboardItem() {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }

        let ctx = CGContext(
            data: nil,
            width: 16,
            height: 16,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let cgImage = ctx.makeImage()!

        let before = pb.changeCount
        AppController.writeImage(cgImage, pointSize: NSSize(width: 8, height: 8), to: pb)

        XCTAssertEqual(pb.changeCount, before + 1)
        XCTAssertEqual(pb.pasteboardItems?.count, 1)
        XCTAssertNotNil(pb.pasteboardItems?.first?.data(forType: .png))
        XCTAssertNotNil(pb.pasteboardItems?.first?.data(forType: .tiff))
        XCTAssertNotNil(NSImage(pasteboard: pb))
    }
}

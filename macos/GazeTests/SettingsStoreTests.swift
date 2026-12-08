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
        store.settings.hotkeys.captureArea = "Command+Shift+4"
        store.settings.editor.defaultColorHex = "#007AFF"

        let reloaded = SettingsStore(fileURL: tmp)
        XCTAssertTrue(reloaded.settings.resizeRetina1x)
        XCTAssertEqual(reloaded.settings.hotkeys.captureArea, "Command+Shift+4")
        XCTAssertEqual(reloaded.settings.editor.defaultColorHex, "#007AFF")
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

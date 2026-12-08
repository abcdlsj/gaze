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
}

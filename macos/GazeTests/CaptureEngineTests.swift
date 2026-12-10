import CoreGraphics
import XCTest
@testable import Gaze

final class CaptureEngineTests: XCTestCase {
    private let displayFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)

    private func makeEntry(
        id: CGWindowID,
        pid: pid_t = 100,
        owner: String,
        title: String = "Doc",
        layer: Int = 0,
        alpha: Double = 1.0,
        sharingState: Int = 1,
        memoryUsage: Int64 = 4096,
        isOnScreen: Bool = true,
        bounds: CGRect
    ) -> CaptureEngine.RawWindowEntry {
        CaptureEngine.RawWindowEntry(
            windowID: id,
            ownerPID: pid,
            ownerName: owner,
            title: title,
            layer: layer,
            alpha: alpha,
            sharingState: sharingState,
            memoryUsage: memoryUsage,
            isOnScreen: isOnScreen,
            bounds: bounds
        )
    }

    func testPreservesFrontToBackZOrderForOverlappingWindows() {
        let front = makeEntry(
            id: 10,
            pid: 200,
            owner: "Terminal",
            title: "zsh",
            bounds: CGRect(x: 200, y: 200, width: 600, height: 400)
        )
        let back = makeEntry(
            id: 20,
            pid: 300,
            owner: "Safari",
            title: "Docs",
            bounds: CGRect(x: 100, y: 100, width: 1200, height: 800)
        )

        let detected = CaptureEngine.filterAndOrderWindows(
            [front, back],
            displayFrame: displayFrame,
            excludingOwnPID: 999
        )

        XCTAssertEqual(detected.map(\.windowID), [10, 20])
        // A point inside the overlap must hit the frontmost window first.
        let hit = detected.first(where: { $0.localRect.contains(CGPoint(x: 350, y: 350)) })
        XCTAssertEqual(hit?.windowID, 10)
        // A point outside the front window hits the background window.
        let backHit = detected.first(where: { $0.localRect.contains(CGPoint(x: 150, y: 150)) })
        XCTAssertEqual(backHit?.windowID, 20)
    }

    func testFiltersInvisibleSystemAndBackdropWindows() {
        let entries: [CaptureEngine.RawWindowEntry] = [
            // Own process
            makeEntry(id: 1, pid: 999, owner: "Gaze", bounds: CGRect(x: 0, y: 0, width: 500, height: 500)),
            // Invisible alpha
            makeEntry(id: 2, owner: "GhostApp", alpha: 0.0, bounds: CGRect(x: 50, y: 50, width: 400, height: 400)),
            // Backingless memory == 0
            makeEntry(id: 3, owner: "EmptyApp", memoryUsage: 0, bounds: CGRect(x: 50, y: 50, width: 400, height: 400)),
            // Unshared window
            makeEntry(id: 4, owner: "PrivateApp", sharingState: 0, bounds: CGRect(x: 50, y: 50, width: 400, height: 400)),
            // System chrome owner
            makeEntry(id: 5, owner: "Dock", bounds: CGRect(x: 0, y: 900, width: 1512, height: 82)),
            makeEntry(id: 6, owner: "WindowManager", bounds: CGRect(x: 0, y: 0, width: 1512, height: 982)),
            // Finder full-screen desktop backdrop
            makeEntry(id: 7, owner: "Finder", title: "", bounds: CGRect(x: 0, y: 0, width: 1512, height: 982)),
            // Untitled full-screen floating overlay (layer > 0)
            makeEntry(id: 8, owner: "Zoom", title: "", layer: 3, bounds: CGRect(x: 0, y: 0, width: 1512, height: 982)),
            // Real foreground window
            makeEntry(id: 9, owner: "Code", title: "CaptureEngine.swift", bounds: CGRect(x: 100, y: 100, width: 900, height: 700)),
        ]

        let detected = CaptureEngine.filterAndOrderWindows(
            entries,
            displayFrame: displayFrame,
            excludingOwnPID: 999
        )

        XCTAssertEqual(detected.map(\.windowID), [9])
    }

    func testDeduplicatesSameOwnerIdenticalRectPreferringTitledEntry() {
        let untitledWrapper = makeEntry(
            id: 30,
            owner: "Chrome",
            title: "",
            bounds: CGRect(x: 100, y: 100, width: 1000, height: 700)
        )
        let titledWindow = makeEntry(
            id: 31,
            owner: "Chrome",
            title: "GitHub",
            bounds: CGRect(x: 100, y: 100, width: 1000, height: 700)
        )
        let behindWindow = makeEntry(
            id: 32,
            owner: "Notes",
            title: "Scratch",
            bounds: CGRect(x: 100, y: 100, width: 1000, height: 700)
        )

        let detected = CaptureEngine.filterAndOrderWindows(
            [untitledWrapper, titledWindow, behindWindow],
            displayFrame: displayFrame,
            excludingOwnPID: 999
        )

        XCTAssertEqual(detected.count, 2)
        XCTAssertEqual(detected[0].windowID, 31)
        XCTAssertEqual(detected[0].title, "GitHub")
        XCTAssertEqual(detected[1].windowID, 32)
    }

    func testAllowsOwnSettingsWindowWhileExcludingCaptureChromeByWindowID() {
        let gazeOverlay = makeEntry(
            id: 40,
            pid: 999,
            owner: "Gaze",
            title: "",
            layer: 1000,
            bounds: CGRect(x: 0, y: 0, width: 1512, height: 982)
        )
        let gazeHUD = makeEntry(
            id: 41,
            pid: 999,
            owner: "Gaze",
            title: "",
            layer: 25,
            bounds: CGRect(x: 650, y: 840, width: 200, height: 40)
        )
        let gazeSettings = makeEntry(
            id: 42,
            pid: 999,
            owner: "Gaze",
            title: "Settings",
            layer: 0,
            bounds: CGRect(x: 420, y: 200, width: 540, height: 480)
        )
        let safariWindow = makeEntry(
            id: 43,
            pid: 300,
            owner: "Safari",
            title: "Docs",
            layer: 0,
            bounds: CGRect(x: 100, y: 100, width: 1000, height: 700)
        )

        let detected = CaptureEngine.filterAndOrderWindows(
            [gazeOverlay, gazeHUD, gazeSettings, safariWindow],
            displayFrame: displayFrame,
            excludingWindowIDs: [40, 41]
        )

        XCTAssertEqual(detected.map(\.windowID), [42, 43])
        XCTAssertEqual(detected[0].ownerName, "Gaze")
        XCTAssertEqual(detected[0].title, "Settings")
    }

    func testDetectsMenubarPopoversWhileFilteringMenuBarStrip() {
        let statusIcon = makeEntry(
            id: 50,
            pid: 400,
            owner: "Control Center",
            title: "WiFi",
            layer: 25,
            bounds: CGRect(x: 1320, y: 0, width: 34, height: 37)
        )
        let thirdPartyStatusIcon = makeEntry(
            id: 51,
            pid: 401,
            owner: "Gauge",
            title: "",
            layer: 25,
            bounds: CGRect(x: 1200, y: 0, width: 48, height: 37)
        )
        let gaugePopover = makeEntry(
            id: 52,
            pid: 401,
            owner: "Gauge",
            title: "",
            layer: 25,
            bounds: CGRect(x: 1080, y: 38, width: 372, height: 520)
        )
        let controlCenterPopover = makeEntry(
            id: 53,
            pid: 400,
            owner: "Control Center",
            title: "Control Center",
            layer: 101,
            bounds: CGRect(x: 1140, y: 38, width: 340, height: 420)
        )
        let normalWindow = makeEntry(
            id: 54,
            pid: 500,
            owner: "Terminal",
            title: "zsh",
            layer: 0,
            bounds: CGRect(x: 100, y: 100, width: 800, height: 600)
        )

        let detected = CaptureEngine.filterAndOrderWindows(
            [statusIcon, thirdPartyStatusIcon, gaugePopover, controlCenterPopover, normalWindow],
            displayFrame: displayFrame
        )

        XCTAssertEqual(detected.map(\.windowID), [52, 53, 54])
    }

    func testValidWindowIDRejectsNonPositiveAndOutOfRangeValues() {
        XCTAssertNil(AppController.validWindowID(from: 0))
        XCTAssertNil(AppController.validWindowID(from: -1))
        XCTAssertNil(AppController.validWindowID(from: Int.min))
        XCTAssertNil(AppController.validWindowID(from: Int.max))
        XCTAssertNil(AppController.validWindowID(from: Int(UInt32.max) + 1))
        XCTAssertEqual(AppController.validWindowID(from: 1), 1)
        XCTAssertEqual(AppController.validWindowID(from: Int(UInt32.max)), UInt32.max)
    }
}

@MainActor
final class OverlayEscapeTests: XCTestCase {
    private func makeSnapshot() throws -> DisplaySnapshot {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 200,
            height: 120,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
        ), let image = ctx.makeImage() else {
            throw XCTSkip("Unable to create test CGImage")
        }
        return DisplaySnapshot(
            displayID: CGMainDisplayID(),
            screenFrame: CGRect(x: 0, y: 0, width: 200, height: 120),
            backingScale: 1.0,
            image: image,
            windows: []
        )
    }

    func testHotkeyManagerEscapeInterceptLifecycle() {
        let manager = HotkeyManager()
        XCTAssertFalse(manager.isEscapeInterceptActive)

        manager.setEscapeInterceptEnabled(true)
        XCTAssertTrue(manager.isEscapeInterceptActive)

        // Idempotent repeat enable
        manager.setEscapeInterceptEnabled(true)
        XCTAssertTrue(manager.isEscapeInterceptActive)

        manager.setEscapeInterceptEnabled(false)
        XCTAssertFalse(manager.isEscapeInterceptActive)

        // Idempotent repeat disable
        manager.setEscapeInterceptEnabled(false)
        XCTAssertFalse(manager.isEscapeInterceptActive)
    }

    func testOverlayPanelCancelOperationAndEscapeFireOnce() throws {
        let snapshot = try makeSnapshot()
        var cancelCount = 0
        let panel = OverlayPanel(
            snapshot: snapshot,
            settings: AppSettings(),
            initialSelection: CGRect(x: 20, y: 20, width: 100, height: 60)
        ) { action in
            if case .cancel = action {
                cancelCount += 1
            }
        }

        panel.cancelOperation(nil)
        panel.handleEscapeKey()
        panel.dismiss()

        XCTAssertEqual(cancelCount, 1)
    }
}

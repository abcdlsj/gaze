import AppKit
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

@MainActor
final class OverlayPointerTests: XCTestCase {
    private let selection = CGRect(x: 100, y: 70, width: 680, height: 300)

    private func panel(
        windows: [DetectedWindow] = [],
        selection: CGRect? = nil,
        completion: @escaping (OverlayAction) -> Void = { _ in }
    ) throws -> OverlayPanel {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 920, height: 560, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(red: 0.16, green: 0.22, blue: 0.30, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 920, height: 560))
        let snapshot = DisplaySnapshot(
            displayID: CGMainDisplayID(),
            screenFrame: CGRect(x: -940, y: 90, width: 920, height: 560),
            backingScale: 1,
            image: try XCTUnwrap(context.makeImage()),
            windows: windows
        )
        let overlay = OverlayPanel(snapshot: snapshot, settings: AppSettings(), initialSelection: selection, onComplete: completion)
        // AppKit discards events for ordered-out windows. Keep this test surface invisible.
        overlay.alphaValue = 0
        overlay.level = .normal
        overlay.orderFrontRegardless()
        return overlay
    }

    // Dispatch through the real NSPanel so the toolbar must pass AppKit hit testing.
    private func send(_ type: NSEvent.EventType, at point: CGPoint, to panel: OverlayPanel) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: panel.canvasView.convert(point, to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1
        ))
        panel.sendEvent(event)
    }

    private func button(_ icon: KubaiIconName, in panel: OverlayPanel) throws -> KubaiToolbarButton {
        let toolbar = try XCTUnwrap(panel.canvasView.subviews.compactMap { $0 as? InplaceToolbarView }.first)
        XCTAssertFalse(toolbar.isHidden)
        return try XCTUnwrap(toolbar.subviews.compactMap { $0 as? KubaiToolbarButton }.first { $0.iconName == icon })
    }

    private func click(_ icon: KubaiIconName, in panel: OverlayPanel) throws {
        let target = try button(icon, in: panel)
        let center = target.convert(CGPoint(x: target.bounds.midX, y: target.bounds.midY), to: panel.canvasView)
        try send(.leftMouseDown, at: center, to: panel)
        try send(.leftMouseUp, at: center, to: panel)
    }

    func testFirstClickWhenParentAppIsInactive() throws {
        let overlay = try panel(selection: selection)
        defer { overlay.dismiss() }
        XCTAssertTrue(overlay.canvasView.acceptsFirstMouse(for: nil))
        XCTAssertTrue(try button(.rect, in: overlay).acceptsFirstMouse(for: nil))
        XCTAssertTrue(try button(.line, in: overlay).acceptsFirstMouse(for: nil))
        XCTAssertFalse(overlay.isMovable)
    }

    func testSelectionUsesReleasePointWithoutIntermediateDrag() throws {
        var result: CGSize?
        let overlay = try panel { if case .copy(_, let size) = $0 { result = size } }
        defer { overlay.dismiss() }
        try send(.leftMouseDown, at: selection.origin, to: overlay)
        try send(.leftMouseUp, at: CGPoint(x: selection.maxX, y: selection.maxY), to: overlay)
        try click(.check, in: overlay)
        XCTAssertEqual(result, selection.size)
    }

    func testWindowSnapUsesClickLocationEvenIfHoverWasStale() throws {
        let other = CGRect(x: 2, y: 8, width: 600, height: 40)
        let windows = [other, selection].enumerated().map { index, rect in
            DetectedWindow(windowID: CGWindowID(index + 1), ownerName: "App", title: "", localRect: rect)
        }
        var result: CGSize?
        let overlay = try panel(windows: windows) { if case .copy(_, let size) = $0 { result = size } }
        defer { overlay.dismiss() }
        try send(.mouseMoved, at: CGPoint(x: 88, y: 30), to: overlay)
        try send(.leftMouseDown, at: CGPoint(x: 320, y: 128), to: overlay)
        try send(.leftMouseUp, at: CGPoint(x: 320, y: 128), to: overlay)
        try click(.check, in: overlay)
        XCTAssertEqual(result, selection.size)
    }

    func testFirstRectangleAndLineSurviveAnImmediateRelease() throws {
        var image: CGImage?
        let overlay = try panel(selection: selection) { if case .copy(let result, _) = $0 { image = result } }
        defer { overlay.dismiss() }
        try click(.rect, in: overlay)
        XCTAssertTrue(try button(.rect, in: overlay).isActive)
        try send(.leftMouseDown, at: CGPoint(x: 150, y: 120), to: overlay)
        try send(.leftMouseUp, at: CGPoint(x: 460, y: 290), to: overlay)
        XCTAssertTrue(try button(.undo, in: overlay).isEnabled)
        try click(.line, in: overlay)
        XCTAssertTrue(try button(.line, in: overlay).isActive)
        try send(.leftMouseDown, at: CGPoint(x: 510, y: 150), to: overlay)
        try send(.leftMouseDragged, at: CGPoint(x: 512, y: 150), to: overlay)
        try send(.leftMouseUp, at: CGPoint(x: 720, y: 150), to: overlay)
        try click(.check, in: overlay)
        let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(image))
        XCTAssertGreaterThan(try XCTUnwrap(bitmap.colorAt(x: 200, y: 50)).redComponent, 0.7)
        XCTAssertGreaterThan(try XCTUnwrap(bitmap.colorAt(x: 590, y: 80)).redComponent, 0.7)
        XCTAssertLessThan(try XCTUnwrap(bitmap.colorAt(x: 200, y: 100)).redComponent, 0.4)
    }

    func testOptionsBarAndRepeatedOverlaySessionsAcceptFirstClick() throws {
        for _ in 0..<2 {
            var changedColor: String?
            let overlay = try panel(selection: selection)
            defer { overlay.dismiss() }
            overlay.canvasView.onEditorDefaultsChanged = { defaults in
                changedColor = defaults.defaultColorHex
            }
            try click(.rect, in: overlay)
            let optionsBar = try XCTUnwrap(overlay.canvasView.subviews.compactMap { $0 as? ToolOptionsBarView }.first)
            XCTAssertFalse(optionsBar.isHidden)
            XCTAssertTrue(optionsBar.acceptsFirstMouse(for: nil))
            let swatches = optionsBar.subviews.filter { $0.toolTip != nil }
            XCTAssertFalse(swatches.isEmpty)
            for swatch in swatches {
                XCTAssertTrue(swatch.acceptsFirstMouse(for: nil))
            }
            let targetSwatch = try XCTUnwrap(swatches.last)
            let center = targetSwatch.convert(CGPoint(x: targetSwatch.bounds.midX, y: targetSwatch.bounds.midY), to: overlay.canvasView)
            try send(.leftMouseDown, at: center, to: overlay)
            try send(.leftMouseUp, at: center, to: overlay)
            XCTAssertNotNil(changedColor)
        }
    }
}

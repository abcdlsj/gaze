import AppKit
import SwiftUI
import XCTest
@testable import Gaze

final class VisualSnapshotTests: XCTestCase {
    @MainActor
    func testRenderInplaceToolbarAndAnnotationsSnapshot() throws {
        let width: CGFloat = 920
        let height: CGFloat = 560
        let scale: CGFloat = 2.0

        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.wantsLayer = true

        // Draw a rich mock macOS desktop + selection + live annotations into a flipped NSView
        let mockBackdrop = MockInplaceSceneView(frame: container.bounds)
        container.addSubview(mockBackdrop)

        let toolbar = InplaceToolbarView()
        toolbar.sync(activeTool: .arrow, canUndo: true, canRedo: false)

        let options = ToolOptionsBarView()
        options.configure(
            tool: .arrow,
            colorHex: "#EF4444",
            strokeWidth: 3,
            filled: false,
            penStyle: .pen,
            blurStyle: .mosaic,
            blurStrength: 12,
            fontSize: 16
        )

        let selectionTopLeft = CGRect(x: 110, y: 76, width: 700, height: 340)
        let placement = InplaceToolbarLayout.compute(
            selectionRect: selectionTopLeft,
            canvasBounds: CGRect(x: 0, y: 0, width: width, height: height),
            toolbarSize: toolbar.frame.size,
            optionsSize: options.frame.size
        )

        // Convert Y-down placement into container's Y-up coordinates
        toolbar.frame = CGRect(
            x: placement.toolbarFrame.minX,
            y: height - placement.toolbarFrame.maxY,
            width: placement.toolbarFrame.width,
            height: placement.toolbarFrame.height
        )
        container.addSubview(toolbar)

        if let opt = placement.optionsFrame {
            options.frame = CGRect(
                x: opt.minX,
                y: height - opt.maxY,
                width: opt.width,
                height: opt.height
            )
            container.addSubview(options)
        }

        let win = NSWindow(
            contentRect: container.bounds,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.contentView = container
        win.appearance = NSAppearance(named: .aqua)
        container.layoutSubtreeIfNeeded()

        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(width * scale),
            pixelsHigh: Int(height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = NSSize(width: width, height: height)
        container.cacheDisplay(in: container.bounds, to: rep)

        let pngData = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let outURL = URL(fileURLWithPath: "/tmp/gaze-inplace-preview.png")
        try pngData.write(to: outURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outURL.path))
    }

    @MainActor
    func testRenderPreferencesWindowSnapshots() throws {
        let store = SettingsStore()
        let cases: [(PrefTab, NSAppearance.Name, String)] = [
            (.general, .aqua, "/tmp/gaze-prefs-general.png"),
            (.hotkeys, .aqua, "/tmp/gaze-prefs-hotkeys.png"),
            (.permissions, .aqua, "/tmp/gaze-prefs-permissions.png"),
            (.about, .aqua, "/tmp/gaze-prefs-about.png"),
            (.general, .darkAqua, "/tmp/gaze-prefs-general-dark.png"),
            (.hotkeys, .darkAqua, "/tmp/gaze-prefs-hotkeys-dark.png"),
            (.permissions, .darkAqua, "/tmp/gaze-prefs-permissions-dark.png"),
            (.about, .darkAqua, "/tmp/gaze-prefs-about-dark.png"),
        ]
        for (tab, appearanceName, filename) in cases {
            let root = PreferencesRootView(store: store, initialTab: tab)
            let hosting = NSHostingController(rootView: root)
            hosting.safeAreaRegions = []
            let size = NSSize(width: PreferencesWindowController.windowWidth, height: tab.preferredHeight)
            let win = NSWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            win.titleVisibility = .hidden
            win.titlebarAppearsTransparent = true
            win.contentViewController = hosting
            win.setContentSize(size)
            win.appearance = NSAppearance(named: appearanceName)
            win.contentView?.layoutSubtreeIfNeeded()

            let view = try XCTUnwrap(win.contentView)
            let scale: CGFloat = 2.0
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(view.bounds.width * scale),
                pixelsHigh: Int(view.bounds.height * scale),
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )!
            rep.size = view.bounds.size
            view.cacheDisplay(in: view.bounds, to: rep)

            let pngData = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            let outURL = URL(fileURLWithPath: filename)
            try pngData.write(to: outURL)
            XCTAssertTrue(FileManager.default.fileExists(atPath: outURL.path))
        }
    }
}

private final class MockInplaceSceneView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Soft macOS wallpaper gradient
        let colors = [
            NSColor(srgbRed: 0.14, green: 0.18, blue: 0.28, alpha: 1).cgColor,
            NSColor(srgbRed: 0.22, green: 0.26, blue: 0.39, alpha: 1).cgColor,
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: bounds.width, y: bounds.height), options: [])
        }

        // Mock app window inside the selection
        let selection = CGRect(x: 110, y: 76, width: 700, height: 340)
        ctx.setFillColor(NSColor(srgbRed: 0.97, green: 0.975, blue: 0.985, alpha: 1).cgColor)
        ctx.addPath(CGPath(roundedRect: selection, cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.fillPath()

        // Dim scrim outside selection
        ctx.saveGState()
        ctx.beginPath()
        ctx.addRect(bounds)
        ctx.addRect(selection)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.42).cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()

        // Mock window header & code cards
        ctx.setFillColor(NSColor(srgbRed: 0.92, green: 0.93, blue: 0.95, alpha: 1).cgColor)
        ctx.fill(CGRect(x: selection.minX, y: selection.minY, width: selection.width, height: 36))
        for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            ctx.setFillColor(c.cgColor)
            ctx.fillEllipse(in: CGRect(x: selection.minX + 14 + CGFloat(i) * 18, y: selection.minY + 12, width: 11, height: 11))
        }
        ctx.setFillColor(NSColor(srgbRed: 0.89, green: 0.91, blue: 0.95, alpha: 1).cgColor)
        ctx.addPath(CGPath(roundedRect: CGRect(x: selection.minX + 24, y: selection.minY + 56, width: 280, height: 110), cornerWidth: 8, cornerHeight: 8, transform: nil))
        ctx.fillPath()
        ctx.addPath(CGPath(roundedRect: CGRect(x: selection.minX + 330, y: selection.minY + 56, width: 340, height: 220), cornerWidth: 8, cornerHeight: 8, transform: nil))
        ctx.fillPath()

        // Render real annotations using AnnotationRenderer
        let sampleAnnotations: [Annotation] = [
            Annotation(kind: .rect, start: CGPoint(x: 24, y: 56), end: CGPoint(x: 304, y: 166), colorHex: "#EF4444", strokeWidth: 3),
            Annotation(kind: .arrow, start: CGPoint(x: 220, y: 230), end: CGPoint(x: 360, y: 150), colorHex: "#007AFF", strokeWidth: 3.5),
            Annotation(kind: .counter, start: CGPoint(x: 24, y: 56), colorHex: "#EF4444", stepNumber: 1),
            Annotation(kind: .counter, start: CGPoint(x: 365, y: 145), colorHex: "#007AFF", stepNumber: 2),
            Annotation(kind: .text, start: CGPoint(x: 42, y: 218), text: "Native ScreenCaptureKit + Kubai Icons", colorHex: "#18181B", fontSize: 16),
            Annotation(kind: .blur, start: CGPoint(x: 356, y: 210), end: CGPoint(x: 560, y: 254), blurStyle: .blackout),
        ]

        ctx.saveGState()
        ctx.clip(to: selection)
        ctx.translateBy(x: selection.minX, y: selection.minY)
        AnnotationRenderer.drawAnnotations(
            sampleAnnotations,
            in: ctx,
            sourceImage: nil,
            cropSizePoints: selection.size,
            backingScale: 2.0
        )
        ctx.restoreGState()

        // Selection border + optical corner ticks + obsidian dimension pill
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.32).cgColor)
        ctx.setLineWidth(2.5)
        ctx.stroke(selection)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.96).cgColor)
        ctx.setLineWidth(1.25)
        ctx.stroke(selection)

        let badgeText = "1400 × 680"
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: GazeTheme.hudPillTextNS]
        let sz = (badgeText as NSString).size(withAttributes: attrs)
        let pill = CGRect(x: selection.minX, y: selection.minY - 30, width: sz.width + 16, height: 22)
        ctx.addPath(CGPath(roundedRect: pill, cornerWidth: 6.5, cornerHeight: 6.5, transform: nil))
        ctx.setFillColor(GazeTheme.hudPillBgNS.cgColor)
        ctx.fillPath()
        ctx.addPath(CGPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 6, cornerHeight: 6, transform: nil))
        ctx.setStrokeColor(GazeTheme.hudPillBorderNS.cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()
        (badgeText as NSString).draw(at: CGPoint(x: pill.minX + 8, y: pill.minY + (pill.height - sz.height) * 0.5), withAttributes: attrs)
    }
}

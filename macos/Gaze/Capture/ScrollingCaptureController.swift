import AppKit
import CoreGraphics
import ScreenCaptureKit
import SwiftUI

/// Drives an interactive scrolling screenshot session on a user-selected screen region.
///
/// - Highlights the target region with a click-through border frame.
/// - Shows a compact floating control pill with live height readout & Stop button.
/// - Dispatches synthetic scroll-down events if Accessibility is granted, and also supports
///   manual user scrolling when Accessibility is not granted.
/// - Stitches frames via `ImageStitcher` until end-of-scroll, `maxHeight`, or user stop.
@MainActor
final class ScrollingCaptureController {
    private let displayID: CGDirectDisplayID
    private let screenFrame: CGRect
    private let backingScale: CGFloat
    /// Region in display-local top-left (Y-down) point coordinates.
    private let regionLocal: CGRect
    private let maxHeightPixels: Int
    private let speed: Double
    private let onFinish: (CGImage?) -> Void

    private var borderPanel: NSPanel?
    private var hudPanel: NSPanel?
    private var hudModel = ScrollingHUDModel()
    private var captureTask: Task<Void, Never>?
    private var isStopped = false
    private var accumulatedImage: CGImage?

    init(
        displayID: CGDirectDisplayID,
        screenFrame: CGRect,
        backingScale: CGFloat,
        regionLocal: CGRect,
        maxHeightPixels: Int,
        speed: Double,
        onFinish: @escaping (CGImage?) -> Void
    ) {
        self.displayID = displayID
        self.screenFrame = screenFrame
        self.backingScale = backingScale
        self.regionLocal = regionLocal
        self.maxHeightPixels = max(2_000, maxHeightPixels)
        self.speed = max(0.0, min(1.0, speed))
        self.onFinish = onFinish
    }

    func start() {
        showIndicators()
        hudModel.hasAccessibility = PermissionsManager.hasAccessibility

        captureTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runLoop()
        }
    }

    func stop(discard: Bool = false) {
        guard !isStopped else { return }
        isStopped = true
        captureTask?.cancel()
        captureTask = nil
        dismissIndicators()
        onFinish(discard ? nil : accumulatedImage)
    }

    private func runLoop() async {
        // Brief settle delay so the selection overlay is completely gone before frame 0
        try? await Task.sleep(nanoseconds: 140_000_000)
        guard !isStopped, !Task.isCancelled else { return }

        guard let first = try? await captureRegionFrame() else {
            stop(discard: true)
            return
        }
        accumulatedImage = first
        hudModel.pixelHeight = first.height
        hudModel.frameCount = 1

        // Map speed (0.0 slow .. 1.0 fast) to delay & scroll delta
        let intervalMs = UInt64(420.0 - speed * 230.0) // 420ms (slow) .. 190ms (fast)
        let scrollDeltaPixels = Int32(round(min(regionLocal.height * 0.55, 220 + speed * 260)))

        var idleStreak = 0
        let maxIdleBeforeAutoStop = PermissionsManager.hasAccessibility ? 2 : 12

        // Move cursor to center of region so scroll wheel events target the right scroll view
        let regionCenterGlobal = globalQuartzCenterOfRegion()
        if PermissionsManager.hasAccessibility {
            CGWarpMouseCursorPosition(regionCenterGlobal)
        }

        while !isStopped && !Task.isCancelled {
            if PermissionsManager.hasAccessibility {
                postScrollWheel(deltaPixels: -scrollDeltaPixels, at: regionCenterGlobal)
            }

            try? await Task.sleep(nanoseconds: intervalMs * 1_000_000)
            guard !isStopped, !Task.isCancelled else { break }

            guard let nextFrame = try? await captureRegionFrame(),
                  let current = accumulatedImage
            else {
                break
            }

            let result = ImageStitcher.stitch(
                accumulated: current,
                nextFrame: nextFrame,
                maxHeight: maxHeightPixels
            )

            switch result {
            case .stitched(let combined, _):
                accumulatedImage = combined
                hudModel.pixelHeight = combined.height
                hudModel.frameCount += 1
                idleStreak = 0

            case .maxHeightReached(let finalImage):
                accumulatedImage = finalImage
                hudModel.pixelHeight = finalImage.height
                stop(discard: false)
                return

            case .noMovement:
                idleStreak += 1
                if idleStreak >= maxIdleBeforeAutoStop {
                    stop(discard: false)
                    return
                }
            }
        }
    }

    private func captureRegionFrame() async throws -> CGImage {
        let snapshot = try await CaptureEngine.captureRegion(
            displayID: displayID,
            screenFrame: screenFrame,
            backingScale: backingScale,
            localRect: regionLocal
        )
        return snapshot
    }

    private func globalQuartzCenterOfRegion() -> CGPoint {
        // NSScreen coordinates have origin at bottom-left of primary screen.
        // Quartz global coordinates have origin at top-left of primary screen.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screenFrame.height
        let screenTopQuartz = primaryHeight - (screenFrame.origin.y + screenFrame.height)
        return CGPoint(
            x: screenFrame.origin.x + regionLocal.midX,
            y: screenTopQuartz + regionLocal.midY
        )
    }

    private func postScrollWheel(deltaPixels: Int32, at point: CGPoint) {
        guard let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: deltaPixels,
            wheel2: 0,
            wheel3: 0
        ) else {
            return
        }
        event.location = point
        event.post(tap: .cghidEventTap)
    }

    // MARK: - Border & Floating Control HUD

    private func showIndicators() {
        let regionCocoa = NSRect(
            x: screenFrame.origin.x + regionLocal.minX,
            y: screenFrame.origin.y + (screenFrame.height - regionLocal.maxY),
            width: regionLocal.width,
            height: regionLocal.height
        )

        // Click-through border panel around the scrolling region
        let border = NSPanel(
            contentRect: regionCocoa.insetBy(dx: -3, dy: -3),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        border.level = .floating
        border.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        border.isOpaque = false
        border.backgroundColor = .clear
        border.hasShadow = false
        border.ignoresMouseEvents = true
        border.contentView = ScrollingBorderView(frame: NSRect(origin: .zero, size: border.frame.size))
        border.orderFrontRegardless()
        borderPanel = border

        // Interactive floating HUD pill
        let hudView = ScrollingHUDView(
            model: hudModel,
            onStop: { [weak self] in self?.stop(discard: false) },
            onCancel: { [weak self] in self?.stop(discard: true) }
        )
        let hosting = NSHostingController(rootView: hudView)
        let hudSize = NSSize(width: 320, height: 44)
        let hudY = max(screenFrame.minY + 24, regionCocoa.minY - hudSize.height - 14)
        let hudX = max(
            screenFrame.minX + 16,
            min(screenFrame.maxX - hudSize.width - 16, regionCocoa.midX - hudSize.width * 0.5)
        )
        let hud = NSPanel(
            contentRect: NSRect(x: round(hudX), y: round(hudY), width: hudSize.width, height: hudSize.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hud.level = .statusBar
        hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hud.isOpaque = false
        hud.backgroundColor = .clear
        hud.hasShadow = true
        hud.contentViewController = hosting
        hud.orderFrontRegardless()
        hudPanel = hud
    }

    private func dismissIndicators() {
        borderPanel?.orderOut(nil)
        borderPanel = nil
        hudPanel?.orderOut(nil)
        hudPanel = nil
    }
}

@MainActor
private final class ScrollingHUDModel: ObservableObject {
    @Published var pixelHeight: Int = 0
    @Published var frameCount: Int = 0
    @Published var hasAccessibility: Bool = true
}

private struct ScrollingHUDView: View {
    @ObservedObject var model: ScrollingHUDModel
    let onStop: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color(nsColor: GazeTheme.accentNS))
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 1) {
                Text("Scrolling · \(model.pixelHeight.formatted()) px")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.95))
                if !model.hasAccessibility {
                    Text("Scroll manually · Esc to finish")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.white.opacity(0.65))
                }
            }

            Spacer(minLength: 4)

            Button("Finish") {
                onStop()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color(nsColor: GazeTheme.accentNS)))

            Button {
                onCancel()
            } label: {
                KubaiIconView(name: .close, size: 13, strokeWidth: 2.0)
                    .foregroundStyle(Color.white.opacity(0.75))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Cancel (Esc)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Capsule(style: .continuous)
                .fill(Color(nsColor: GazeTheme.hudPillBgNS))
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(Color(nsColor: GazeTheme.hudPillBorderNS), lineWidth: 0.75)
        )
    }
}

private final class ScrollingBorderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let inset = bounds.insetBy(dx: 1.5, dy: 1.5)
        ctx.setStrokeColor(GazeTheme.accentNS.cgColor)
        ctx.setLineWidth(2.5)
        ctx.setLineDash(phase: 0, lengths: [6, 4])
        ctx.stroke(inset)
    }
}

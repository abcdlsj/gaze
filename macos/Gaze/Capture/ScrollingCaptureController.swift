import AppKit
import CoreGraphics
import ScreenCaptureKit
import SwiftUI

/// Drives an interactive scrolling screenshot session on a user-selected screen region.
///
/// - Highlights the target region with a subtle click-through dashed frame (clamped on screen).
/// - Shows a compact floating control pill with live pixel height & Finish / Cancel actions.
/// - Dispatches smooth stepped scroll-down events if Accessibility is granted (with automatic
///   `.line` unit fallback for apps that ignore `.pixel` wheel events), and also supports manual
///   scrolling when Accessibility is not granted.
/// - Stitches frames off the main thread via `ScrollingStitcher` until end-of-scroll, `maxHeight`,
///   or user stop (`Finish` button or `Esc`).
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
    private var stitcher: ScrollingStitcher?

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
        hudModel.hasAccessibility = PermissionsManager.hasAccessibility
        showIndicators()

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

        if discard {
            stitcher = nil
            onFinish(nil)
            return
        }

        guard let activeStitcher = stitcher else {
            onFinish(nil)
            return
        }
        stitcher = nil
        let finishHandler = onFinish
        Task { @MainActor in
            let finalImage = await Task.detached(priority: .userInitiated) {
                activeStitcher.finalize()
            }.value
            finishHandler(finalImage)
        }
    }

    private func runLoop() async {
        // Brief settle delay so the selection overlay is completely gone before frame 0
        try? await Task.sleep(nanoseconds: 140_000_000)
        guard !isStopped, !Task.isCancelled else { return }

        guard let first = try? await captureRegionFrame(),
              let newStitcher = ScrollingStitcher(firstFrame: first, maxHeight: maxHeightPixels)
        else {
            stop(discard: true)
            return
        }

        stitcher = newStitcher
        hudModel.pixelHeight = newStitcher.currentHeight
        hudModel.frameCount = 1

        let hasAccessibility = PermissionsManager.hasAccessibility
        // Map speed (0.0 slow .. 1.0 fast) to settle wait & per-iteration scroll distance (in points)
        let settleMs = UInt64(340.0 - speed * 170.0) // 340ms (slow) .. 170ms (fast)
        let totalScrollPoints = Int32(round(min(regionLocal.height * 0.42, 180 + speed * 200)))

        var useLineFallback = false
        var triedLineFallback = false
        var idleStreak = 0
        let maxIdleBeforeAutoStop = hasAccessibility ? 3 : 14

        // Position cursor at center of region so scroll wheel events target the right scroll view
        let regionCenterGlobal = globalQuartzCenterOfRegion()
        if hasAccessibility {
            moveCursorToRegionCenter(regionCenterGlobal)
            try? await Task.sleep(nanoseconds: 40_000_000)
            guard !isStopped, !Task.isCancelled else { return }
        }

        while !isStopped && !Task.isCancelled {
            if hasAccessibility {
                await dispatchSmoothScroll(
                    totalPoints: totalScrollPoints,
                    useLineMode: useLineFallback,
                    at: regionCenterGlobal
                )
            }

            try? await Task.sleep(nanoseconds: settleMs * 1_000_000)
            guard !isStopped, !Task.isCancelled else { break }

            guard let nextFrame = try? await captureRegionFrame(),
                  let activeStitcher = stitcher
            else {
                break
            }

            let outcome = await Task.detached(priority: .userInitiated) {
                activeStitcher.pushFrame(nextFrame)
            }.value

            guard !isStopped, !Task.isCancelled else { break }

            switch outcome {
            case .appended(_, let totalHeight):
                hudModel.pixelHeight = totalHeight
                hudModel.frameCount = activeStitcher.totalFrames
                idleStreak = 0

            case .maxHeightReached(let totalHeight):
                hudModel.pixelHeight = totalHeight
                stop(discard: false)
                return

            case .noMovement:
                // If pixel-mode scrolling produced zero movement on the very first attempt,
                // retry with `.line` wheel units (some apps ignore continuous pixel events).
                if hasAccessibility && !useLineFallback && !triedLineFallback && activeStitcher.totalFrames == 1 {
                    useLineFallback = true
                    triedLineFallback = true
                    continue
                }
                idleStreak += 1
                if idleStreak >= maxIdleBeforeAutoStop {
                    stop(discard: false)
                    return
                }
            }
        }
    }

    private func captureRegionFrame() async throws -> CGImage {
        try await CaptureEngine.captureRegion(
            displayID: displayID,
            screenFrame: screenFrame,
            backingScale: backingScale,
            localRect: regionLocal
        )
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

    private func moveCursorToRegionCenter(_ point: CGPoint) {
        if let source = CGEventSource(stateID: .combinedSessionState),
           let move = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
        {
            move.flags = []
            move.post(tap: .cghidEventTap)
        }
        CGWarpMouseCursorPosition(point)
        // Re-associate immediately so macOS does not suppress subsequent wheel events for 250ms.
        CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
    }

    private func dispatchSmoothScroll(totalPoints: Int32, useLineMode: Bool, at point: CGPoint) async {
        let source = CGEventSource(stateID: .combinedSessionState)
        if useLineMode {
            let lineSteps = 3
            for _ in 0..<lineSteps {
                guard !isStopped, !Task.isCancelled else { return }
                if let event = CGEvent(
                    scrollWheelEvent2Source: source,
                    units: .line,
                    wheelCount: 1,
                    wheel1: -3,
                    wheel2: 0,
                    wheel3: 0
                ) {
                    event.location = point
                    event.post(tap: .cghidEventTap)
                }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            return
        }

        let steps = 8
        let perStep = max(Int32(12), totalPoints / Int32(steps))
        for _ in 0..<steps {
            guard !isStopped, !Task.isCancelled else { return }
            if let event = CGEvent(
                scrollWheelEvent2Source: source,
                units: .pixel,
                wheelCount: 1,
                wheel1: -perStep,
                wheel2: 0,
                wheel3: 0
            ) {
                event.location = point
                event.post(tap: .cghidEventTap)
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // MARK: - Border & Floating Control HUD

    private func showIndicators() {
        let regionCocoa = NSRect(
            x: screenFrame.origin.x + regionLocal.minX,
            y: screenFrame.origin.y + (screenFrame.height - regionLocal.maxY),
            width: regionLocal.width,
            height: regionLocal.height
        )

        // Clamp the dashed border inside screenFrame so maximized/fullscreen captures
        // never push the border off-screen or leave clipped strips at the edges.
        let desiredBorder = regionCocoa.insetBy(dx: -2, dy: -2)
        let clampedBorder = desiredBorder.intersection(screenFrame.insetBy(dx: 1, dy: 1))
        let borderFrame = clampedBorder.isNull ? regionCocoa : clampedBorder

        let border = NSPanel(
            contentRect: borderFrame,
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
        border.hidesOnDeactivate = false
        border.isReleasedWhenClosed = false
        border.contentView = ScrollingBorderView(frame: NSRect(origin: .zero, size: borderFrame.size))
        border.orderFrontRegardless()
        borderPanel = border

        // Interactive floating HUD pill
        let hudView = ScrollingHUDView(
            model: hudModel,
            onStop: { [weak self] in self?.stop(discard: false) },
            onCancel: { [weak self] in self?.stop(discard: true) }
        )
        let hosting = NSHostingController(rootView: hudView)
        hosting.view.layoutSubtreeIfNeeded()
        let fitting = hosting.view.fittingSize
        let hudSize = NSSize(
            width: max(240, ceil(fitting.width) + 2),
            height: max(38, ceil(fitting.height) + 2)
        )
        let hudY = max(screenFrame.minY + 28, regionCocoa.minY - hudSize.height - 14)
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
        hud.hidesOnDeactivate = false
        hud.isReleasedWhenClosed = false
        hud.contentViewController = hosting
        hud.setFrame(NSRect(x: round(hudX), y: round(hudY), width: hudSize.width, height: hudSize.height), display: true)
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
            KubaiIconView(name: .scroll, size: 14, strokeWidth: 1.9)
                .foregroundStyle(Color.white.opacity(0.88))

            VStack(alignment: .leading, spacing: 1) {
                Text("Scrolling · \(model.pixelHeight.formatted()) px")
                    .font(GazeTheme.font(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.95))
                    .lineLimit(1)
                if !model.hasAccessibility {
                    Text("Scroll manually · Esc to finish")
                        .font(GazeTheme.font(size: 10.5, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.65))
                        .lineLimit(1)
                }
            }

            Button("Finish") {
                onStop()
            }
            .buttonStyle(.plain)
            .font(GazeTheme.font(size: 11.5, weight: .semibold))
            .foregroundStyle(Color(nsColor: GazeTheme.srgbExport(24, 24, 27)))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(0.92)))

            Button {
                onCancel()
            } label: {
                KubaiIconView(name: .close, size: 12.5, strokeWidth: 2.0)
                    .foregroundStyle(Color.white.opacity(0.75))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("Cancel")
        }
        .fixedSize()
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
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

private extension GazeTheme {
    static func srgbExport(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: 1.0)
    }
}

private final class ScrollingBorderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let inset = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = CGPath(roundedRect: inset, cornerWidth: 4, cornerHeight: 4, transform: nil)

        // Subtle dark outer halo for legibility on bright white pages
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.28).cgColor)
        ctx.setLineWidth(3.0)
        ctx.setLineDash(phase: 0, lengths: [6, 4])
        ctx.strokePath()
        ctx.restoreGState()

        // Crisp dashed selection outline
        ctx.addPath(path)
        ctx.setStrokeColor(GazeTheme.accentNS.withAlphaComponent(0.88).cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineDash(phase: 0, lengths: [6, 4])
        ctx.strokePath()
    }
}

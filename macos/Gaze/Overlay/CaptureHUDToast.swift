import AppKit
import SwiftUI

/// Lightweight non-activating floating HUD toast for subtle action confirmation & countdowns.
@MainActor
final class CaptureHUDToast {
    static let shared = CaptureHUDToast()

    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    var windowID: CGWindowID? {
        guard let panel, panel.windowNumber > 0 else { return nil }
        return CGWindowID(panel.windowNumber)
    }

    private init() {}

    func show(message: String, icon: KubaiIconName = .check, duration: TimeInterval = 1.6) {
        dismissWorkItem?.cancel()
        present(message: message, icon: icon)

        let work = DispatchWorkItem { [weak self] in
            self?.hide()
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func showPersistent(message: String, icon: KubaiIconName = .camera) {
        dismissWorkItem?.cancel()
        present(message: message, icon: icon)
    }

    func hide() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        panel?.orderOut(nil)
        panel = nil
    }

    private func present(message: String, icon: KubaiIconName) {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let view = HUDToastView(message: message, icon: icon)
        let hosting = NSHostingController(rootView: view)
        let fitting = hosting.view.fittingSize
        let size = NSSize(width: max(140, ceil(fitting.width) + 2), height: max(36, ceil(fitting.height) + 2))

        let p: NSPanel
        if let existing = panel {
            p = existing
        } else {
            p = NSPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.ignoresMouseEvents = true
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            panel = p
        }

        p.contentViewController = hosting
        let origin = NSPoint(
            x: round(visibleFrame.midX - size.width * 0.5),
            y: round(visibleFrame.minY + 72)
        )
        p.setFrame(NSRect(origin: origin, size: size), display: true)
        p.orderFrontRegardless()
    }
}

private struct HUDToastView: View {
    let message: String
    let icon: KubaiIconName

    var body: some View {
        HStack(spacing: 8) {
            KubaiIconView(name: icon, size: 14, strokeWidth: 2.0)
                .foregroundStyle(Color.white.opacity(0.92))
            Text(message)
                .font(GazeTheme.font(size: 12.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.96))
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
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

import AppKit

/// Full-screen non-activating `NSPanel` that floats above full-screen Spaces (Chrome, Sumi, etc.)
/// without triggering Space switches or stealing app activation.
@MainActor
final class OverlayPanel: NSPanel {
    let canvasView: OverlayCanvasView

    init(
        snapshot: DisplaySnapshot,
        settings: AppSettings,
        initialSelection: CGRect? = nil,
        onComplete: @escaping (OverlayAction) -> Void
    ) {
        self.canvasView = OverlayCanvasView(
            snapshot: snapshot,
            settings: settings,
            initialSelection: initialSelection,
            onComplete: onComplete
        )

        super.init(
            contentRect: snapshot.screenFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .screenSaver
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle,
        ]
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
        isReleasedWhenClosed = false

        canvasView.frame = NSRect(origin: .zero, size: snapshot.screenFrame.size)
        canvasView.autoresizingMask = [.width, .height]
        contentView = canvasView
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func present() {
        setFrame(frame, display: true)
        orderFrontRegardless()
        makeKey()
        makeFirstResponder(canvasView)
        NSCursor.crosshair.set()
    }

    func dismiss() {
        NSCursor.arrow.set()
        orderOut(nil)
        close()
    }
}

enum OverlayAction {
    case copy(CGImage, NSSize)
    case save(CGImage, NSSize)
    case pin(CGImage, CGRect)
    case cancel
}

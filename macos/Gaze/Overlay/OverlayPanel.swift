import AppKit

/// Full-screen non-activating `NSPanel` that floats above full-screen Spaces (Chrome, Sumi, etc.)
/// without triggering Space switches or stealing app activation.
@MainActor
final class OverlayPanel: NSPanel {
    let canvasView: OverlayCanvasView

    private let onCompleteHandler: (OverlayAction) -> Void
    private var hasCompleted = false
    private var localKeyMonitor: Any?
    private var spaceChangeObserver: NSObjectProtocol?

    init(
        snapshot: DisplaySnapshot,
        settings: AppSettings,
        mode: OverlayMode = .annotate,
        initialSelection: CGRect? = nil,
        overrideSourceImage: CGImage? = nil,
        onComplete: @escaping (OverlayAction) -> Void
    ) {
        self.onCompleteHandler = onComplete

        var completeBridge: ((OverlayAction) -> Void)?
        self.canvasView = OverlayCanvasView(
            snapshot: snapshot,
            settings: settings,
            mode: mode,
            initialSelection: initialSelection,
            overrideSourceImage: overrideSourceImage,
            onComplete: { action in
                completeBridge?(action)
            }
        )

        super.init(
            contentRect: snapshot.screenFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        completeBridge = { [weak self] action in
            self?.finish(action)
        }

        level = .screenSaver
        // Deliberately omit `.stationary`: combining `.stationary` with `.canJoinAllSpaces`
        // on an ordered-out NSPanel can cause SkyLight to pin its CGWindowID to a stale Space
        // across sleep/wake or Mission Control Space churn.
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .ignoresCycle,
        ]
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
        isMovable = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false

        canvasView.frame = NSRect(origin: .zero, size: snapshot.screenFrame.size)
        canvasView.autoresizingMask = [.width, .height]
        contentView = canvasView
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        handleEscapeKey()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            handleEscapeKey()
            return
        }
        super.keyDown(with: event)
    }

    func handleEscapeKey() {
        canvasView.handleEscape()
    }

    func present() {
        if NSApp.isHidden {
            NSApp.unhideWithoutActivation()
        }
        setFrame(frame, display: true)
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
        if !isOnActiveSpace || !isVisible {
            let desired: NSWindow.CollectionBehavior = [
                .canJoinAllSpaces,
                .fullScreenAuxiliary,
                .ignoresCycle,
            ]
            collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle, .moveToActiveSpace]
            orderOut(nil)
            makeKeyAndOrderFront(nil)
            orderFrontRegardless()
            collectionBehavior = desired
        }
        makeFirstResponder(canvasView)
        NSCursor.setHiddenUntilMouseMoves(false)
        NSCursor.crosshair.set()
        installMonitors()
    }

    func dismiss() {
        removeMonitors()
        NSCursor.setHiddenUntilMouseMoves(false)
        NSCursor.arrow.set()
        orderOut(nil)
        close()
    }

    private func finish(_ action: OverlayAction) {
        guard !hasCompleted else { return }
        hasCompleted = true
        onCompleteHandler(action)
    }

    private func installMonitors() {
        removeMonitors()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53, !self.canvasView.isEditingInlineText else {
                return event
            }
            self.handleEscapeKey()
            return nil
        }

        spaceChangeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.finish(.cancel)
            }
        }
    }

    private func removeMonitors() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        if let observer = spaceChangeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            spaceChangeObserver = nil
        }
    }
}

enum OverlayMode: Equatable, Sendable {
    case annotate
    case ocr
    case scrolling
}

enum OverlayAction {
    case copy(CGImage, NSSize)
    case save(CGImage, NSSize)
    case pin(CGImage, CGRect)
    case ocr(CGImage)
    case scrollingRegion(CGRect)
    case copiedColor(String)
    case cancel
}

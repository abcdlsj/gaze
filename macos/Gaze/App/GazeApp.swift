import AppKit

@main
@MainActor
final class GazeAppDelegate: NSObject, NSApplicationDelegate {
    private let controller = AppController()

    static func main() {
        let app = NSApplication.shared
        let delegate = GazeAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        GazeTheme.registerBundledFonts()
        controller.start()
    }
}

import AppKit

@main
@MainActor
final class GitBarApp: NSObject, NSApplicationDelegate {
    private var controller: StatusPanelController?

    static func main() {
        let app = NSApplication.shared
        let delegate = GitBarApp()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = StatusPanelController()
    }
}

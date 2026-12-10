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
        let panelController = StatusPanelController()
        controller = panelController
        Task { @MainActor in panelController.showPanel() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        controller?.showPanel()
        return false
    }
}

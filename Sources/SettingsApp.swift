import AppKit

@main
struct SettingsApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let controller = OceanOptionsController(standalone: true)
        let updater = OceanUpdater()
        updater.attach(to: controller.window)
        DispatchQueue.main.async {
            controller.window.isRestorable = false
            controller.window.center()
            controller.window.makeKeyAndOrderFront(nil)
            controller.window.orderFrontRegardless()
            app.activate(ignoringOtherApps: true)
        }
        withExtendedLifetime((controller, updater)) { app.run() }
    }
}

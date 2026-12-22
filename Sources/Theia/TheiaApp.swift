import AppKit

/// Einstiegspunkt: startet als "Accessory"-App (kein Dock-Icon, nur Menüleisten-Symbol).
@main
@MainActor
enum TheiaApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

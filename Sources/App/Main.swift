import AppKit

@main enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate(monitor: .shared)
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}

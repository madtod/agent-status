import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { Monitor.shared.start() }
    // There is no menu bar item yet, so closing the window ends the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main struct AgentStatusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        Window("Agent status", id: "status") {
            StatusView(monitor: .shared).frame(minWidth: 340, minHeight: 260)
        }
        .defaultSize(width: 420, height: 520)
    }
}

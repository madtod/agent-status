import AppKit
// Runs the real app parts with made-up sessions: counts, Dock number, closing and reopening.
@main struct AppCheck {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let now = Date()
        func row(_ key: String, _ group: Group) -> Session {
            Session(tool: .claude, key: key, title: "Session " + key, project: "docs", group: group, detail: "", since: now)
        }
        let monitor = Monitor(snapshot: Snapshot(updated: now), refreshes: false)
        let delegate = AppDelegate(monitor: monitor)
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        var bad = 0
        func expect(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { bad += 1 } }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }
        func title() -> String { delegate.statusItem.button!.attributedTitle.string.replacingOccurrences(of: "\u{FFFC}", with: "*") }
        func picture(_ name: String) {
            guard CommandLine.arguments.count > 1, let b = delegate.statusItem.button, let i = b.bitmapImageRepForCachingDisplay(in: b.bounds) else { return }
            b.cacheDisplay(in: b.bounds, to: i)
            try? i.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/bar-\(name).png"))
        }
        settle()
        expect("nothing: no number, icon only", app.dockTile.badgeLabel == nil && title() == "*"); picture("none")
        monitor.set(Snapshot(sessions: [row("a", .needsYou), row("b", .needsYou), row("c", .working), row("d", .finished)], updated: now)); settle()
        expect("two need you, one working", app.dockTile.badgeLabel == "2" && title() == "* 2  * 1"); picture("both")
        let menu = delegate.statusItem.menu!; delegate.menuNeedsUpdate(menu)
        expect("menu lists them", menu.items.map(\.title) == ["Needs you", "Session a — Claude", "Session b — Claude", "Working", "Session c — Claude", "", "Show Agent Status", "Quit Agent Status"])
        monitor.set(Snapshot(sessions: [row("c", .working)], updated: now)); settle()
        expect("answered: number goes away", app.dockTile.badgeLabel == nil && title() == "* 1"); picture("working")
        delegate.window.performClose(nil); settle()
        expect("closing hides the window, app stays", !delegate.window.isVisible && !delegate.applicationShouldTerminateAfterLastWindowClosed(app))
        monitor.set(Snapshot(sessions: [row("a", .needsYou)], updated: now)); settle()
        expect("still counts while closed", app.dockTile.badgeLabel == "1")
        _ = delegate.applicationShouldHandleReopen(app, hasVisibleWindows: false); settle()
        expect("Dock click brings it back", delegate.window.isVisible)
        exit(bad == 0 ? 0 : 1)
    }
}

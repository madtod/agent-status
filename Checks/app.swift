import AppKit
// Runs the real app parts with made-up sessions: counts, Dock number, closing and reopening.
@main struct AppCheck {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let now = Date()
        func row(_ key: String, _ group: Group) -> Session {
            Session(tool: .claude, key: key, title: "Session " + key, project: "docs", group: group, detail: "", since: now, target: key == "c" ? nil : .claude("local_" + key))
        }
        func forget() { for key in ["playsSounds", "keepFinishedHours", "finishedClearedAt"] { UserDefaults.standard.removeObject(forKey: key) } }
        forget()
        var heard: [Alert] = []
        let monitor = Monitor(snapshot: Snapshot(updated: now), refreshes: false)
        let delegate = AppDelegate(monitor: monitor)
        delegate.play = { heard.append($0) }
        var opened: [Target] = []
        monitor.open = { opened.append($0) }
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
        expect("menu lists them", menu.items.map(\.title) == ["Needs you", "Session a — Claude", "Session b — Claude", "Working", "Session c — Claude", "", "Play Sounds", "Show Agent Status", "Quit Agent Status"])
        menu.performActionForItem(at: 1)
        expect("menu opens the chat", opened == [.claude("local_a")!])
        // A real click on the first row, sent while another app is in front.
        let window = delegate.window!, view = window.contentView!
        let spot = NSPoint(x: 150, y: view.bounds.height - 55)
        func click(_ p: NSPoint) {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
            }
            settle()
        }
        opened = []; click(spot)
        expect("clicking a row opens its chat", opened == [.claude("local_a")!])
        opened = []; click(NSPoint(x: 150, y: 20))
        expect("clicking elsewhere opens nothing", opened.isEmpty)
        delegate.window.orderOut(nil); menu.performActionForItem(at: 4); settle()
        expect("no chat: menu shows the window", opened.isEmpty && delegate.window.isVisible)
        expect("first click counts", view.acceptsFirstMouse(for: nil))
        monitor.set(Snapshot(sessions: [row("c", .working)], updated: now)); settle()
        expect("answered: number goes away", app.dockTile.badgeLabel == nil && title() == "* 1"); picture("working")
        delegate.window.performClose(nil); settle()
        expect("closing hides the window, app stays", !delegate.window.isVisible && !delegate.applicationShouldTerminateAfterLastWindowClosed(app))
        monitor.set(Snapshot(sessions: [row("a", .needsYou)], updated: now)); settle()
        expect("still counts while closed", app.dockTile.badgeLabel == "1")
        _ = delegate.applicationShouldHandleReopen(app, hasVisibleWindows: false); settle()
        expect("Dock click brings it back", delegate.window.isVisible)
        monitor.set(Snapshot(updated: now)); settle(); heard = []
        monitor.set(Snapshot(sessions: [row("n", .working)], updated: now)); settle()
        monitor.set(Snapshot(sessions: [row("n", .needsYou)], updated: now)); settle()
        expect("sound when one needs you", heard == [.needsYou])
        delegate.toggleSounds()
        monitor.set(Snapshot(sessions: [row("n", .working)], updated: now)); settle()
        monitor.set(Snapshot(sessions: [row("n", .needsYou)], updated: now)); settle()
        expect("off stays silent and is remembered", heard == [.needsYou] && !Monitor(refreshes: false).playsSounds)
        delegate.menuNeedsUpdate(menu)
        expect("menu shows it off", menu.items.first { $0.title == "Play Sounds" }?.state == .off)
        func ended(_ key: String, _ ago: Double) -> Session {
            Session(tool: .claude, key: key, title: "Session " + key, project: "docs", group: .finished, detail: "done", since: now.addingTimeInterval(-ago))
        }
        func listed() -> String { monitor.snapshot.sessions.map(\.key).joined() }
        let some = [row("n", .needsYou), ended("x", 100), ended("y", 10000), ended("z", 50000)]
        monitor.set(Snapshot(sessions: some, updated: now)); settle(); heard = []
        expect("starts with one hour", monitor.keepFinished == .hour && listed() == "nx")
        monitor.keepFinished = .day; settle()
        expect("a longer choice shows more at once, and is remembered", listed() == "nxyz" && heard.isEmpty && Monitor(refreshes: false).keepFinished == .day)
        monitor.clearFinished(); settle()
        expect("clearing empties Finished only", listed() == "n" && heard.isEmpty)
        monitor.set(Snapshot(sessions: some + [ended("late", -1)], updated: now.addingTimeInterval(2))); settle()
        expect("cleared ones stay away, a new one shows", listed() == "nlate")
        let again = Monitor(snapshot: Snapshot(sessions: some, updated: now), refreshes: false)
        expect("still cleared after a restart", again.snapshot.sessions.map(\.key) == ["n"])
        forget()
        expect("both sounds exist", NSSound(named: "Glass") != nil && NSSound(named: "Pop") != nil)
        exit(bad == 0 ? 0 : 1)
    }
}

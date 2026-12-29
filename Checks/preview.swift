import SwiftUI
// Draws the window with made-up sessions into PNG files, to check every state without real data.
@main struct Preview {
    @MainActor static func main() {
        _ = NSApplication.shared
        let now = Date(), out = URL(fileURLWithPath: CommandLine.arguments[1])
        func s(_ t: Tool, _ title: String, _ p: String, _ g: Group, _ d: String, _ ago: Double, _ o: Outcome = .done, _ n: Int = 0) -> Session {
            Session(tool: t, key: title, title: title, project: p, group: g, outcome: o, detail: d, since: now.addingTimeInterval(-ago), subagents: n, target: t == .antigravity ? .app("x") : .codex("x"))
        }
        let full = Snapshot(sessions: [
            s(.antigravity, "Update booking form", "showroom", .needsYou, "waiting for approval", 125),
            s(.claude, "Tidy release notes", "docs", .needsYou, "asked you a question", 7300),
            s(.claude, "Fix invoice totals", "sales", .working, "running a command", 760, .done, 2),
            s(.codex, "Add stock filter with a very long title that cannot possibly fit in the window", "inventory", .working, "editing files", 3905),
            s(.chatgpt, "Create review site", "online chat", .unknown, "last change seen", 240),
            s(.codex, "Review calendar sync", "assembly", .finished, "done", 900),
            s(.antigravity, "Import price list", "sales", .finished, "stopped with an error", 1500, .failed),
            s(.claude, "Try a new layout", "website", .finished, "stopped", 2100, .stopped),
        ], problems: [:], updated: now, usage: [
            Usage(tool: .claude, minutes: 300, percent: 9, resets: now.addingTimeInterval(9000), read: now.addingTimeInterval(-60)),
            Usage(tool: .claude, minutes: 10080, percent: 2, resets: now.addingTimeInterval(500000), read: now.addingTimeInterval(-60)),
            Usage(tool: .codex, minutes: 300, percent: 84, resets: now.addingTimeInterval(7000), read: now.addingTimeInterval(-600)),
            Usage(tool: .codex, minutes: 10080, percent: 37, resets: now.addingTimeInterval(400000), read: now.addingTimeInterval(-600)),
        ])
        var broken = full; broken.problems = [.codex: "x"]; broken.updated = now.addingTimeInterval(-40)
        broken.usage = [Usage(tool: .codex, minutes: 10080, percent: 37, resets: now.addingTimeInterval(-60), read: now.addingTimeInterval(-200000))]
        let cases: [(String, Snapshot, NSAppearance.Name)] = [
            ("light", full, .aqua), ("dark", full, .darkAqua), ("broken", broken, .aqua), ("empty", Snapshot(updated: now), .aqua),
        ]
        for (name, snapshot, look) in cases {
            let size = NSSize(width: 420, height: name == "empty" ? 300 : 760)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: look)
            let monitor = Monitor(snapshot: snapshot)
            if name == "dark" { monitor.hovered = "Claude:Fix invoice totals" }
            let view = NSHostingView(rootView: StatusView(monitor: monitor))
            window.contentView = view
            view.frame = NSRect(origin: .zero, size: size)
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: image)
            try! image.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name + ".png"))
        }
    }
}

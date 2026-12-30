import SwiftUI
// Draws the window, the menu bar item and its menu with made-up sessions into PNG files, to check every state without
// real data. The README's pictures in docs/ are made with it too.

/// The menu bar item with something that needs you, with only working sessions, and with neither.
final class Bar: NSView {
    let states = [(3, 3), (0, 2), (0, 0)].map { AppDelegate.counts(needsYou: $0.0, working: $0.1) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.93, alpha: 1).setFill()
        bounds.fill()
        for (i, text) in states.enumerated() {
            let size = text.size(), space = bounds.width / CGFloat(states.count)
            text.draw(at: NSPoint(x: space * (CGFloat(i) + 0.5) - size.width / 2, y: (bounds.height - size.height) / 2))
        }
    }
}

/// Taller than the screen when it has to be.
final class TallWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@main struct Preview {
    @MainActor static func main() {
        _ = NSApplication.shared
        let now = Date()
        func s(_ t: Tool, _ title: String, _ p: String, _ g: Group, _ d: String, _ ago: Double, _ o: Outcome = .done, _ n: Int = 0) -> Session {
            Session(tool: t, key: title, title: title, project: p, group: g, outcome: o, detail: d, since: now.addingTimeInterval(-ago), subagents: n, target: t == .antigravity ? .app("x") : .codex("x"))
        }
        let full = Snapshot(sessions: [
            s(.antigravity, "Update trip form", "travel-map", .needsYou, "waiting for approval", 125),
            s(.claude, "Tidy release notes", "docs", .needsYou, "asked you a question", 7300),
            s(.codex, "Plan the summer album", "photos", .needsYou, "waiting for your answer", 45),
            s(.claude, "Fix unit totals", "recipes", .working, "running a command", 760, .done, 2),
            s(.codex, "Add a date filter to the photo library and remember the last choice", "photos", .working, "editing files", 3905),
            s(.cursor, "Rename the settings page", "website", .working, "working", 95),
            s(.chatgpt, "Create review site", "online chat", .unknown, "last change seen", 240),
            s(.codex, "Review calendar sync", "weather", .finished, "done", 900),
            s(.antigravity, "Import ingredient list", "recipes", .finished, "stopped with an error", 1500, .failed),
            s(.claude, "Try a new layout", "website", .finished, "stopped", 2100, .stopped),
        ], problems: [:], updated: now, usage: [
            Usage(tool: .claude, minutes: 300, percent: 9, resets: now.addingTimeInterval(9000), read: now.addingTimeInterval(-60)),
            Usage(tool: .claude, minutes: 10080, percent: 2, resets: now.addingTimeInterval(500000), read: now.addingTimeInterval(-60)),
            Usage(tool: .codex, minutes: 300, percent: 84, resets: now.addingTimeInterval(7000), read: now.addingTimeInterval(-600)),
            Usage(tool: .codex, minutes: 10080, percent: 37, resets: now.addingTimeInterval(400000), read: now.addingTimeInterval(-600)),
        ])
        var broken = full; broken.sessions = full.sessions.filter { $0.tool == .claude }; broken.problems = [.codex: "x"]; broken.updated = now.addingTimeInterval(-40)
        broken.usage = [Usage(tool: .codex, minutes: 10080, percent: 37, resets: now.addingTimeInterval(-60), read: now.addingTimeInterval(-200000))]
        var folded = broken; folded.problems = [:]; folded.updated = now; folded.usage = full.usage
        let cases: [(String, Snapshot, NSAppearance.Name, CGFloat)] = [
            ("folded", folded, .aqua, 350),
            ("light", full, .aqua, 975), ("dark", full, .darkAqua, 975), ("broken", broken, .aqua, 440), ("empty", Snapshot(updated: now), .aqua, 440),
        ]
        UserDefaults.standard.removeObject(forKey: "pinned")
        for (name, snapshot, look, height) in cases {
            let monitor = Monitor(snapshot: snapshot, refreshes: false)
            monitor.showsUsage = name != "folded"
            if name == "light" || name == "dark" {
                monitor.togglePin(s(.claude, "Holiday packing list", "travel", .finished, "done", 260000))
                monitor.togglePin(snapshot.sessions.first { $0.title == "Fix unit totals" }!)
            }
            let window = TallWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: height),
                                    styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "Agent status"
            window.appearance = NSAppearance(named: look)
            window.contentView = NSHostingView(rootView: StatusView(monitor: monitor))
            window.orderBack(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            save(window.contentView!.superview!, name, corner: 12)
            window.orderOut(nil)
            UserDefaults.standard.removeObject(forKey: "pinned")
        }
        let bar = Bar(frame: NSRect(x: 0, y: 0, width: 360, height: 32))
        bar.appearance = NSAppearance(named: .aqua)
        save(bar, "menubar", corner: 8)
        // The list under it, open for a moment.
        let delegate = AppDelegate(monitor: Monitor(snapshot: full, refreshes: false))
        nonisolated(unsafe) let menu = NSMenu()
        menu.appearance = NSAppearance(named: .aqua)
        delegate.menuNeedsUpdate(menu)
        let known = Set(NSApp.windows.map(\.windowNumber))
        let timer = Timer(timeInterval: 0.7, repeats: false) { _ in
            MainActor.assumeIsolated {
                // Behind it is a second window, with only the glass effect.
                let list = NSApp.windows.first { !known.contains($0.windowNumber) && $0.className == "NSPopupMenuWindow" }
                if let view = list?.contentView?.superview { save(view, "menu", corner: 12) } else { print("The menu could not be drawn") }
                menu.cancelTrackingWithoutAnimation()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        menu.popUp(positioning: nil, at: NSPoint(x: 300, y: 700), in: nil)
        exit(0)
    }

    /// At twice the size, whatever screen this runs on, with round corners and a thin edge.
    @MainActor static func save(_ view: NSView, _ name: String, corner: CGFloat) {
        let size = view.bounds.size
        func picture() -> NSBitmapImageRep {
            let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            image.size = size
            return image
        }
        let drawn = picture(), result = picture(), all = NSRect(origin: .zero, size: size)
        view.cacheDisplay(in: view.bounds, to: drawn)
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: result)
        NSBezierPath(roundedRect: all, xRadius: corner, yRadius: corner).addClip()
        if name == "menu" { NSColor(white: 0.97, alpha: 1).setFill(); all.fill() }
        drawn.draw(in: all, from: all, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        NSColor(white: 0.5, alpha: 0.5).setStroke()
        NSBezierPath(roundedRect: all.insetBy(dx: 0.5, dy: 0.5), xRadius: corner - 0.5, yRadius: corner - 0.5).stroke()
        NSGraphicsContext.current = nil
        try! result.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".png"))
    }
}

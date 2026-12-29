import Combine
import SwiftUI

/// Lets the first click on a row count while another app is in front.
final class ClickThroughView: NSHostingView<StatusView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the window, the menu bar count and the number on the Dock icon.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let monitor: Monitor
    private(set) var window: NSWindow!
    private(set) var statusItem: NSStatusItem!
    private var updates: AnyCancellable?
    private var shown: [Int]?
    private var alerts = Alerts()
    /// Checks listen here instead of making noise.
    var play: (Alert) -> Void = { NSSound(named: $0 == .needsYou ? "Glass" : "Pop")?.play() }

    init(monitor: Monitor) { self.monitor = monitor }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Agent status"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 340, height: 260)
        window.contentView = ClickThroughView(rootView: StatusView(monitor: monitor))
        window.center()
        window.setFrameAutosaveName("status")

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updates = monitor.$snapshot.receive(on: RunLoop.main).sink { [weak self] in self?.show($0) }
        monitor.start()
        showWindow()
    }

    // Closing the window leaves the counts running; the Dock icon and the menu bar bring it back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    /// Opens the chat, or this window when the session has none.
    @objc func openChat(_ item: NSMenuItem) {
        if let target = item.representedObject as? Target { monitor.open(target) } else { showWindow() }
    }

    @objc func showWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func toggleSounds() {
        monitor.playsSounds.toggle()
        if monitor.playsSounds { play(.needsYou) }
    }

    private func show(_ s: Snapshot) {
        if let alert = alerts.next(s), monitor.playsSounds { play(alert) }
        let needsYou = s.rows(.needsYou).count, working = s.rows(.working).count
        guard shown != [needsYou, working] else { return }
        shown = [needsYou, working]
        NSApp.dockTile.badgeLabel = needsYou > 0 ? "\(needsYou)" : nil
        statusItem.button?.attributedTitle = Self.counts(needsYou: needsYou, working: working)
        statusItem.button?.setAccessibilityLabel("Agent status: \(s.summary)")
        statusItem.button?.toolTip = s.summary
    }

    /// An orange mark with the number that need you, then a dot with the number working.
    static func counts(needsYou: Int, working: Int) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let result = NSMutableAttributedString()
        func add(_ symbol: String, _ color: NSColor?, _ count: Int?) {
            var look = NSImage.SymbolConfiguration(pointSize: count == nil ? 14 : 11, weight: .medium)
            if let color { look = look.applying(.init(paletteColors: [.white, color])) }
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(look)
            image?.isTemplate = color == nil
            let mark = NSTextAttachment()
            mark.image = image
            if let size = image?.size { mark.bounds = NSRect(x: 0, y: (font.capHeight - size.height) / 2, width: size.width, height: size.height) }
            if result.length > 0 { result.append(NSAttributedString(string: "  ")) }
            result.append(NSAttributedString(attachment: mark))
            if let count { result.append(NSAttributedString(string: " \(count)")) }
        }
        if needsYou > 0 { add("exclamationmark.circle.fill", .systemOrange, needsYou) }
        if working > 0 { add("play.circle", nil, working) }
        if result.length == 0 { add("list.bullet", nil, nil) }
        result.addAttributes([.font: font, .foregroundColor: NSColor.controlTextColor], range: NSRange(location: 0, length: result.length))
        return result
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for (title, group) in [("Needs you", Group.needsYou), ("Working", .working)] {
            let rows = monitor.snapshot.rows(group)
            guard !rows.isEmpty else { continue }
            menu.addItem(.sectionHeader(title: title))
            for row in rows.prefix(8) {
                let item = NSMenuItem(title: "\(row.title) — \(row.tool.rawValue)", action: #selector(openChat), keyEquivalent: "")
                item.target = self
                item.representedObject = row.target
                menu.addItem(item)
            }
        }
        if menu.items.isEmpty { menu.addItem(.sectionHeader(title: "Nothing needs you")) }
        menu.addItem(.separator())
        let sound = NSMenuItem(title: "Play Sounds", action: #selector(toggleSounds), keyEquivalent: "")
        sound.target = self
        sound.state = monitor.playsSounds ? .on : .off
        menu.addItem(sound)
        let open = NSMenuItem(title: "Show Agent Status", action: #selector(showWindow), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.addItem(NSMenuItem(title: "Quit Agent Status", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
    }

    private static func mainMenu() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(NSMenuItem(title: name, action: action, keyEquivalent: key)) }
            let holder = NSMenuItem()
            holder.submenu = menu
            bar.addItem(holder)
        }
        add("Agent Status", [("About Agent Status", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
                             ("Hide Agent Status", #selector(NSApplication.hide(_:)), "h"),
                             ("Quit Agent Status", #selector(NSApplication.terminate(_:)), "q")])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"),
                       ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
        return bar
    }
}

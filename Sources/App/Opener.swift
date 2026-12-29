import AppKit

enum Opener {
    static func open(_ target: Target) {
        let space = NSWorkspace.shared, look = NSWorkspace.OpenConfiguration()
        switch target {
        case .link(let url, let id):
            guard let app = space.urlForApplication(withBundleIdentifier: id) else { return missing(url) }
            space.open([url], withApplicationAt: app, configuration: look) { _, error in
                if error != nil { DispatchQueue.main.async { missing(url) } }
            }
        case .app(let id):
            guard let app = space.urlForApplication(withBundleIdentifier: id) else { return NSSound.beep() }
            space.openApplication(at: app, configuration: look)
        }
    }

    /// Web links still work in the browser; an app's own links do not.
    private static func missing(_ url: URL) {
        if url.scheme == "https" { NSWorkspace.shared.open(url) } else { NSSound.beep() }
    }
}

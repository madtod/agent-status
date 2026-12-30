import Foundation

/// Where a click on a session goes. Opening is all it does: nothing is sent or approved.
enum Target: Equatable, Codable {
    /// A link to the chat itself, always handed to this app and no other.
    case link(URL, app: String)
    /// The app has no links to single chats, so only the app comes forward.
    case app(String)

    static func claude(_ record: String?) -> Target? { link("claude://claude.ai/epitaxy/", record, app: "com.anthropic.claudefordesktop") }
    static func codex(_ id: String) -> Target? { link("codex://threads/", id, app: "com.openai.codex") }
    static func chatgpt(_ id: String) -> Target? { link("https://chatgpt.com/c/", id, app: "com.openai.codex") }

    static func cursor(_ id: String) -> Target? { link("cursor://anysphere.cursor-deeplink/agent?id=", id, app: "com.todesktop.230313mzl4w4u92") }

    /// Ids come from other tools' files, so anything but a plain id gives no link.
    private static func link(_ start: String, _ id: String?, app: String) -> Target? {
        guard let id, !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
              let url = URL(string: start + id) else { return nil }
        return .link(url, app: app)
    }
}

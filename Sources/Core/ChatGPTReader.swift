import Foundation

/// Chats that run on ChatGPT's servers. The app keeps a local list of them with the time each last
/// changed, but not whether one is working or waiting, so they are listed without a status.
final class ChatGPTReader {
    func read(_ context: Context) throws -> [Session] {
        let list = context.path(".codex/sqlite/codex.db")
        guard Files.exists(list) else { return [] }
        let since = String(context.now.timeIntervalSince1970 - Limits.onlineChat)
        return try Database.query(list, """
            select thread_id, display_title, source_updated_at from local_thread_catalog
            where source_kind = 'chatgpt' and missing_candidate = 0 and source_updated_at > cast(? as real)
            order by source_updated_at desc limit 20
            """, [since]).compactMap { chat in
            guard let id = chat["thread_id"] as? String, let changed = date(milliseconds: chat["source_updated_at"]) else { return nil }
            return Session(tool: .chatgpt, key: id, title: shortTitle(chat["display_title"] as? String), project: "online chat",
                           group: .unknown, detail: "last change seen", since: changed, target: .chatgpt(id))
        }
    }
}

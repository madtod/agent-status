import Foundation

struct Snapshot {
    var sessions: [Session] = []
    /// Tools that could not be read this time, with the reason.
    var problems: [Tool: String] = [:]
    var updated: Date?
    var usage: [Usage] = []

    /// "1 needs you, 2 working", or that nothing needs you.
    var summary: String {
        let needsYou = rows(.needsYou).count, working = rows(.working).count
        let first = needsYou == 0 ? "nothing needs you" : needsYou == 1 ? "1 needs you" : "\(needsYou) need you"
        return working == 0 ? first : "\(first), \(working) working"
    }

    func rows(_ group: Group) -> [Session] {
        sessions.filter { $0.group == group }.sorted {
            if $0.since == $1.since { return $0.id < $1.id }
            return group == .finished || group == .unknown ? $0.since > $1.since : $0.since < $1.since
        }
    }
}

/// Reads every tool. One failing never hides the others.
final class Board {
    private let claude = ClaudeReader(), codex = CodexReader(), antigravity = AntigravityReader(), cursor = CursorReader(), chatgpt = ChatGPTReader()

    func read(_ context: Context) -> Snapshot {
        var result = Snapshot(updated: context.now)
        let readers: [(Tool, (Context) throws -> [Session])] = [
            (.claude, claude.read), (.codex, codex.read), (.antigravity, antigravity.read),
            (.cursor, cursor.read), (.chatgpt, chatgpt.read),
        ]
        for (tool, read) in readers {
            do { result.sessions += try read(context) } catch {
                result.problems[tool] = (error as? ReadError)?.message ?? error.localizedDescription
            }
        }
        result.usage = Usage.claude(home: context.home) + codex.usage
        return result
    }
}

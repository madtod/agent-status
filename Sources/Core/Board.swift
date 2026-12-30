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

    /// Leaves out finished sessions that are older than wanted or ended before the list was last cleared, and online
    /// chats that have not changed since they were cleared. Those go by the change last seen, not by the time of
    /// clearing: their times come from ChatGPT's servers and reach this Mac late. Pinned chats always stay.
    func keeping(_ keep: KeepFinished, clearedAt: Date?, clearedOnline: [String: Date] = [:], pins: [Pin] = []) -> Snapshot {
        guard let updated else { return self }
        var result = self
        for (place, pin) in pins.enumerated() {
            if let i = result.sessions.firstIndex(where: { $0.id == pin.id }) { result.sessions[i].pin = place }
            else { var row = pin.session; row.pin = place; result.sessions.append(row) }
        }
        result.sessions.removeAll {
            if $0.pin != nil { return false }
            switch $0.group {
            case .finished: return updated.timeIntervalSince($0.since) >= keep.seconds || $0.since <= clearedAt ?? .distantPast
            case .unknown: return $0.since <= clearedOnline[$0.id] ?? .distantPast
            case .needsYou, .working: return false
            }
        }
        return result
    }

    /// Pinned chats with nothing going on, in the order they were pinned. The others are listed with those that need you or work.
    var pinned: [Session] {
        sessions.filter { $0.pin != nil && ($0.group == .finished || $0.group == .unknown) }.sorted { $0.pin! < $1.pin! }
    }

    func rows(_ group: Group) -> [Session] {
        sessions.filter { $0.group == group && ($0.pin == nil || group == .needsYou || group == .working) }.sorted {
            if $0.since == $1.since { return $0.id < $1.id }
            return group == .finished || group == .unknown ? $0.since > $1.since : $0.since < $1.since
        }
    }
}

/// Reads every tool. One failing never hides the others.
final class Board {
    private let claude = ClaudeReader(), codex = CodexReader(), antigravity = AntigravityReader(), cursor = CursorReader(), chatgpt = ChatGPTReader()
    /// The rows each tool gave the last time all of it could be read.
    private var kept: [Tool: (rows: [Session], at: Date)] = [:]

    func read(_ context: Context) -> Snapshot {
        var result = Snapshot(updated: context.now)
        let readers: [(Tool, (Context) throws -> [Session])] = [
            (.claude, claude.read), (.codex, codex.read), (.antigravity, antigravity.read),
            (.cursor, cursor.read), (.chatgpt, chatgpt.read),
        ]
        for (tool, read) in readers {
            do {
                let rows = try read(context)
                kept[tool] = (rows, context.now)
                result.sessions += rows
            } catch {
                let failure = error as? ReadError
                result.problems[tool] = failure?.message ?? error.localizedDescription
                // The part that could be read is shown. Failing that, the last rows stay for a moment, marked as a
                // problem, rather than vanish and come back; a tool that stays unreadable is dropped.
                if let rows = failure?.rows { result.sessions += rows }
                else if let last = kept[tool], context.now.timeIntervalSince(last.at) < Limits.kept { result.sessions += last.rows }
            }
        }
        // Two rows with one id would confuse the window.
        var seen = Set<String>()
        result.sessions = result.sessions.filter { seen.insert($0.id).inserted }
        result.usage = Usage.claude(home: context.home) + codex.usage
        return result
    }
}

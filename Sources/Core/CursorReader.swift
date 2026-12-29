import Foundation

/// Chats in Cursor's agents window. Cursor keeps a small file of the turns that are running, and marks
/// those that wait for the person. That file also holds prompts and an account id, which are never used.
final class CursorReader {
    private static let turns = "Library/Application Support/Cursor/molten/interrupted-turns.json"
    private static let service = ".grok/agent-host-daemon"

    private struct Chat { let title: String?, folder: String?, updated: Date, archived: Bool }
    private struct Ending {
        var asked = false, closed = false
        var saved: Date?
        /// Which message is the chat's last, as the database numbers it; nil when it has none.
        var last: String?
    }
    private var chats: [String: (modified: Date, chat: Chat)] = [:]
    private var endings: [String: (stamp: String, ending: Ending)] = [:]
    /// When each running turn was first recorded, by turn id.
    private var started: [String: Date] = [:]
    /// Since when the list of running turns has been absent while chats were running.
    private var missingSince: Date?
    /// The row each chat last had, and when it was last worked out.
    private var shown: [String: (row: Session, at: Date)] = [:]
    /// When the chats were last read, to tell a Mac that has just woken from a service that has gone.
    private var lastRead: Date?
    /// When each chat's latest turn was first seen running, by chat.
    private var began: [String: Date] = [:]
    /// The chat's last message when that turn was first seen, to tell a new reply from the one already there.
    /// `known` is false when the messages could not be read at that moment. `sure` means it was read before
    /// the turn; otherwise it was read as the turn was first seen, and may be one of the turn's own.
    private var earlier: [String: (last: String?, known: Bool, sure: Bool)] = [:]

    func read(_ context: Context) throws -> [Session] {
        let folder = context.path(Self.service + "/sessions")
        guard Files.exists(folder) else { return [] }
        let file = context.path(Self.turns)
        var turns: [String: [String: Any]] = [:]
        if Files.exists(file) {
            guard let all = Files.json(file) else { throw ReadError(message: "interrupted-turns.json could not be read") }
            turns = all.compactMapValues { $0 as? [String: Any] }
            missingSince = nil
        } else if !started.isEmpty {
            // Chats were running a moment ago. A list that has just gone is more likely being replaced than
            // emptied, so it gets a few seconds before those chats count as ended.
            let since = missingSince ?? context.now
            missingSince = since
            if context.now.timeIntervalSince(since) < 5 { throw ReadError(message: "interrupted-turns.json is missing") }
        }
        // Asleep, neither this app nor Cursor's service ran, so right after waking the heartbeat looks old.
        let awake = lastRead.map { context.now.timeIntervalSince($0) < 30 } ?? true
        lastRead = context.now
        let running = turns.filter { isRunning($0.value, context, awake: awake) }
        var seen: [String: Date] = [:], next: [String: (row: Session, at: Date)] = [:]
        var rows: [Session] = [], problem: String?
        for session in Files.list(folder) {
            let id = session.lastPathComponent
            // Cursor saves which tool it used only once the tool has finished, so a running chat just says "working".
            // Subagents have ids of their own and are counted with the chat that started them.
            guard !id.hasPrefix("task-"), turns[id]?["parentSessionId"] == nil, let chat = chat(session) else { continue }
            var row = Session(tool: .cursor, key: id, title: shortTitle(chat.title), project: projectName(chat.folder),
                              group: .working, detail: "working", since: chat.updated, target: .cursor(id))
            if let turn = running[id] {
                let turnId = turn["turnId"] as? String ?? id
                let start = min(started[turnId] ?? .distantFuture, date(milliseconds: turn["seenAtMs"]) ?? chat.updated)
                seen[turnId] = start
                row.since = start
                began[id] = start
                if started[turnId] == nil {
                    if let before = endings[session.path]?.ending {
                        earlier[id] = (before.last, true, true)
                    } else {
                        let now = ending(session)
                        earlier[id] = (now?.last, now != nil, false)
                    }
                }
                if let kind = turn["awaiting"] as? String {
                    row.group = .needsYou
                    row.detail = kind == "approval" ? "waiting for approval" : "asked you a question"
                    row.since = max(start, chat.updated)
                }
                row.subagents = running.values.filter { $0["parentSessionId"] as? String == id && $0["awaiting"] == nil }.count
                rows.append(row)
                next[id] = (row, context.now)
                continue
            }
            guard !chat.archived, context.now.timeIntervalSince(chat.updated) < Limits.question else { continue }
            // An entry left in the list says by itself that its turn was stopped. Otherwise the messages decide.
            let cut = turns[id]?["turnStoppedAtMs"] != nil || turns[id]?["turnId"] != nil
            // A reply that was already there before the chat's latest turn tells how an earlier turn ended. With no
            // newer message, this turn was cut off before it could reply. The message itself is compared, as the
            // database's own time also moves when it tidies up. The time the messages were last saved decides only
            // where the earlier message is not surely earlier, or is not known.
            let found = ending(session)
            let old = began[id].flatMap { start in Self.saved(session).map { $0 < start } } ?? false
            let early: Bool
            if let before = earlier[id], before.known {
                early = found.map { $0.last == before.last && (before.sure || old) } ?? false
            } else {
                early = old
            }
            guard let ending = found ?? (cut ? Ending() : nil) else {
                // How the turn ended cannot be read right now. "Done" would be a guess, and would sound. The chat
                // keeps the row it last had for a moment instead, and the trouble is reported.
                problem = problem ?? "session.sqlite could not be read"
                if let last = shown[id], context.now.timeIntervalSince(last.at) < Limits.kept { rows.append(last.row); next[id] = last }
                continue
            }
            let stopped = cut || early || !ending.closed
            // The chat's own time also moves when a prompt is sent, before its turn is listed as running.
            // A turn ended no later than the chat's messages were last saved.
            let end = min(chat.updated, ending.saved ?? chat.updated)
            if let r = ended(row, outcome: stopped ? .stopped : .done, asked: ending.asked, at: end, now: context.now) {
                rows.append(r)
                next[id] = (r, context.now)
            }
        }
        started = seen
        shown = next
        if let problem { throw ReadError(message: problem, rows: rows.isEmpty ? nil : rows) }
        return rows
    }

    /// The list outlives a crash or a quit, so the turn must not be marked stopped, and the service must be alive and still busy.
    private func isRunning(_ turn: [String: Any], _ context: Context, awake: Bool) -> Bool {
        guard turn["turnId"] != nil, turn["turnStoppedAtMs"] == nil, let seen = date(milliseconds: turn["seenAtMs"]) else { return false }
        if let pid = (turn["daemonPid"] as? NSNumber)?.int32Value, context.processes[pid] == nil { return false }
        if let beat = Files.json(context.path(Self.service + "/lifecycle/heartbeat.json")), let at = date(milliseconds: beat["wallMs"]) {
            // The service rewrites this every two seconds. Left alone for a minute, the service is gone,
            // whatever program now has its process id.
            if awake, context.now.timeIntervalSince(at) > 60 { return false }
            if (beat["activeTurns"] as? NSNumber)?.intValue == 0, at.timeIntervalSince(seen) > 10 { return false }
        }
        return true
    }

    private func chat(_ session: URL) -> Chat? {
        let file = session.appendingPathComponent("meta.json")
        guard let modified = Files.stamp(file)?.modified else { return nil }
        if let known = chats[file.path], known.modified == modified { return known.chat }
        guard let meta = Files.json(file), let updated = date(milliseconds: meta["updatedAtMs"]) else { return nil }
        let chat = Chat(title: meta["title"] as? String, folder: (meta["workspacePaths"] as? [String])?.first,
                        updated: updated, archived: meta["isArchived"] as? Bool == true)
        chats[file.path] = (modified, chat)
        return chat
    }

    /// When the chat's messages were last saved.
    private static func saved(_ session: URL) -> Date? {
        let file = session.appendingPathComponent("session.sqlite").path
        return [file, file + "-wal"].compactMap { Files.stamp(URL(fileURLWithPath: $0))?.modified }.max()
    }

    /// A turn that ran to its end closes with a message. One that was cut off does not.
    /// Nil when the chat's messages cannot be read, so the ending is not known.
    private func ending(_ session: URL) -> Ending? {
        let file = session.appendingPathComponent("session.sqlite")
        let stamps = [file.path, file.path + "-wal"].map { Files.stamp(URL(fileURLWithPath: $0)) }
        let stamp = stamps.map { $0.map { "\($0.size) \($0.modified.timeIntervalSince1970)" } ?? "-" }.joined(separator: " ")
        let saved = stamps.compactMap { $0?.modified }.max()
        if let known = endings[session.path], known.stamp == stamp { return known.ending }
        guard let rows = try? Database.query(file, """
            select rowid as number, key, cast(value as text) as message from cursorDiskKV
            where key like 'agentKv:blob:%' and substr(cast(value as text), 1, 8) = '{"role":' order by rowid desc limit 1
            """) else { return nil }
        var ending = Ending(saved: saved)
        ending.last = rows.first.map { "\($0["number"] ?? "") \($0["key"] ?? "")" }
        if let text = rows.first?["message"] as? String, let message = Files.object(Data(text.utf8)), message["role"] as? String == "assistant" {
            let parts = message["content"] as? [[String: Any]] ?? []
            if !parts.contains(where: { $0["type"] as? String == "tool-call" }),
               let last = parts.last(where: { $0["type"] as? String == "text" })?["text"] as? String ?? message["content"] as? String {
                ending.asked = endsWithQuestion(last)
                ending.closed = true
            }
        }
        endings[session.path] = (stamp, ending)
        return ending
    }
}

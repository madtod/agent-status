import Foundation

/// Chats in Cursor's agents window. Cursor keeps a small file of the turns that are running, and marks
/// those that wait for the person. That file also holds prompts and an account id, which are never used.
final class CursorReader {
    private static let turns = "Library/Application Support/Cursor/molten/interrupted-turns.json"
    private static let service = ".grok/agent-host-daemon"

    private struct Chat { let title: String?, folder: String?, updated: Date, archived: Bool }
    private struct Ending { var asked = false, closed = false; var saved: Date? }
    private var chats: [String: (modified: Date, chat: Chat)] = [:]
    private var endings: [String: (stamp: String, ending: Ending)] = [:]
    /// When each running turn was first recorded, by turn id.
    private var started: [String: Date] = [:]
    /// Since when the list of running turns has been absent while chats were running.
    private var missingSince: Date?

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
        let running = turns.filter { isRunning($0.value, context) }
        var seen: [String: Date] = [:]
        var rows: [Session] = []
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
                if let kind = turn["awaiting"] as? String {
                    row.group = .needsYou
                    row.detail = kind == "approval" ? "waiting for approval" : "asked you a question"
                    row.since = max(start, chat.updated)
                }
                row.subagents = running.values.filter { $0["parentSessionId"] as? String == id && $0["awaiting"] == nil }.count
                rows.append(row)
                continue
            }
            guard !chat.archived, context.now.timeIntervalSince(chat.updated) < Limits.question else { continue }
            let ending = ending(session)
            let stopped = turns[id]?["turnStoppedAtMs"] != nil || turns[id]?["turnId"] != nil || !ending.closed
            // The chat's own time also moves when a prompt is sent, before its turn is listed as running.
            // A turn ended no later than the chat's messages were last saved.
            let end = min(chat.updated, ending.saved ?? chat.updated)
            if let r = ended(row, outcome: stopped ? .stopped : .done, asked: ending.asked, at: end, now: context.now) { rows.append(r) }
        }
        started = seen
        return rows
    }

    /// The list outlives a crash or a quit, so the service must be alive and still busy.
    private func isRunning(_ turn: [String: Any], _ context: Context) -> Bool {
        guard turn["turnId"] != nil, let seen = date(milliseconds: turn["seenAtMs"]) else { return false }
        if let pid = (turn["daemonPid"] as? NSNumber)?.int32Value, context.processes[pid] == nil { return false }
        if let beat = Files.json(context.path(Self.service + "/lifecycle/heartbeat.json")),
           (beat["activeTurns"] as? NSNumber)?.intValue == 0, let at = date(milliseconds: beat["wallMs"]),
           at.timeIntervalSince(seen) > 10 { return false }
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

    /// A turn that ran to its end closes with a message. One that was cut off does not.
    private func ending(_ session: URL) -> Ending {
        let file = session.appendingPathComponent("session.sqlite")
        let stamps = [file.path, file.path + "-wal"].map { Files.stamp(URL(fileURLWithPath: $0)) }
        let stamp = stamps.map { $0.map { "\($0.size) \($0.modified.timeIntervalSince1970)" } ?? "-" }.joined(separator: " ")
        let saved = stamps.compactMap { $0?.modified }.max()
        if let known = endings[session.path], known.stamp == stamp { return known.ending }
        // A chat that cannot be read right now keeps the ending it last had; one never read counts as done rather than as cut off.
        guard let rows = try? Database.query(file, """
            select cast(value as text) as message from cursorDiskKV
            where key like 'agentKv:blob:%' and substr(cast(value as text), 1, 8) = '{"role":' order by rowid desc limit 1
            """) else { return endings[session.path]?.ending ?? Ending(closed: true, saved: saved) }
        var ending = Ending(saved: saved)
        if let text = rows.first?["message"] as? String, let message = Files.object(Data(text.utf8)), message["role"] as? String == "assistant" {
            let parts = message["content"] as? [[String: Any]] ?? []
            if !parts.contains(where: { $0["type"] as? String == "tool-call" }),
               let last = parts.last(where: { $0["type"] as? String == "text" })?["text"] as? String ?? message["content"] as? String {
                ending = Ending(asked: endsWithQuestion(last), closed: true, saved: saved)
            }
        }
        endings[session.path] = (stamp, ending)
        return ending
    }
}

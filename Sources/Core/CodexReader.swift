import Foundation

/// Codex lists its chats in a database and logs each turn as it happens.
/// The log says when a turn starts and ends, and which permission requests are still open.
final class CodexReader {
    struct Turn {
        var running = false
        var started: Date?, finished: Date?
        var outcome = Outcome.done
        var asked = false
        var youApprove = false
        /// When Codex put a question card up that has had no answer yet. Codex carries on working meanwhile.
        var question: Date?
        /// Calls without a result yet, in order.
        var open: [(id: String, name: String, asksPermission: Bool, asksInput: Bool)] = []
    }
    private struct Log { var offset: UInt64 = 0; var file: UInt64 = 0; var size: UInt64 = 0; var modified: Date?; var turn = Turn(); var usage: [Usage] = [] }
    /// The plan limits, from whichever log recorded them last.
    private(set) var usage: [Usage] = []
    private var logs: [String: Log] = [:]

    func read(_ context: Context) throws -> [Session] {
        let home = context.path(".codex")
        guard Files.exists(home), let state = Files.newestVersion(in: home, prefix: "state_") else { return [] }
        // Any recent chat will do, also background ones: the limits are the account's.
        for log in try Database.query(state, "select rollout_path from threads order by updated_at_ms desc limit 3", []) {
            if let path = log["rollout_path"] as? String { _ = follow(URL(fileURLWithPath: path)) }
        }
        let since = String(Int((context.now.timeIntervalSince1970 - Limits.question) * 1000))
        let chats = try Database.query(state, """
            select id, name, title, cwd, rollout_path, updated_at_ms from threads
            where archived = 0 and thread_source = 'user' and updated_at_ms > cast(? as integer)
            order by updated_at_ms desc limit 60
            """, [since])
        let appOpen = context.processes.values.contains {
            $0.hasSuffix("/codex") || $0.contains("/ChatGPT.app/Contents/MacOS/") || $0.contains("/Codex.app/Contents/MacOS/")
        }
        return chats.compactMap { chat in
            guard let id = chat["id"] as? String, let path = chat["rollout_path"] as? String else { return nil }
            let turn = follow(URL(fileURLWithPath: path))
            let updated = date(milliseconds: chat["updated_at_ms"]) ?? context.now
            let name = chat["name"] as? String
            var row = Session(tool: .codex, key: id,
                              title: shortTitle(name?.isEmpty == false ? name : chat["title"] as? String),
                              project: projectName(chat["cwd"] as? String),
                              group: .working, detail: "thinking", since: turn.started ?? updated, target: .codex(id))
            guard turn.running else {
                guard let end = turn.finished else { return nil }
                return ended(row, outcome: turn.outcome, asked: turn.asked, at: end, now: context.now)
            }
            // Codex was closed in the middle of a turn.
            guard appOpen else { return ended(row, outcome: .stopped, asked: false, at: updated, now: context.now) }
            if turn.open.contains(where: \.asksInput) || turn.question != nil {
                row.group = .needsYou; row.detail = "waiting for your answer"; row.since = turn.question ?? updated
            } else if turn.youApprove && turn.open.contains(where: \.asksPermission) {
                row.group = .needsYou; row.detail = "waiting for approval"; row.since = updated
            } else {
                row.detail = activity(turn.open.last?.name)
            }
            row.subagents = runningSubagents(of: id, state, home)
            return row
        }
    }

    private func runningSubagents(of id: String, _ state: URL, _ home: URL) -> Int {
        let children = (try? Database.query(state, """
            select t.rollout_path from thread_spawn_edges e join threads t on t.id = e.child_thread_id
            where e.parent_thread_id = ? order by t.updated_at_ms desc limit 12
            """, [id])) ?? []
        return children.filter { child in
            guard let path = child["rollout_path"] as? String else { return false }
            return follow(URL(fileURLWithPath: path)).running
        }.count
    }

    /// Reads only what was added to a log since the last look.
    func follow(_ url: URL) -> Turn {
        var log = logs[url.path] ?? Log()
        // A log that is gone says nothing any more; what was read from it must not stay on show.
        guard let stamp = Files.stamp(url) else { logs[url.path] = nil; return Turn() }
        let size = stamp.size
        // Shorter, another file under the same name, or changed without growing (a log only ever grows):
        // it was rewritten, so it is read afresh.
        let rewritten = size == log.size && log.modified != nil && log.modified != stamp.modified
        if size < log.offset || (log.file != 0 && log.file != stamp.id) || rewritten { log = Log() }
        log.file = stamp.id; log.size = size; log.modified = stamp.modified
        guard size > log.offset else { return log.turn }
        let data: Data
        if log.offset == 0 {
            // First look: start at the newest turn instead of reading the whole history.
            guard let all = try? Data(contentsOf: url, options: .mappedIfSafe) else { return log.turn }
            var start = all.startIndex
            if let mark = all.range(of: Data(#""type":"task_started""#.utf8), options: .backwards) {
                start = all[..<mark.lowerBound].lastIndex(of: 0x0A).map { $0 + 1 } ?? all.startIndex
            }
            data = all[start...]
            log.offset = UInt64(start - all.startIndex)
        } else {
            guard let handle = try? FileHandle(forReadingFrom: url) else { return log.turn }
            defer { try? handle.close() }
            try? handle.seek(toOffset: log.offset)
            guard let added = try? handle.readToEnd() else { return log.turn }
            data = added
        }
        // Keep a half-written last line for next time.
        guard let last = data.lastIndex(of: 0x0A) else { logs[url.path] = log; return log.turn }
        for line in data[data.startIndex...last].split(separator: 0x0A) {
            Self.apply(line, to: &log.turn)
            if let found = Self.limits(line) { log.usage = found }
        }
        if let read = log.usage.first?.read, read >= usage.first?.read ?? .distantPast { usage = log.usage }
        log.offset += UInt64(last + 1 - data.startIndex)
        logs[url.path] = log
        return log.turn
    }

    static func limits(_ line: Data) -> [Usage]? {
        guard line.range(of: Data(#""rate_limits""#.utf8)) != nil, let entry = Files.object(line),
              let payload = entry["payload"] as? [String: Any], payload["type"] as? String == "token_count",
              let limits = payload["rate_limits"] as? [String: Any], let read = date(iso: entry["timestamp"] as? String) else { return nil }
        let found = Usage.codex(limits, read: read)
        return found.isEmpty ? nil : found
    }

    private static let markers = ["task_started", "task_complete", "turn_aborted", "turn_context", "_call", #""role":"user""#].map { Data($0.utf8) }

    static func apply(_ line: Data, to turn: inout Turn) {
        guard markers.contains(where: { line.range(of: $0) != nil }), let entry = Files.object(line),
              let payload = entry["payload"] as? [String: Any] else { return }
        let at = date(iso: entry["timestamp"] as? String)
        if entry["type"] as? String == "turn_context" {
            turn.youApprove = payload["approvals_reviewer"] as? String == "user"
            return
        }
        guard let kind = payload["type"] as? String else { return }
        switch kind {
        case "task_started":
            turn = Turn(running: true, started: at, youApprove: turn.youApprove)
        case "task_complete":
            turn.running = false; turn.finished = at; turn.open = []
            let failed = payload["error"] != nil && !(payload["error"] is NSNull)
            turn.outcome = failed ? .failed : .done
            // A question card still open when the turn ends is a question all the same.
            turn.asked = turn.question != nil || endsWithQuestion(payload["last_agent_message"] as? String ?? "")
        case "turn_aborted":
            turn.running = false; turn.finished = at; turn.open = []; turn.outcome = .stopped; turn.asked = false
        case "message":
            // What the person types while a turn runs, an answer to a question card included, is filed as a user
            // message. So is context that Codex adds by itself, which answers nothing.
            guard payload["role"] as? String == "user" else { return }
            let kinds = (payload["internal_chat_message_metadata_passthrough"] as? [String: Any])?["content_item_kinds"] as? [String]
            if kinds?.contains(where: { $0.hasPrefix("user.") }) ?? true { turn.question = nil }
        default:
            guard let id = payload["call_id"] as? String else { return }
            if kind.hasSuffix("call_output") {
                turn.open.removeAll { $0.id == id }
            } else if kind.hasSuffix("_call") {
                let name = payload["name"] as? String ?? kind
                let input = payload["input"] as? String ?? payload["arguments"] as? String ?? ""
                let asks = input.contains("permissions__request_permissions") || input.contains("require_escalated")
                    || name.contains("request_permissions")
                let inner = name == "exec" && input.contains("apply_patch") ? "apply_patch" : name
                // This one returns at once and leaves its card open, so no open call shows that it is waiting.
                if name == "request_user_input_async" { turn.question = at ?? Date() }
                turn.open.append((id, inner, asks, name == "request_user_input"))
            }
        }
    }
}

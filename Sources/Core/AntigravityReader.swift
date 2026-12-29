import Foundation

/// Antigravity keeps a list of conversations and one small database of steps per conversation.
/// A step is stored as "waiting" for as long as its approval prompt is open.
final class AntigravityReader {
    static let waitingStep = 9
    /// The app and its separate editor use the same layout in two folders.
    private static let folders = [(".gemini/antigravity", "com.google.antigravity"), (".gemini/antigravity-ide", "com.google.antigravity-ide")]

    private typealias Last = (activity: String?, asked: Bool, failed: Bool)
    private var steps: [String: (size: UInt64, modified: Date, last: Last)] = [:]
    /// Whether each running conversation was waiting when its steps could last be read, and when that was.
    private var waiting: [String: (value: Bool, at: Date)] = [:]

    func read(_ context: Context) throws -> [Session] {
        let appOpen = context.processes.values.contains { $0.contains("/Antigravity") }
        var rows: [Session] = [], problem: String?
        func note(_ error: Error) { problem = problem ?? (error as? ReadError)?.message ?? error.localizedDescription }
        for (path, app) in Self.folders {
            let folder = context.path(path)
            let list = folder.appendingPathComponent("conversation_summaries.db")
            guard Files.exists(list) else { continue }
            let all: [Database.Row]
            // The app and its editor are read apart, so one unreadable list does not hide the other's conversations.
            do {
                all = try Database.query(list, """
                    select conversation_id, title, workspace_uris, status, last_modified_time, last_user_input_time,
                           parent_conversation_id, nesting_depth, killed
                    from conversation_summaries order by last_modified_time desc limit 80
                    """)
            } catch { note(error); continue }
            func text(_ row: Database.Row, _ key: String) -> String { row[key] as? String ?? "" }
            func running(_ row: Database.Row) -> Bool {
                let status = text(row, "status")
                return status.hasSuffix("_RUNNING") || status.hasSuffix("_BUSY") || status.hasSuffix("_CANCELING")
            }
            for chat in all where (chat["nesting_depth"] as? NSNumber)?.intValue ?? 0 == 0 {
                let id = text(chat, "conversation_id")
                guard !id.isEmpty, let changed = date(iso: text(chat, "last_modified_time")),
                      context.now.timeIntervalSince(changed) < Limits.question else { continue }
                var row = Session(tool: .antigravity, key: id, title: shortTitle(text(chat, "title")),
                                  project: projectName(Self.workspace(text(chat, "workspace_uris"))),
                                  group: .working, detail: "thinking",
                                  since: date(iso: text(chat, "last_user_input_time")) ?? changed, target: .app(app))
                let last = lastStep(folder, id)
                guard running(chat) && appOpen else {
                    let stopped = running(chat) || (chat["killed"] as? NSNumber)?.boolValue == true
                    let outcome: Outcome = stopped ? .stopped : last.failed ? .failed : .done
                    if let r = ended(row, outcome: outcome, asked: last.asked, at: changed, now: context.now) { rows.append(r) }
                    continue
                }
                // One unreadable conversation must not hide the others. It keeps the state it last had, but only
                // for a moment: an approval answered since must not stay on show.
                let key = folder.path + "/" + id
                do { waiting[key] = (try isWaiting(folder, id), context.now) } catch { note(error) }
                if let known = waiting[key], known.value, context.now.timeIntervalSince(known.at) < Limits.kept {
                    row.group = .needsYou; row.detail = "waiting for approval"; row.since = changed
                } else {
                    row.detail = last.activity ?? "thinking"
                }
                row.subagents = all.filter { text($0, "parent_conversation_id") == id && running($0) }.count
                rows.append(row)
            }
        }
        if let problem { throw ReadError(message: problem, rows: rows.isEmpty ? nil : rows) }
        return rows
    }

    private func isWaiting(_ folder: URL, _ id: String) throws -> Bool {
        let steps = folder.appendingPathComponent("conversations/\(id).db")
        guard Files.exists(steps) else { return false }
        return try Database.query(steps, "select status from steps order by idx desc limit 12")
            .contains { ($0["status"] as? NSNumber)?.intValue == Self.waitingStep }
    }

    static func workspace(_ list: String) -> String? {
        let uris = (try? JSONSerialization.jsonObject(with: Data(list.utf8))) as? [String]
        return uris?.first.flatMap { URL(string: $0)?.path }
    }

    private func lastStep(_ folder: URL, _ id: String) -> Last {
        let log = folder.appendingPathComponent("brain/\(id)/.system_generated/logs/transcript.jsonl")
        guard let stamp = Files.stamp(log) else { return (nil, false, false) }
        if let known = steps[log.path], known.size == stamp.size, known.modified == stamp.modified { return known.last }
        let last = Self.lastStep(in: log)
        steps[log.path] = (stamp.size, stamp.modified, last)
        return last
    }

    private static func lastStep(in log: URL) -> Last {
        for line in Files.tail(log, bytes: 1 << 19).reversed() {
            guard let step = Files.object(line), let kind = step["type"] as? String else { continue }
            if kind == "ERROR_MESSAGE" { return (nil, false, true) }
            if kind == "USER_INPUT" { return (nil, false, false) }
            guard kind == "PLANNER_RESPONSE" else { continue }
            let call = (step["tool_calls"] as? [[String: Any]])?.last?["name"] as? String
            if let call { return (activity(call), false, false) }
            return (nil, endsWithQuestion(step["content"] as? String ?? ""), false)
        }
        return (nil, false, false)
    }
}

import Foundation

/// Claude writes one small file per open session (`busy`, `waiting` or `idle`), the app keeps
/// a record per session (title, archived), and the transcript says how the last turn ended.
final class ClaudeReader {
    struct Ending { var activity: String?; var outcome = Outcome.done; var asked = false }
    private var endings: [String: (size: UInt64, modified: Date, ending: Ending)] = [:]
    private var transcripts: [String: URL] = [:]
    private var records: [String: (modified: Date, record: [String: Any])] = [:]

    func read(_ context: Context) throws -> [Session] {
        let records = desktopRecords(context)
        var rows: [Session] = [], open = Set<String>()
        // A session picked up again by a second program has two files for a while; the one that changed last is shown.
        let files = Files.list(context.path(".claude/sessions")).filter { $0.pathExtension == "json" }.compactMap(Files.json)
        func changed(_ live: [String: Any]) -> Double { (live["statusUpdatedAt"] as? NSNumber)?.doubleValue ?? 0 }
        for live in files.sorted(by: { changed($0) > changed($1) }) {
            guard let id = live["sessionId"] as? String, let pid = (live["pid"] as? NSNumber)?.int32Value,
                  Self.isRunning(live, pid, context), open.insert(id).inserted else { continue }
            let record = records[id]
            if record?["isArchived"] as? Bool == true { continue }
            // A session nobody has typed into yet has nothing to show.
            guard let prompted = date(milliseconds: live["promptedAt"]) else { continue }
            let changed = date(milliseconds: live["statusUpdatedAt"]) ?? prompted
            var row = Session(tool: .claude, key: id,
                              title: shortTitle(record?["title"] as? String ?? live["name"] as? String),
                              project: projectName(live["cwd"] as? String),
                              group: .working, detail: "thinking", since: prompted,
                              target: .claude(record?["record"] as? String))
            let status = live["status"] as? String
            if status == "idle" {
                let end = ending(id, context)
                if let r = ended(row, outcome: end.outcome, asked: end.asked, at: changed, now: context.now) { rows.append(r) }
                continue
            }
            if status == "waiting" {
                row.group = .needsYou
                row.since = changed
                let reason = (live["waitingFor"] as? String ?? "").lowercased()
                row.detail = reason.contains("permission") || reason.contains("approv") ? "waiting for approval"
                    : reason.contains("input") ? "waiting for your answer" : "waiting for you"
            } else {
                row.detail = ending(id, context).activity ?? "thinking"
            }
            row.subagents = runningSubagents(id, context)
            rows.append(row)
        }
        // Sessions the app has closed since they finished.
        for (id, record) in records where !open.contains(id) && record["isArchived"] as? Bool != true {
            guard let last = date(milliseconds: record["lastActivityAt"]),
                  context.now.timeIntervalSince(last) < Limits.question,
                  (record["completedTurns"] as? NSNumber)?.intValue ?? 0 > 0 else { continue }
            let row = Session(tool: .claude, key: id, title: shortTitle(record["title"] as? String),
                              project: projectName(record["cwd"] as? String), group: .finished, detail: "done", since: last,
                              target: .claude(record["record"] as? String))
            let end = ending(id, context)
            let at = date(milliseconds: record["lastTurnEdgeAt"]) ?? last
            if let r = ended(row, outcome: end.outcome, asked: end.asked, at: at, now: context.now) { rows.append(r) }
        }
        return rows
    }

    /// A session file outlives a crash, and macOS hands its process id to another program later.
    /// The start time Claude recorded settles whose id it is; without one, the program must at least be Claude.
    static func isRunning(_ live: [String: Any], _ pid: Int32, _ context: Context) -> Bool {
        guard let path = context.processes[pid] else { return false }
        guard let recorded = start(live["procStart"] as? String), let actual = context.started(pid) else {
            return path.lowercased().contains("claude")
        }
        // Claude writes the time without its zone, so a gap of whole quarter hours is the zone, not another program.
        let gap = abs(actual.timeIntervalSince(recorded)), odd = gap.truncatingRemainder(dividingBy: 900)
        return gap < 15 * 3600 && min(odd, 900 - odd) <= 2
    }

    private static let startParser: DateFormatter = {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return parser
    }()

    /// Reads a start time written like `Tue Dec 29 13:36:01 2026`.
    static func start(_ text: String?) -> Date? {
        guard let text else { return nil }
        return startParser.date(from: text.split(separator: " ").joined(separator: " "))
    }

    private func desktopRecords(_ context: Context) -> [String: [String: Any]] {
        var result: [String: [String: Any]] = [:]
        let base = context.path("Library/Application Support/Claude/claude-code-sessions")
        for account in Files.list(base) {
            for workspace in Files.list(account) {
                for file in Files.list(workspace) where file.lastPathComponent.hasPrefix("local_") && file.pathExtension == "json" {
                    // These files are large and rarely change, so each is parsed once per change.
                    guard let modified = Files.stamp(file)?.modified else { continue }
                    if records[file.path]?.modified != modified {
                        guard let all = Files.json(file) else { continue }
                        let keep = ["cliSessionId", "title", "cwd", "isArchived", "lastActivityAt", "lastTurnEdgeAt", "completedTurns"]
                        var record = all.filter { keep.contains($0.key) }
                        record["record"] = file.deletingPathExtension().lastPathComponent
                        records[file.path] = (modified, record)
                    }
                    if let record = records[file.path]?.record, let id = record["cliSessionId"] as? String { result[id] = record }
                }
            }
        }
        return result
    }

    private func transcript(_ id: String, _ context: Context) -> URL? {
        if let known = transcripts[id], Files.exists(known) { return known }
        for project in Files.list(context.path(".claude/projects")) {
            let file = project.appendingPathComponent(id + ".jsonl")
            if Files.exists(file) { transcripts[id] = file; return file }
        }
        return nil
    }

    private func ending(_ id: String, _ context: Context) -> Ending {
        guard let file = transcript(id, context), let stamp = Files.stamp(file) else { return Ending() }
        if let known = endings[id], known.size == stamp.size, known.modified == stamp.modified { return known.ending }
        var found: Ending?
        for bytes: UInt64 in [1 << 19, 1 << 23] where found == nil {
            found = Self.ending(of: Files.tail(file, bytes: bytes))
        }
        let result = found ?? Ending()
        endings[id] = (stamp.size, stamp.modified, result)
        return result
    }

    /// Walks back from the newest line to the last thing Claude said or did.
    static func ending(of lines: [Data]) -> Ending? {
        let assistant = Data(#""type":"assistant""#.utf8), user = Data(#""type":"user""#.utf8)
        var result = Ending(), sawStep = false
        for line in lines.reversed() where line.range(of: assistant) != nil || line.range(of: user) != nil {
            guard let entry = Files.object(line), entry["isSidechain"] as? Bool != true, entry["isMeta"] as? Bool != true,
                  let kind = entry["type"] as? String, kind == "assistant" || kind == "user",
                  let message = entry["message"] as? [String: Any] else { continue }
            let parts = message["content"] as? [[String: Any]] ?? []
            if kind == "user" {
                let text = message["content"] as? String ?? parts.compactMap { $0["text"] as? String }.first
                if let text {
                    if text.hasPrefix("[Request interrupted") { result.outcome = .stopped }
                    return result
                }
                sawStep = true // a tool result: Claude is thinking about it
                continue
            }
            if entry["isApiErrorMessage"] as? Bool == true { result.outcome = .failed; return result }
            if let text = parts.last(where: { $0["type"] as? String == "text" })?["text"] as? String {
                result.asked = endsWithQuestion(text)
                return result
            }
            if let call = parts.last(where: { $0["type"] as? String == "tool_use" }) {
                if !sawStep { result.activity = activity(call["name"] as? String) }
                return result
            }
        }
        return nil
    }

    /// Subagents whose own transcript is recent and has not reached its final message or been stopped.
    private func runningSubagents(_ id: String, _ context: Context) -> Int {
        guard let file = transcript(id, context) else { return 0 }
        let folder = file.deletingPathExtension().appendingPathComponent("subagents")
        return Files.list(folder).filter { url in
            guard url.pathExtension == "jsonl", let stamp = Files.stamp(url),
                  context.now.timeIntervalSince(stamp.modified) < 600 else { return false }
            let last = Files.tail(url, bytes: 1 << 18).reversed().lazy.compactMap(Files.object)
                .first { $0["type"] as? String == "assistant" || $0["type"] as? String == "user" }
            let message = last?["message"] as? [String: Any]
            if last?["type"] as? String == "assistant" { return message?["stop_reason"] as? String != "end_turn" }
            // A stopped one ends with a note instead of a final message.
            let parts = message?["content"] as? [[String: Any]]
            return (parts?.first?["text"] as? String)?.hasPrefix("[Request interrupted") != true
        }.count
    }
}

import Foundation
import SQLite3

// Replays the states recorded in the live check of 29 December 2026, using made-up sessions in a temporary folder.
var failures = 0, passed = 0
func expect(_ name: String, _ ok: Bool, _ got: Any = "") {
    if ok { passed += 1 } else { failures += 1; print("FAIL", name, got) }
}

final class Home {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("agent-status-checks-" + UUID().uuidString)
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    var processes: [Int32: String] = [
        10: "/x/claude.app/Contents/MacOS/claude", 20: "/Applications/ChatGPT.app/Contents/Resources/codex",
        30: "/Applications/Antigravity.app/Contents/MacOS/Antigravity", 40: "/u/.grok/agent-host-daemon/grok-agents",
    ]
    /// When each made-up program started; empty means macOS gave no answer.
    var starts: [Int32: Date] = [:]
    let board = Board()
    deinit { try? FileManager.default.removeItem(at: url) }

    func ms(_ ago: Double) -> Int { Int((now.timeIntervalSince1970 - ago) * 1000) }
    func iso(_ ago: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(-ago)).replacingOccurrences(of: "Z", with: ".123Z") }
    func write(_ path: String, _ text: String, append: Bool = false) {
        let file = url.appendingPathComponent(path)
        try! FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // An append adds to the same file, as the tools do with their logs; anything else replaces it.
        if append, let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try! handle.seekToEnd()
            try! handle.write(contentsOf: Data(text.utf8))
        } else {
            try! text.write(to: file, atomically: true, encoding: .utf8)
        }
    }
    func line(_ o: [String: Any]) -> String { String(data: try! JSONSerialization.data(withJSONObject: o, options: .withoutEscapingSlashes), encoding: .utf8)! + "\n" }
    func sql(_ path: String, _ statements: String) {
        let file = url.appendingPathComponent(path)
        try! FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var db: OpaquePointer?
        sqlite3_open(file.path, &db)
        if sqlite3_exec(db, statements, nil, nil, nil) != SQLITE_OK { print("fixture:", String(cString: sqlite3_errmsg(db))); failures += 1 }
        sqlite3_close(db)
    }
    func read() -> Snapshot { board.read(Context(home: url, now: now, processes: processes, started: { [starts] in starts[$0] })) }

    // Claude
    func claude(_ id: String = "c1", status: String, waitingFor: String? = nil, changed: Double = 60, pid: Int = 10, prompted: Bool = true, procStart: String? = nil) {
        var o: [String: Any] = ["pid": pid, "sessionId": id, "cwd": "/u/Projects/recipe-app/repo", "name": "Fix totals", "status": status, "statusUpdatedAt": ms(changed)]
        if prompted { o["promptedAt"] = ms(300) }
        if let waitingFor { o["waitingFor"] = waitingFor }
        if let procStart { o["procStart"] = procStart }
        write(".claude/sessions/\(pid)-\(id).json", line(o))
    }
    func say(_ kind: String, _ content: Any, extra: [String: Any] = [:], id: String = "c1") {
        write(".claude/projects/p/\(id).jsonl", line(["type": kind, "message": ["content": content]].merging(extra) { $1 }), append: true)
    }
    // Codex
    func codexChat(_ id: String = "x1", source: String = "user", archived: Int = 0) {
        let path = url.appendingPathComponent("logs/\(id).jsonl").path
        sql(".codex/state_5.sqlite", """
            create table if not exists threads(id text, name text, title text, cwd text, rollout_path text, updated_at_ms integer, archived integer, thread_source text);
            create table if not exists thread_spawn_edges(parent_thread_id text, child_thread_id text, status text);
            insert into threads values('\(id)','Add filter','long first message','/u/Projects/photo-tool/worktrees/filter','\(path)',\(ms(30)),\(archived),'\(source)');
            """)
    }
    func log(_ type: String, _ payload: [String: Any], ago: Double = 100, id: String = "x1") {
        write("logs/\(id).jsonl", line(["timestamp": iso(ago), "type": type, "payload": payload]), append: true)
    }
    func codexTurn(_ id: String = "x1", reviewer: String) {
        log("event_msg", ["type": "task_started"], ago: 200, id: id)
        log("turn_context", ["approvals_reviewer": reviewer], id: id)
    }
    // Antigravity
    func anti(status: String, step: Int, folder: String = "antigravity", id: String = "a1", parent: String = "", depth: Int = 0) {
        let at = iso(120).replacingOccurrences(of: "T", with: " ").replacingOccurrences(of: ".123Z", with: ".801398+00:00")
        sql(".gemini/\(folder)/conversation_summaries.db", """
            create table if not exists conversation_summaries(conversation_id text, title text, workspace_uris text, status text, last_modified_time text, last_user_input_time text, parent_conversation_id text, nesting_depth integer, killed integer);
            delete from conversation_summaries where conversation_id='\(id)';
            insert into conversation_summaries values('\(id)','Trip form','["file:///u/My%20Projects/travel-map"]','CASCADE_RUN_STATUS_\(status)','\(at)','\(at)','\(parent)',\(depth),0);
            """)
        sql(".gemini/\(folder)/conversations/\(id).db", "create table if not exists steps(idx integer, status integer); delete from steps; insert into steps values(0,3),(1,\(step));")
    }
    func antiSay(_ o: [String: Any], id: String = "a1") { write(".gemini/antigravity/brain/\(id)/.system_generated/logs/transcript.jsonl", line(o), append: true) }
    // Cursor
    var turns: [String: Any] = [:]
    func cursor(_ id: String = "k1", updated: Double = 60, archived: Bool = false) {
        write(".grok/agent-host-daemon/sessions/\(id)/meta.json", line(["sessionId": id, "title": "Trip map", "updatedAtMs": ms(updated), "isArchived": archived, "workspacePaths": ["/u/Projects/travel-map"]]))
    }
    func cursorTurn(_ id: String = "k1", _ more: [String: Any] = [:]) {
        turns[id] = ["turnId": "t-" + id, "seenAtMs": ms(90), "daemonPid": 40, "authId": "SECRET", "prompts": [["text": "SECRET"]]].merging(more) { $1 }
        cursorTurns()
    }
    func cursorTurns() { write("Library/Application Support/Cursor/molten/interrupted-turns.json", line(turns)) }
    func beat(active: Int, ago: Double = 1) { write(".grok/agent-host-daemon/lifecycle/heartbeat.json", line(["activeTurns": active, "wallMs": ms(ago)])) }
    func cursorSay(_ role: String, _ parts: [[String: Any]], id: String = "k1", saved: Double = 60) {
        let text = "{\"role\":\"\(role)\",\"content\":" + String(data: try! JSONSerialization.data(withJSONObject: parts), encoding: .utf8)! + "}"
        sql(".grok/agent-host-daemon/sessions/\(id)/session.sqlite", """
            create table if not exists cursorDiskKV(key text unique, value blob);
            insert into cursorDiskKV values('agentKv:blob:' || hex(randomblob(8)), cast('\(text.replacingOccurrences(of: "'", with: "''"))' as blob));
            """)
        touch(".grok/agent-host-daemon/sessions/\(id)/session.sqlite", saved)
    }
    /// Sets when a file was last changed, as the made-up `now` is not the real time.
    func touch(_ path: String, _ ago: Double) {
        try! FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-ago)], ofItemAtPath: url.appendingPathComponent(path).path)
    }
    func remove(_ path: String) { try? FileManager.default.removeItem(at: url.appendingPathComponent(path)) }
}

func check(_ name: String, _ build: (Home) -> Void, _ test: (Snapshot, Home) -> Bool) {
    let home = Home(); build(home)
    let s = home.read()
    expect(name, test(s, home), s)
}
func only(_ s: Snapshot, _ g: Group, _ detail: String) -> Bool { s.problems.isEmpty && s.sessions.count == 1 && s.sessions[0].group == g && s.sessions[0].detail == detail }

@main struct Checks {
    static func main() {
        text(); claude(); codex(); antigravity(); cursor(); chatgpt(); usage(); alerts(); targets(); together(); databases(); keeping(); warnings(); pins()
        print(failures == 0 ? "PASS: \(passed) checks" : "\(failures) of \(passed + failures) checks failed")
        exit(failures == 0 ? 0 : 1)
    }

    static func text() {
        for q in ["Shall I start?", "Done.\n\n**Want me to commit?**", "Ready? \n", "Go ahead (yes?)", "Продължавам ли?"] { expect("question: \(q)", endsWithQuestion(q)) }
        for q in ["Done.", "Why? Because it was late.", "", "Is it ok? Yes.\n"] { expect("not a question: \(q)", !endsWithQuestion(q)) }
        expect("project", projectName("/u/Projects/recipe-app/repo") == "recipe-app" && projectName("/u/recipe-app/worktrees/a") == "recipe-app" && projectName("/u/app/.claude/worktrees/a") == "app" && projectName(nil) == "no folder" && projectName("/u/Documents/Codex/2026-12-28/run-this") == "no project")
        expect("title", shortTitle("  First line\nsecond") == "First line" && shortTitle("") == "Untitled session" && shortTitle(String(repeating: "a", count: 200)).count == 90)
        expect("activity", activity("Bash") == "running a command" && activity("exec_command") == "running a command" && activity("Edit") == "editing files" && activity("Read") == "reading files" && activity(nil) == "thinking")
        expect("nonsense time is left out", date(milliseconds: NSNumber(value: 1e300)) == nil && date(milliseconds: NSNumber(value: 1e15)) == nil
            && date(milliseconds: NSNumber(value: 1_800_000_000_000)) == Date(timeIntervalSince1970: 1_800_000_000) && date(milliseconds: NSNumber(value: 1_800_000_000)) == Date(timeIntervalSince1970: 1_800_000_000))
        expect("elapsed time always fits", elapsed(since: Date(timeIntervalSince1970: 1e297), now: Date()) == 0 && elapsed(since: Date(timeIntervalSince1970: -1e297), now: Date()) == 4_000_000_000
            && elapsed(since: Date(timeIntervalSince1970: 100), now: Date(timeIntervalSince1970: 160.9)) == 60)
        expect("nine-digit time", date(iso: "2026-12-28 22:38:50.801398123+00:00") == date(iso: "2026-12-28T22:38:50Z") && date(iso: "junk") == nil)
    }

    static func claude() {
        check("claude working", { $0.claude(status: "busy"); $0.say("user", "hi"); $0.say("assistant", [["type": "tool_use", "name": "Bash"]]) }) { s, h in
            only(s, .working, "running a command") && s.sessions[0].project == "recipe-app" && s.sessions[0].since == h.now.addingTimeInterval(-300) }
        check("claude thinking after a step", { $0.claude(status: "busy"); $0.say("assistant", [["type": "tool_use", "name": "Bash"]]); $0.say("user", [["type": "tool_result"]]) }) { s, _ in only(s, .working, "thinking") }
        check("claude question card", { $0.claude(status: "waiting", waitingFor: "input needed", changed: 45) }) { s, h in
            only(s, .needsYou, "waiting for your answer") && s.sessions[0].since == h.now.addingTimeInterval(-45) }
        check("claude permission prompt", { $0.claude(status: "waiting", waitingFor: "permission prompt") }) { s, _ in only(s, .needsYou, "waiting for approval") }
        check("claude unknown wait", { $0.claude(status: "waiting") }) { s, _ in only(s, .needsYou, "waiting for you") }
        check("claude done", { $0.claude(status: "idle"); $0.say("assistant", [["type": "text", "text": "All done."]]) }) { s, _ in only(s, .finished, "done") }
        check("claude asked in chat", { $0.claude(status: "idle", changed: 7200); $0.say("assistant", [["type": "text", "text": "Shall I commit?"]]) }) { s, _ in only(s, .needsYou, "asked you a question") }
        check("claude old question answered since", { $0.claude(status: "idle"); $0.say("assistant", [["type": "text", "text": "Ok?"]]); $0.say("user", "yes"); $0.say("assistant", [["type": "text", "text": "Done."]]) }) { s, _ in only(s, .finished, "done") }
        check("claude question too old", { $0.claude(status: "idle", changed: 90000); $0.say("assistant", [["type": "text", "text": "Ok?"]]) }) { s, _ in s.sessions.isEmpty }
        check("claude done too long ago", { $0.claude(status: "idle", changed: 90000); $0.say("assistant", [["type": "text", "text": "Done."]]) }) { s, _ in s.sessions.isEmpty }
        check("claude stopped", { $0.claude(status: "idle"); $0.say("assistant", [["type": "text", "text": "Ok?"]]); $0.say("user", [["type": "text", "text": "[Request interrupted by user]"]]) }) { s, _ in only(s, .finished, "stopped") }
        check("claude error", { $0.claude(status: "idle"); $0.say("assistant", [["type": "text", "text": "API Error"]], extra: ["isApiErrorMessage": true]) }) { s, _ in only(s, .finished, "stopped with an error") }
        check("claude crashed session file", { $0.claude(status: "busy", pid: 99) }) { s, _ in s.sessions.isEmpty }
        check("claude never used", { $0.claude(status: "idle", prompted: false) }) { s, _ in s.sessions.isEmpty }
        check("claude nonsense time", { h in
            h.write(".claude/sessions/10-c1.json", h.line(["pid": 10, "sessionId": "c1", "status": "busy", "promptedAt": 1e300, "statusUpdatedAt": 1e300]))
        }) { s, _ in s.sessions.isEmpty && s.problems.isEmpty }
        // A crashed session's file stays, and its process id goes to another program later.
        let recorded = "Tue Dec 29 13:36:01 2026", began = ClaudeReader.start(recorded) ?? .distantPast
        expect("start time is read", began == date(iso: "2026-12-29T13:36:01Z") && ClaudeReader.start("Tue Dec  1 13:36:01 2026") == date(iso: "2026-12-01T13:36:01Z") && ClaudeReader.start("junk") == nil)
        check("claude same program", { $0.claude(status: "busy", procStart: recorded); $0.starts[10] = began.addingTimeInterval(1) }) { s, _ in s.sessions.count == 1 }
        check("claude start time in another time zone", { $0.claude(status: "busy", procStart: recorded); $0.starts[10] = began.addingTimeInterval(7200) }) { s, _ in s.sessions.count == 1 }
        check("claude process id reused", { $0.claude(status: "busy", procStart: recorded); $0.starts[10] = began.addingTimeInterval(4000) }) { s, _ in s.sessions.isEmpty }
        check("claude run by node", { $0.processes[50] = "/opt/homebrew/bin/node"; $0.claude(status: "busy", pid: 50, procStart: recorded); $0.starts[50] = began }) { s, _ in s.sessions.count == 1 }
        check("other program without a start time", { $0.processes[50] = "/opt/homebrew/bin/node"; $0.claude(status: "busy", pid: 50) }) { s, _ in s.sessions.isEmpty }
        check("claude log rewritten at the same size", { h in
            h.claude(status: "idle"); h.say("assistant", [["type": "text", "text": "Shall I go on?"]]); _ = h.read()
            let size = (try! Data(contentsOf: h.url.appendingPathComponent(".claude/projects/p/c1.jsonl"))).count
            var other = h.line(["type": "assistant", "message": ["content": [["type": "text", "text": "All done."]]]])
            while other.utf8.count < size { other = " " + other }
            h.write(".claude/projects/p/c1.jsonl", other); h.touch(".claude/projects/p/c1.jsonl", 5)
        }) { s, _ in only(s, .finished, "done") }
        check("claude session in two files: the newer one counts", { h in
            h.processes[11] = "/x/claude.app/Contents/MacOS/claude"
            h.claude(status: "busy", changed: 5, pid: 10); h.claude(status: "idle", changed: 300, pid: 11); h.say("user", "hi")
        }) { s, _ in only(s, .working, "thinking") }
        check("claude session in two files: the older one is dropped", { h in
            h.processes[11] = "/x/claude.app/Contents/MacOS/claude"
            h.claude(status: "busy", changed: 300, pid: 10); h.claude(status: "idle", changed: 5, pid: 11); h.say("assistant", [["type": "text", "text": "Done."]])
        }) { s, _ in only(s, .finished, "done") }
        check("claude closed by the app", { h in
            h.write("Library/Application Support/Claude/claude-code-sessions/a/b/local_1.json", h.line(["cliSessionId": "c9", "title": "Notes", "cwd": "/u/docs", "lastActivityAt": h.ms(600), "completedTurns": 2]))
            h.write("Library/Application Support/Claude/claude-code-sessions/a/b/local_2.json", h.line(["cliSessionId": "c8", "title": "Old", "cwd": "/u/docs", "lastActivityAt": h.ms(600), "completedTurns": 2, "isArchived": true]))
        }) { s, _ in only(s, .finished, "done") && s.sessions[0].title == "Notes" }
        check("claude subagents", { h in
            h.claude(status: "busy"); h.say("user", "hi")
            h.write(".claude/projects/p/c1/subagents/agent-1.jsonl", h.line(["type": "assistant", "message": ["stop_reason": "tool_use"]]))
            h.write(".claude/projects/p/c1/subagents/agent-2.jsonl", h.line(["type": "assistant", "message": ["stop_reason": "end_turn"]]))
            h.write(".claude/projects/p/c1/subagents/agent-3.jsonl", h.line(["type": "user", "message": ["content": [["type": "text", "text": "[Request interrupted by user]"]]]]))
            for n in 1...3 { try! FileManager.default.setAttributes([.modificationDate: h.now.addingTimeInterval(-5)], ofItemAtPath: h.url.appendingPathComponent(".claude/projects/p/c1/subagents/agent-\(n).jsonl").path) }
        }) { s, _ in s.sessions.first?.subagents == 1 }
    }

    static func codex() {
        let ask: [String: Any] = ["type": "custom_tool_call", "call_id": "1", "name": "exec", "input": "await tools.permissions__request_permissions({})"]
        check("codex you approve", { $0.codexChat(); $0.codexTurn(reviewer: "user"); $0.log("response_item", ask) }) { s, _ in only(s, .needsYou, "waiting for approval") && s.sessions[0].project == "photo-tool" && s.sessions[0].title == "Add filter" }
        check("codex automatic reviewer", { $0.codexChat(); $0.codexTurn(reviewer: "auto_review"); $0.log("response_item", ask) }) { s, _ in only(s, .working, "running a command") }
        check("codex answered", { $0.codexChat(); $0.codexTurn(reviewer: "user"); $0.log("response_item", ask); $0.log("response_item", ["type": "custom_tool_call_output", "call_id": "1"]) }) { s, _ in only(s, .working, "thinking") }
        check("codex done", { $0.codexChat(); $0.codexTurn(reviewer: "user"); $0.log("event_msg", ["type": "task_complete", "last_agent_message": "Done."]) }) { s, _ in only(s, .finished, "done") }
        check("codex asked in chat", { $0.codexChat(); $0.codexTurn(reviewer: "user"); $0.log("event_msg", ["type": "task_complete", "last_agent_message": "May I run it?"]) }) { s, _ in only(s, .needsYou, "asked you a question") }
        check("codex failed", { $0.codexChat(); $0.codexTurn(reviewer: "user"); $0.log("event_msg", ["type": "task_complete", "error": ["m": 1]]) }) { s, _ in only(s, .finished, "stopped with an error") }
        check("codex interrupted", { $0.codexChat(); $0.codexTurn(reviewer: "user"); $0.log("event_msg", ["type": "turn_aborted"]) }) { s, _ in only(s, .finished, "stopped") }
        check("codex closed mid-turn", { $0.codexChat(); $0.codexTurn(reviewer: "user"); $0.processes[20] = nil }) { s, _ in only(s, .finished, "stopped") }
        // Codex's question card: the call is answered at once, the card stays up, and the answer comes as a user message.
        func card(_ h: Home, ago: Double = 40) {
            h.log("response_item", ["type": "function_call", "name": "request_user_input_async", "call_id": "q1", "arguments": "{}"], ago: ago)
            h.log("response_item", ["type": "function_call_output", "call_id": "q1", "output": "{\"accepted\":true}"], ago: ago)
        }
        func typed(_ h: Home, _ kinds: [String]?) {
            var message: [String: Any] = ["type": "message", "role": "user", "content": [["type": "input_text", "text": "x"]]]
            if let kinds { message["internal_chat_message_metadata_passthrough"] = ["content_item_kinds": kinds] }
            h.log("response_item", message, ago: 10)
        }
        check("codex question card", { $0.codexChat(); $0.codexTurn(reviewer: "auto_review"); card($0) }) { s, h in
            only(s, .needsYou, "waiting for your answer") && s.sessions[0].since == h.now.addingTimeInterval(-40)
        }
        check("codex question card with work going on", { h in
            h.codexChat(); h.codexTurn(reviewer: "auto_review"); card(h)
            h.log("response_item", ["type": "custom_tool_call", "call_id": "2", "name": "exec", "input": "ls"], ago: 20)
            h.log("response_item", ["type": "custom_tool_call_output", "call_id": "2"], ago: 15); typed(h, ["environments.environment_context"])
        }) { s, _ in only(s, .needsYou, "waiting for your answer") }
        check("codex question card answered", { $0.codexChat(); $0.codexTurn(reviewer: "auto_review"); card($0); typed($0, ["user.text"]) }) { s, _ in only(s, .working, "thinking") }
        check("codex question card answered, older log format", { $0.codexChat(); $0.codexTurn(reviewer: "auto_review"); card($0); typed($0, nil) }) { s, _ in only(s, .working, "thinking") }
        check("codex question card answered while the app was not looking", { h in
            h.codexChat(); h.codexTurn(reviewer: "auto_review"); card(h); _ = h.read(); typed(h, ["user.text"])
        }) { s, _ in only(s, .working, "thinking") }
        check("codex turn ends with its question card open", { h in
            h.codexChat(); h.codexTurn(reviewer: "auto_review"); card(h); h.log("event_msg", ["type": "task_complete", "last_agent_message": "Done."], ago: 5)
        }) { s, _ in only(s, .needsYou, "asked you a question") }
        check("codex next turn clears an old question card", { h in
            h.codexChat(); h.codexTurn(reviewer: "auto_review"); card(h); h.log("event_msg", ["type": "task_complete", "last_agent_message": "Done."], ago: 30)
            h.log("event_msg", ["type": "task_started"], ago: 20)
        }) { s, _ in only(s, .working, "thinking") }
        check("codex log deleted", { h in h.codexChat(); h.codexTurn(reviewer: "user"); _ = h.read(); h.remove("logs/x1.jsonl") }) { s, _ in s.sessions.isEmpty && s.problems.isEmpty }
        check("codex log replaced by another", { h in
            h.codexChat(); h.codexTurn(reviewer: "user"); _ = h.read()
            // The new file ends its turn early and is longer than what was read, so only a fresh read finds the ending.
            h.remove("logs/x1.jsonl")
            h.log("event_msg", ["type": "task_started"], ago: 200); h.log("event_msg", ["type": "task_complete", "last_agent_message": "Done."], ago: 150)
            for _ in 1...8 { h.log("event_msg", ["type": "agent_reasoning", "text": "…"], ago: 140) }
        }) { s, _ in only(s, .finished, "done") }
        check("codex log growing is read from where it stopped", { h in
            h.codexChat(); h.codexTurn(reviewer: "user"); _ = h.read()
            h.log("event_msg", ["type": "task_complete", "last_agent_message": "Done."])
        }) { s, _ in only(s, .finished, "done") }
        check("codex log rewritten in place at the same size", { h in
            h.codexChat(); h.codexTurn(reviewer: "user"); h.log("event_msg", ["type": "agent_reasoning", "text": String(repeating: "a", count: 80)], ago: 150); _ = h.read()
            let file = h.url.appendingPathComponent("logs/x1.jsonl"), size = (try! Data(contentsOf: file)).count
            var text = h.line(["timestamp": h.iso(200), "type": "event_msg", "payload": ["type": "task_started"]])
                + h.line(["timestamp": h.iso(100), "type": "event_msg", "payload": ["type": "task_complete", "last_agent_message": "Done."]])
            text += String(repeating: " ", count: size - text.utf8.count - 1) + "\n"
            let handle = try! FileHandle(forWritingTo: file); try! handle.write(contentsOf: Data(text.utf8)); try! handle.close()
            h.touch("logs/x1.jsonl", 5)
        }) { s, h in only(s, .finished, "done") && (try! Data(contentsOf: h.url.appendingPathComponent("logs/x1.jsonl"))).last == 0x0A }
        check("codex hides reviewer and archived", { $0.codexChat("r", source: "guardian_review"); $0.codexTurn("r", reviewer: "x"); $0.codexChat("z", archived: 1); $0.codexTurn("z", reviewer: "x") }) { s, _ in s.sessions.isEmpty && s.problems.isEmpty }
        // The same reader has to follow a log as it grows, including a half-written line.
        let h = Home(); h.codexChat(); h.codexTurn(reviewer: "user")
        expect("codex follow: working", only(h.read(), .working, "thinking"))
        let full = h.line(["timestamp": h.iso(1), "type": "response_item", "payload": ask]), cut = full.index(full.startIndex, offsetBy: 40)
        h.write("logs/x1.jsonl", String(full[..<cut]), append: true)
        expect("codex follow: half a line", only(h.read(), .working, "thinking"))
        h.write("logs/x1.jsonl", String(full[cut...]), append: true)
        expect("codex follow: prompt opens", only(h.read(), .needsYou, "waiting for approval"))
        h.log("event_msg", ["type": "task_complete", "last_agent_message": "Done."])
        expect("codex follow: finished", only(h.read(), .finished, "done"))
        h.codexTurn(reviewer: "user")
        expect("codex follow: next turn", only(h.read(), .working, "thinking"))
    }

    static func antigravity() {
        check("antigravity waiting", { $0.anti(status: "RUNNING", step: 9) }) { s, h in only(s, .needsYou, "waiting for approval") && s.sessions[0].project == "travel-map" && s.sessions[0].since == h.now.addingTimeInterval(-120) }
        check("antigravity working", { $0.anti(status: "RUNNING", step: 8); $0.antiSay(["type": "PLANNER_RESPONSE", "tool_calls": [["name": "run_command"]]]) }) { s, _ in only(s, .working, "running a command") }
        check("antigravity done", { $0.anti(status: "IDLE", step: 3); $0.antiSay(["type": "PLANNER_RESPONSE", "content": "Done."]) }) { s, _ in only(s, .finished, "done") }
        check("antigravity asked in chat", { $0.anti(status: "IDLE", step: 3); $0.antiSay(["type": "PLANNER_RESPONSE", "content": "Shall I?"]) }) { s, _ in only(s, .needsYou, "asked you a question") }
        check("antigravity error", { $0.anti(status: "IDLE", step: 3); $0.antiSay(["type": "ERROR_MESSAGE"]) }) { s, _ in only(s, .finished, "stopped with an error") }
        check("antigravity closed mid-turn", { $0.anti(status: "RUNNING", step: 9); $0.processes[30] = nil }) { s, _ in only(s, .finished, "stopped") }
        check("antigravity editor folder", { $0.anti(status: "RUNNING", step: 9, folder: "antigravity-ide") }) { s, _ in only(s, .needsYou, "waiting for approval") }
        let junk = "not a database, but long enough to look like a file"
        check("antigravity unreadable conversation keeps the others", { h in
            h.anti(status: "RUNNING", step: 9); h.anti(status: "RUNNING", step: 9, id: "a2")
            h.write(".gemini/antigravity/conversations/a2.db", junk)
        }) { s, _ in s.sessions.count == 2 && s.rows(.needsYou).map(\.key) == ["a1"] && s.rows(.working).map(\.key) == ["a2"] && s.problems.keys.contains(.antigravity) }
        check("antigravity unreadable conversation keeps its last state", { h in
            h.anti(status: "RUNNING", step: 9); h.anti(status: "RUNNING", step: 9, id: "a2"); _ = h.read()
            h.write(".gemini/antigravity/conversations/a2.db", junk)
        }) { s, _ in s.rows(.needsYou).count == 2 && s.problems.keys.contains(.antigravity) }
        check("antigravity unreadable editor list keeps the app's", { h in
            h.anti(status: "RUNNING", step: 9); h.write(".gemini/antigravity-ide/conversation_summaries.db", junk)
        }) { s, _ in s.sessions.count == 1 && s.sessions[0].group == .needsYou && s.problems.keys.contains(.antigravity) }
        check("antigravity unreadable conversation stops counting as waiting after a moment", { h in
            h.anti(status: "RUNNING", step: 9); _ = h.read()
            h.write(".gemini/antigravity/conversations/a1.db", junk); h.now += 11
        }) { s, _ in s.rows(.working).map(\.key) == ["a1"] && s.rows(.needsYou).isEmpty && s.problems.keys.contains(.antigravity) }
        check("antigravity subagent", { $0.anti(status: "RUNNING", step: 8); $0.anti(status: "RUNNING", step: 8, id: "a2", parent: "a1", depth: 1) }) { s, _ in s.sessions.count == 1 && s.sessions[0].subagents == 1 }
    }

    static func cursor() {
        let call: [[String: Any]] = [["type": "text", "text": "Shall I look?"], ["type": "tool-call", "toolName": "Shell"]]
        func said(_ text: String) -> [[String: Any]] { [["type": "reasoning", "text": "x?"], ["type": "text", "text": text]] }
        check("cursor working", { $0.cursor(); $0.cursorTurn(); $0.beat(active: 1) }) { s, h in only(s, .working, "working") && s.sessions[0].title == "Trip map" && s.sessions[0].project == "travel-map" && s.sessions[0].since == h.now.addingTimeInterval(-90) }
        check("cursor waiting for approval", { $0.cursor(); $0.cursorTurn("k1", ["awaiting": "approval"]); $0.cursorSay("assistant", call) }) { s, h in only(s, .needsYou, "waiting for approval") && s.sessions[0].since == h.now.addingTimeInterval(-60) }
        check("cursor waiting for approval, counted as active by the service", { $0.cursor(); $0.cursorTurn("k1", ["awaiting": "approval"]); $0.beat(active: 1) }) { s, _ in only(s, .needsYou, "waiting for approval") }
        check("cursor asked a question", { $0.cursor(); $0.cursorTurn("k1", ["awaiting": "input"]) }) { s, _ in only(s, .needsYou, "asked you a question") }
        check("cursor prompt and account stay out", { $0.cursor(); $0.cursorTurn("k1", ["awaiting": "input"]) }) { s, _ in s.sessions.count == 1 && !"\(s)".contains("SECRET") }
        check("cursor done", { $0.cursor(); $0.cursorTurns(); $0.cursorSay("assistant", said("Done.")) }) { s, _ in only(s, .finished, "done") }
        check("cursor asked in chat", { $0.cursor(); $0.cursorTurns(); $0.cursorSay("assistant", said("Shall I?")) }) { s, _ in only(s, .needsYou, "asked you a question") }
        check("cursor stopped by the person", { $0.cursor(); $0.turns["k1"] = ["turnStoppedAtMs": $0.ms(60)]; $0.cursorTurns(); $0.cursorSay("assistant", said("Half")) }) { s, _ in only(s, .finished, "stopped") }
        check("cursor cut off mid-command", { $0.cursor(); $0.cursorTurns(); $0.cursorSay("assistant", call) }) { s, _ in only(s, .finished, "stopped") }
        check("cursor service gone", { $0.cursor(); $0.cursorTurn("k1", ["awaiting": "approval"]); $0.processes[40] = nil }) { s, _ in only(s, .finished, "stopped") }
        check("cursor service idle", { $0.cursor(); $0.cursorTurn(); $0.beat(active: 0) }) { s, _ in only(s, .finished, "stopped") }
        check("cursor turn newer than the heartbeat", { $0.cursor(); $0.cursorTurn("k1", ["seenAtMs": $0.ms(1)]); $0.beat(active: 0, ago: 2) }) { s, _ in s.sessions.first?.group == .working }
        check("cursor subagent", { $0.cursor(); $0.cursor("task-1"); $0.cursorTurn(); $0.cursorTurn("task-1", ["parentSessionId": "k1"]) }) { s, _ in s.sessions.count == 1 && s.sessions[0].subagents == 1 }
        check("cursor old and archived chats stay out", { $0.cursor(updated: 90000); $0.cursor("k2", archived: true); $0.cursorSay("assistant", said("Done.")); $0.cursorSay("assistant", said("Done."), id: "k2") }) { s, _ in s.sessions.isEmpty && s.problems.isEmpty }
        check("cursor prompt sent before its turn is listed", { h in
            h.cursor(updated: 2000); h.cursorTurns(); h.cursorSay("assistant", said("Done."), saved: 2000); _ = h.read()
            h.cursor(updated: 1)
        }) { s, h in only(s, .finished, "done") && s.sessions[0].since == h.now.addingTimeInterval(-2000) }
        check("cursor prompt sent in an old chat", { h in
            h.cursor(updated: 90000); h.cursorTurns(); h.cursorSay("assistant", said("Done."), saved: 90000); _ = h.read()
            h.cursor(updated: 1)
        }) { s, _ in s.sessions.isEmpty && s.problems.isEmpty }
        do {
            let h = Home(); h.cursor(); h.cursorTurn(); h.beat(active: 1); h.cursorSay("assistant", said("Let me look."))
            var alerts = Alerts(); _ = alerts.next(h.read())
            h.remove("Library/Application Support/Cursor/molten/interrupted-turns.json")
            let gone = h.read()
            expect("cursor list gone for a moment keeps the chat working", gone.sessions.first?.group == .working && gone.problems.keys.contains(.cursor) && alerts.next(gone) == nil, gone)
            h.now += 6
            let later = h.read()
            expect("cursor list gone for good ends the chat", later.sessions.first?.group == .finished && later.problems.isEmpty, later)
        }
        // The turn ends while the chat's messages cannot be read: no guess, no sound, then the real ending.
        func locked(_ name: String, _ parts: [[String: Any]], ends detail: String, sound: Alert?) {
            let h = Home(); h.cursor(); h.cursorTurn(); h.beat(active: 1)
            var alerts = Alerts(); _ = alerts.next(h.read())
            // Saved during the turn, after the app first saw it, so only a fresh read can tell how it ended.
            h.cursorSay("assistant", parts, saved: 5)
            h.turns = [:]; h.cursorTurns()
            var lock: OpaquePointer?
            sqlite3_open(h.url.appendingPathComponent(".grok/agent-host-daemon/sessions/k1/session.sqlite").path, &lock)
            sqlite3_exec(lock, "begin exclusive;", nil, nil, nil)
            let unknown = h.read()
            expect(name + ": no guess while its messages are locked", unknown.sessions.first?.group == .working && unknown.problems.keys.contains(.cursor) && alerts.next(unknown) == nil, unknown)
            sqlite3_exec(lock, "commit;", nil, nil, nil); sqlite3_close(lock)
            let known = h.read()
            expect(name + ": the real ending once they can be read", only(known, .finished, detail) && alerts.next(known) == sound, known)
        }
        locked("cursor cut-off turn", call, ends: "stopped", sound: nil)
        locked("cursor finished turn", said("Done."), ends: "done", sound: .finished)
        do {
            let h = Home(); h.cursor(); h.cursorTurn(); h.beat(active: 1); _ = h.read()
            h.turns = [:]; h.cursorTurns()
            // Saved during the turn, so it is this turn's ending that cannot be read.
            h.write(".grok/agent-host-daemon/sessions/k1/session.sqlite", "not a database, but long enough to look like a file")
            h.touch(".grok/agent-host-daemon/sessions/k1/session.sqlite", 5)
            let first = h.read()
            expect("cursor unreadable chat keeps its row for a moment", first.sessions.first?.group == .working && first.problems.keys.contains(.cursor), first)
            h.now += 11
            let later = h.read()
            expect("cursor unreadable chat is dropped after that", later.sessions.isEmpty && later.problems.keys.contains(.cursor), later)
        }
        // A new turn is cut off before anything is saved: the reply on file is the earlier turn's, not this one's.
        func second(_ name: String, locked: Bool = false, reply: Bool = false, tidied: Bool = false, ends detail: String, sound: Alert?) {
            let h = Home(); var alerts = Alerts()
            h.cursor(updated: 600); h.cursorTurns(); h.cursorSay("assistant", said("Done."), saved: 600); _ = alerts.next(h.read())
            h.cursorTurn("k1", ["seenAtMs": h.ms(30)]); h.beat(active: 1); _ = alerts.next(h.read())
            if reply { h.cursorSay("assistant", said("Done again."), saved: 5); h.cursor(updated: 5) }
            if tidied {
                // The database changes and its time moves, but no message is added.
                h.sql(".grok/agent-host-daemon/sessions/k1/session.sqlite", "create table if not exists housekeeping(x); insert into housekeeping values(1);")
                h.touch(".grok/agent-host-daemon/sessions/k1/session.sqlite", 2)
            }
            h.turns = [:]; h.cursorTurns()
            var lock: OpaquePointer?
            if locked {
                sqlite3_open(h.url.appendingPathComponent(".grok/agent-host-daemon/sessions/k1/session.sqlite").path, &lock)
                sqlite3_exec(lock, "begin exclusive;", nil, nil, nil)
            }
            let s = h.read()
            expect(name, only(s, .finished, detail) && alerts.next(s) == sound, s)
            if locked { sqlite3_exec(lock, "commit;", nil, nil, nil); sqlite3_close(lock) }
        }
        second("cursor new turn cut off with nothing saved is not the earlier reply", ends: "stopped", sound: nil)
        second("cursor new turn cut off with nothing saved, messages locked", locked: true, ends: "stopped", sound: nil)
        second("cursor new turn that saves its reply finishes", reply: true, ends: "done", sound: .finished)
        second("cursor new turn cut off after the database was tidied, with no new message", tidied: true, ends: "stopped", sound: nil)
        do {
            // The database is away for one refresh just as a turn really finishes: no guess, then the real ending with its sound.
            let h = Home(), db = ".grok/agent-host-daemon/sessions/k1/session.sqlite"; var alerts = Alerts()
            h.cursor(updated: 600); h.cursorTurns(); h.cursorSay("assistant", said("Done."), saved: 600); _ = alerts.next(h.read())
            h.cursorTurn("k1", ["seenAtMs": h.ms(30)]); h.beat(active: 1); _ = alerts.next(h.read())
            try! FileManager.default.moveItem(at: h.url.appendingPathComponent(db), to: h.url.appendingPathComponent("away.sqlite"))
            h.turns = [:]; h.cursorTurns(); h.cursor(updated: 5)
            let away = h.read()
            expect("cursor database missing as a turn ends: no guess", away.sessions.first?.group == .working && away.problems.keys.contains(.cursor) && alerts.next(away) == nil, away)
            try! FileManager.default.moveItem(at: h.url.appendingPathComponent("away.sqlite"), to: h.url.appendingPathComponent(db))
            h.cursorSay("assistant", said("All finished."), saved: 5)
            let back = h.read()
            expect("cursor database back: the real ending and its sound", only(back, .finished, "done") && alerts.next(back) == .finished, back)
        }
        // The app starts while a turn is already running, so it never read the chat before that turn.
        check("cursor turn already running at the start, cut off with nothing new", { h in
            h.cursor(updated: 600); h.cursorSay("assistant", said("Done."), saved: 600); h.cursorTurn("k1", ["seenAtMs": h.ms(30)]); h.beat(active: 1); _ = h.read()
            h.turns = [:]; h.cursorTurns()
        }) { s, _ in only(s, .finished, "stopped") }
        check("cursor turn first seen after its reply was saved still counts as done", { h in
            h.cursor(); h.cursorTurn(); h.beat(active: 1); h.cursorSay("assistant", said("Done."), saved: 60); _ = h.read()
            h.turns = [:]; h.cursorTurns()
        }) { s, _ in only(s, .finished, "done") }
        check("cursor turn already running at the start, then replies", { h in
            h.cursor(updated: 600); h.cursorSay("assistant", said("Done."), saved: 600); h.cursorTurn("k1", ["seenAtMs": h.ms(30)]); h.beat(active: 1); _ = h.read()
            h.cursorSay("assistant", said("Done again."), saved: 5); h.cursor(updated: 5); h.turns = [:]; h.cursorTurns()
        }) { s, _ in only(s, .finished, "done") }
        check("cursor entry with a stop time is not running", { $0.cursor(); $0.cursorTurn("k1", ["turnStoppedAtMs": $0.ms(30)]); $0.beat(active: 1) }) { s, _ in only(s, .finished, "stopped") }
        check("cursor service gone, its process id taken by another program", { h in
            h.cursor(); h.cursorTurn(); h.beat(active: 1, ago: 5000); h.processes[40] = "/Applications/Safari.app/Contents/MacOS/Safari"
        }) { s, _ in only(s, .finished, "stopped") }
        check("cursor heartbeat half a minute old still counts", { $0.cursor(); $0.cursorTurn(); $0.beat(active: 1, ago: 30) }) { s, _ in only(s, .working, "working") }
        check("cursor after the Mac wakes, an old heartbeat is not yet the service gone", { h in
            h.cursor(); h.cursorTurn("k1", ["awaiting": "approval"]); h.beat(active: 1); _ = h.read()
            h.now += 8 * 3600
        }) { s, _ in only(s, .needsYou, "waiting for approval") }
        check("cursor unreadable list is reported", { $0.claude(status: "busy"); $0.cursor(); $0.write("Library/Application Support/Cursor/molten/interrupted-turns.json", "{") }) { s, _ in s.sessions.count == 1 && s.problems.keys.contains(.cursor) }
        check("cursor link", { $0.cursor(); $0.cursorTurn() }) { s, _ in s.sessions.first?.target == .link(URL(string: "cursor://anysphere.cursor-deeplink/agent?id=k1")!, app: "com.todesktop.230313mzl4w4u92") }
        expect("cursor odd id gives no link", Target.cursor("a&prompt=hi") == nil)
        let h = Home(); h.cursor(); h.cursorTurn(); _ = h.read()
        h.cursorTurn("k1", ["seenAtMs": h.ms(5)]); expect("cursor keeps the start time", h.read().sessions.first?.since == h.now.addingTimeInterval(-90))
        h.turns = [:]; h.cursorTurns(); h.cursorSay("assistant", said("Done.")); expect("cursor turn ends", only(h.read(), .finished, "done"))
    }
    static func chatgpt() {
        func list(_ h: Home, _ ago: Double, kind: String = "chatgpt") {
            h.sql(".codex/sqlite/codex.db", """
                create table if not exists local_thread_catalog(thread_id text, display_title text, source_updated_at real, source_kind text, missing_candidate integer);
                insert into local_thread_catalog values('g\(Int(ago))','Review site',\(h.now.timeIntervalSince1970 - ago),'\(kind)',0);
                """)
        }
        check("chatgpt chat has no status", { list($0, 240) }) { s, h in only(s, .unknown, "last change seen") && s.sessions[0].since == h.now.addingTimeInterval(-240) }
        check("chatgpt old or local chats stay out", { list($0, 4000); list($0, 100, kind: "vscode") }) { s, _ in s.sessions.isEmpty && s.problems.isEmpty }
        check("broken chatgpt list keeps codex", { $0.codexChat(); $0.codexTurn(reviewer: "user"); $0.write(".codex/sqlite/codex.db", "not a database, but long enough to look like a file") }) { s, _ in s.sessions.count == 1 && s.sessions[0].tool == .codex && s.problems.keys.contains(.chatgpt) }
    }

    static func usage() {
        func limits(_ h: Home, _ percent: Double, ago: Double, id: String = "x1", limit: String = "codex", second: Double? = nil) {
            func window(_ p: Double, _ m: Int) -> [String: Any] { ["used_percent": p, "window_minutes": m, "resets_at": Int(h.now.timeIntervalSince1970) + 5000] }
            h.log("event_msg", ["type": "token_count", "rate_limits": ["limit_id": limit, "primary": window(percent, second == nil ? 10080 : 300),
                                                                         "secondary": second.map { window($0, 10080) } ?? NSNull()] as [String: Any]], ago: ago, id: id)
        }
        check("codex weekly limit", { $0.codexChat(); $0.codexTurn(reviewer: "user"); limits($0, 12, ago: 90) }) { s, h in
            s.usage.count == 1 && s.usage[0].name == "Codex weekly" && s.usage[0].percent == 12 && !s.usage[0].hasReset(at: h.now) && s.usage[0].hasReset(at: h.now.addingTimeInterval(5000))
        }
        check("codex two limits, short one first", { $0.codexChat(); $0.codexTurn(reviewer: "user"); limits($0, 40, ago: 90, second: 7) }) { s, _ in s.usage.map(\.name) == ["Codex 5-hour", "Codex weekly"] && s.usage.map(\.percent) == [40, 7] }
        check("newest chat's limit wins", { h in for id in ["x1", "x2"] { h.codexChat(id); h.codexTurn(id, reviewer: "user") }; limits(h, 30, ago: 20); limits(h, 10, ago: 90, id: "x2") }) { s, _ in s.usage.map(\.percent) == [30] }
        check("background chat still gives the limit", { $0.codexChat(source: "subagent"); $0.codexTurn(reviewer: "user"); limits($0, 12, ago: 90) }) { s, _ in s.sessions.isEmpty && s.usage.count == 1 }
        check("other allowances are ignored", { $0.codexChat(); $0.codexTurn(reviewer: "user"); limits($0, 99, ago: 90, limit: "codex_other") }) { s, _ in s.usage.isEmpty && s.sessions.count == 1 }
        check("limit with a nonsense reset time is left out", { h in
            h.codexChat(); h.codexTurn(reviewer: "user")
            h.log("event_msg", ["type": "token_count", "rate_limits": ["limit_id": "codex", "primary": ["used_percent": 5, "window_minutes": 300, "resets_at": 1e300]]], ago: 90)
        }) { s, _ in s.usage.isEmpty && s.sessions.count == 1 }
        func claude(_ h: Home, _ text: String) { h.write("Library/Application Support/Agent Status/claude-limits.json", text) }
        func saved(_ h: Home, _ five: String = "9") -> String {
            """
            {"updatedAt":"\(h.iso(60))","limits":[{"kind":"seven_day","percentUsed":2.5,"resetsAt":"\(h.iso(-400000))"},{"kind":"five_hour","percentUsed":\(five),"resetsAt":"\(h.iso(-7000))"}]}
            """
        }
        check("claude limits, short one first", { claude($0, saved($0)) }) { s, h in
            s.usage.map(\.name) == ["Claude 5-hour", "Claude weekly"] && s.usage.map(\.percent) == [9, 2.5]
                && s.usage[0].resets == h.now.addingTimeInterval(7000) && s.usage[0].read == h.now.addingTimeInterval(-60) && s.problems.isEmpty
        }
        check("claude limits come before codex", { claude($0, saved($0)); $0.codexChat(); $0.codexTurn(reviewer: "user"); limits($0, 12, ago: 90) }) { s, _ in
            s.usage.map(\.name) == ["Claude 5-hour", "Claude weekly", "Codex weekly"] && Set(s.usage.map(\.id)).count == 3
        }
        check("claude limits over 100 are capped", { claude($0, saved($0, "104")) }) { s, _ in s.usage.first?.percent == 100 }
        check("half a claude file shows nothing", { claude($0, String(saved($0).prefix(60))) }) { s, _ in s.usage.isEmpty && s.problems.isEmpty }
        check("claude limit without a reset time is left out", { claude($0, "{\"updatedAt\":\"\($0.iso(5))\",\"limits\":[{\"kind\":\"five_hour\",\"percentUsed\":3}]}") }) { s, _ in s.usage.isEmpty }
        check("limit updates while running", { h in h.codexChat(); h.codexTurn(reviewer: "user"); limits(h, 12, ago: 90); _ = h.read(); limits(h, 13, ago: 50) }) { s, _ in s.usage.map(\.percent) == [13] }
    }

    static func alerts() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        func row(_ g: Group, _ since: Double = -100, _ o: Outcome = .done, key: String = "a") -> Session {
            Session(tool: .claude, key: key, title: "", project: "", group: g, outcome: o, detail: "", since: t.addingTimeInterval(since))
        }
        func run(_ name: String, _ steps: [[Session]], _ want: [Alert?], broken: Int? = nil) {
            var a = Alerts()
            let got = steps.enumerated().map { a.next(Snapshot(sessions: $1, problems: $0 == broken ? [.claude: "x"] : [:], updated: t)) }
            expect(name, got == want)
        }
        run("silent at start", [[row(.needsYou), row(.finished, key: "b")]], [nil])
        run("needs you sounds once", [[row(.working)], [row(.needsYou)], [row(.needsYou, -90)]], [nil, .needsYou, nil])
        run("finished sounds once", [[row(.working)], [row(.finished, -1)], [row(.finished, -1)]], [nil, .finished, nil])
        run("failed sounds", [[row(.working)], [row(.finished, -1, .failed)]], [nil, .finished])
        run("stopped by you is silent", [[row(.working)], [row(.finished, -1, .stopped)]], [nil, nil])
        run("answered and asked again", [[row(.needsYou)], [row(.working)], [row(.needsYou)]], [nil, nil, .needsYou])
        run("needs you comes first", [[row(.working), row(.working, key: "b")], [row(.finished), row(.needsYou, key: "b")]], [nil, .needsYou])
        run("new and quick", [[], [row(.finished, -2)]], [nil, .finished])
        run("old one appearing is silent", [[], [row(.finished, -500), row(.needsYou, -500, key: "b")]], [nil, nil])
        run("very short second turn", [[row(.finished, -60)], [row(.finished, -1)]], [nil, .finished])
        run("back after a read problem", [[row(.needsYou, -5)], [], [row(.needsYou, -5)]], [nil, nil, nil], broken: 1)
    }

    static func keeping() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        func row(_ key: String, _ g: Group, _ ago: Double) -> Session {
            Session(tool: .claude, key: key, title: "", project: "", group: g, detail: "", since: t.addingTimeInterval(-ago))
        }
        let s = Snapshot(sessions: [row("a", .finished, 60), row("b", .finished, 3600), row("c", .finished, 21599), row("d", .finished, 50000),
                                    row("q", .needsYou, 50000), row("w", .working, 50000), row("o", .unknown, 3000)], updated: t)
        func keys(_ keep: KeepFinished, _ cleared: Date? = nil) -> String { s.keeping(keep, clearedAt: cleared).sessions.map(\.key).joined() }
        expect("kept for an hour", keys(.hour) == "aqwo", keys(.hour))
        expect("kept for six hours", keys(.sixHours) == "abcqwo", keys(.sixHours))
        expect("kept for a day", keys(.day) == "abcdqwo", keys(.day))
        expect("clearing takes only finished ones", keys(.day, t) == "qwo", keys(.day, t))
        expect("one finished after clearing is shown", keys(.day, t.addingTimeInterval(-61)) == "aqwo")
        func online(_ cleared: Double) -> String { s.keeping(.hour, clearedAt: nil, clearedOnline: [row("o", .unknown, 0).id: t.addingTimeInterval(-cleared)]).sessions.map(\.key).joined() }
        expect("a cleared online chat is left out", online(3000) == "aqw", online(3000))
        expect("one that changed after clearing is shown", online(3001) == "aqwo", online(3001))
        expect("names of the choices", KeepFinished.allCases.map(\.name) == ["1 hour", "6 hours", "24 hours"] && KeepFinished.hour.note == "Last hour" && KeepFinished.day.note == "Last 24 hours")
        check("one finished hours ago is still read", { $0.claude(status: "idle", changed: 80000); $0.say("assistant", [["type": "text", "text": "Done."]]) }) { s, _ in
            only(s, .finished, "done") && s.keeping(.sixHours, clearedAt: nil).sessions.isEmpty && s.keeping(.day, clearedAt: nil).sessions.count == 1 }
        var a = Alerts()
        let quiet = [KeepFinished.hour, .day, .hour, .day].map { a.next(s.keeping($0, clearedAt: nil)) } + [a.next(s.keeping(.day, clearedAt: t)), a.next(s.keeping(.day, clearedAt: nil))]
        expect("changing the choice makes no sound", quiet.allSatisfy { $0 == nil }, quiet)
    }

    static func warnings() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        func use(_ tool: Tool, _ percent: Double, resets: Double = 60) -> Usage {
            Usage(tool: tool, minutes: 300, percent: percent, resets: t.addingTimeInterval(resets), read: t)
        }
        func named(_ all: [Usage]) -> [Double] { Usage.warnings(all, at: t).map(\.percent) }
        expect("no warning below 80%", named([use(.claude, 79.4), use(.codex, 0)]).isEmpty)
        expect("warns from 80%, fullest first", named([use(.claude, 80), use(.codex, 96)]) == [96, 80])
        expect("no warning once a limit has reset", named([use(.claude, 99, resets: 0)]).isEmpty)
        expect("orange from 80%, red from 95%", use(.claude, 94.9).level == .high && use(.claude, 95).level == .nearlyOut)
    }

    static func pins() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        func row(_ key: String, _ g: Group, _ ago: Double, _ title: String = "", _ tool: Tool = .codex) -> Session {
            Session(tool: tool, key: key, title: title, project: "p", group: g, detail: "done", since: t.addingTimeInterval(-ago), target: .codex(key))
        }
        func snap(_ rows: [Session], _ later: Double = 0) -> Snapshot { Snapshot(sessions: rows, updated: t.addingTimeInterval(later)) }
        func show(_ s: Snapshot, _ pins: [Pin]) -> Snapshot { s.keeping(.hour, clearedAt: t, clearedOnline: ["ChatGPT:o": t], pins: pins) }
        func keys(_ rows: [Session]) -> String { rows.map(\.key).joined() }
        let all = snap([row("a", .finished, 60), row("b", .finished, 90000), row("o", .unknown, 5, "", .chatgpt), row("w", .working, 50), row("q", .needsYou, 50)])
        var pins: [Pin] = []
        for key in ["b", "o", "w", "q"] { pins.toggle(all.sessions.first { $0.key == key }!) }
        let s = show(all, pins)
        expect("pinned ones stay after clearing and past the hour", keys(s.pinned) == "bo" && s.rows(.finished).isEmpty && s.rows(.unknown).isEmpty, keys(s.sessions))
        expect("pinned ones at work or waiting stay with the others", keys(s.rows(.working)) == "w" && keys(s.rows(.needsYou)) == "q" && s.summary == "1 needs you, 1 working")
        pins = pins.following(all, before: Snapshot())
        let gone = snap([], 10), later = pins.following(gone, before: snap(all.sessions, 8)), left = show(gone, later)
        expect("pinned ones stay when no longer listed", keys(left.pinned) == "bowq" && left.sessions.allSatisfy { !$0.listed && $0.target != nil }, keys(left.pinned))
        expect("not shown as working or waiting then", left.pinned[2].detail == "last seen working" && left.pinned[3].detail == "last seen waiting for you"
            && left.pinned[2].since == t.addingTimeInterval(8) && left.pinned[0].since == t.addingTimeInterval(-90000) && left.summary == "nothing needs you")
        expect("still the same a refresh later", later.following(snap([], 12), before: gone) == later)
        expect("follows a new title", pins.following(snap([row("b", .finished, 5, "New name")]), before: all).first?.title == "New name")
        expect("saved and read again", [Pin](saved: later.saved) == later && [Pin](saved: [Data([1, 2])] + later.saved) == later)
        expect("nothing changes before the first refresh", pins.following(Snapshot(), before: all) == pins && Snapshot().keeping(.hour, clearedAt: nil, pins: pins).sessions.isEmpty)
        pins.toggle(all.sessions[1])
        expect("unpinning lets it go", keys(show(all, pins).pinned) == "o")
        var a = Alerts()
        let back = [show(all, later), left, show(all, later)].map { a.next($0) }
        expect("a pinned chat going from the list makes no sound", back[0] == nil && back[1] == nil, back)
    }

    static func targets() {
        func url(_ s: Snapshot) -> String? { if case .link(let u, _)? = s.sessions.first?.target { return u.absoluteString }; return nil }
        func record(_ h: Home) { h.write("Library/Application Support/Claude/claude-code-sessions/a/b/local_1.json", h.line(["cliSessionId": "c1", "title": "Notes", "cwd": "/u/docs", "lastActivityAt": h.ms(600), "completedTurns": 2])) }
        check("claude link", { $0.claude(status: "busy"); record($0) }) { s, _ in url(s) == "claude://claude.ai/epitaxy/local_1" }
        check("closed claude link", { record($0) }) { s, _ in s.sessions.count == 1 && url(s) == "claude://claude.ai/epitaxy/local_1" }
        check("claude in a terminal has none", { $0.claude(status: "busy") }) { s, _ in s.sessions.count == 1 && s.sessions[0].target == nil }
        check("codex link", { $0.codexChat(); $0.codexTurn(reviewer: "user") }) { s, _ in url(s) == "codex://threads/x1" }
        check("antigravity opens the app", { $0.anti(status: "RUNNING", step: 8) }) { s, _ in s.sessions.first?.target == .app("com.google.antigravity") }
        check("antigravity editor opens the editor", { $0.anti(status: "RUNNING", step: 8, folder: "antigravity-ide") }) { s, _ in s.sessions.first?.target == .app("com.google.antigravity-ide") }
        expect("chatgpt link", Target.chatgpt("a-1") == .link(URL(string: "https://chatgpt.com/c/a-1")!, app: "com.openai.codex"))
        for bad in ["", "../x", "a?prompt=hi", "a#b", "a b", "new/../x", "a%2Fb", "é"] { expect("odd id gives no link: " + bad, Target.codex(bad) == nil) }
    }

    static func databases() {
        let h = Home(), file = h.url.appendingPathComponent("t.db")
        try! FileManager.default.createDirectory(at: h.url, withIntermediateDirectories: true)
        func state(_ file: URL) -> String { do { return try Database.query(file, "select state from t").first?["state"] as? String ?? "nothing" } catch { return "error" } }
        var owner: OpaquePointer?
        sqlite3_open(file.path, &owner)
        // The newest state is kept beside the database, in its -wal file, until the owner tidies up.
        sqlite3_exec(owner, "pragma journal_mode=wal; pragma wal_autocheckpoint=0; create table t(state text); insert into t values('working'); pragma wal_checkpoint(truncate); update t set state='needs you';", nil, nil, nil)
        expect("database in use gives its newest state", state(file) == "needs you", state(file))
        sqlite3_exec(owner, "pragma locking_mode=exclusive; begin immediate; update t set state='needs you';", nil, nil, nil)
        expect("locked database is an error, not its old state", state(file) == "error", state(file))
        sqlite3_exec(owner, "commit; pragma locking_mode=normal; select count(*) from t; pragma wal_checkpoint(truncate);", nil, nil, nil)
        sqlite3_close(owner)
        for side in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: file.path + side) }
        expect("database of a closed app still opens", state(file) == "needs you", state(file))

        // A tool's update changed a table. The change is in the -wal file; the main file still has the old table and rows.
        let other = Home(), changed = other.url.appendingPathComponent("t.db")
        try! FileManager.default.createDirectory(at: other.url, withIntermediateDirectories: true)
        sqlite3_open(changed.path, &owner)
        sqlite3_exec(owner, "pragma journal_mode=wal; pragma wal_autocheckpoint=0; create table t(state text); insert into t values('old'); pragma wal_checkpoint(truncate); alter table t rename column state to status;", nil, nil, nil)
        expect("changed table is an error, not the rows from before", state(changed) == "error", state(changed))
        sqlite3_close(owner)

        // A database that will not open, but has newer changes waiting in its -wal file, is not read as unchanging.
        let third = Home(), waiting = third.url.appendingPathComponent("t.db")
        try! FileManager.default.createDirectory(at: third.url, withIntermediateDirectories: true)
        sqlite3_open(waiting.path, &owner)
        sqlite3_exec(owner, "pragma journal_mode=wal; pragma wal_autocheckpoint=0; create table t(state text); insert into t values('old'); pragma wal_checkpoint(truncate); update t set state='new';", nil, nil, nil)
        for side in ["-wal", "-shm"] { try! FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: waiting.path + side) }
        expect("database that will not open with changes waiting is an error", state(waiting) == "error", state(waiting))
        for side in ["-wal", "-shm"] { try! FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: waiting.path + side) }
        sqlite3_close(owner)

        // A tool whose database is busy keeps its rows for a moment, marked as a problem.
        let c = Home(); c.codexChat(); c.codexTurn(reviewer: "user")
        expect("codex readable", only(c.read(), .working, "thinking"))
        var lock: OpaquePointer?
        sqlite3_open(c.url.appendingPathComponent(".codex/state_5.sqlite").path, &lock)
        sqlite3_exec(lock, "begin exclusive;", nil, nil, nil)
        let busy = c.read()
        expect("busy tool keeps its rows and says so", busy.sessions.count == 1 && busy.sessions[0].group == .working && busy.problems.keys.contains(.codex), busy)
        c.now += 11
        let still = c.read()
        expect("tool that stays unreadable is dropped", still.sessions.isEmpty && still.problems.keys.contains(.codex), still)
        sqlite3_exec(lock, "commit;", nil, nil, nil); sqlite3_close(lock)
        expect("tool readable again", only(c.read(), .working, "thinking"))
    }

    static func together() {
        check("nothing installed", { _ in }) { s, _ in s.sessions.isEmpty && s.problems.isEmpty && s.summary == "nothing needs you" }
        check("counts", { $0.claude(status: "busy"); $0.anti(status: "RUNNING", step: 9) }) { s, _ in s.summary == "1 needs you, 1 working" }
        check("one broken tool keeps the others", { $0.claude(status: "busy"); $0.anti(status: "RUNNING", step: 9); $0.write(".codex/state_5.sqlite", "not a database, but long enough to look like a file") }) { s, _ in s.sessions.count == 2 && s.problems.keys.contains(.codex) }
    }
}

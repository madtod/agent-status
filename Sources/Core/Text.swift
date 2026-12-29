import Foundation

/// True when a message ends with a question. The text itself is never kept.
func endsWithQuestion(_ text: String) -> Bool {
    let trailing = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "*_`\"')]”’"))
    let end = text.trimmingCharacters(in: trailing)
    return end.hasSuffix("?") || end.hasSuffix("？")
}

/// One short line for a title; some tools use the whole first message as the title.
func shortTitle(_ text: String?) -> String {
    let line = (text ?? "").split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    let clean = line.trimmingCharacters(in: .whitespaces)
    if clean.isEmpty { return "Untitled session" }
    return clean.count > 90 ? String(clean.prefix(89)) + "…" : clean
}

/// Folder name people recognise: `recipes/repo` and `recipes/worktrees/fix-x` both read as `recipes`.
func projectName(_ path: String?) -> String {
    guard let path, !path.isEmpty else { return "no folder" }
    // Codex makes a dated folder of its own for chats started without a project.
    if path.contains("/Documents/Codex/") { return "no project" }
    let parts = path.split(separator: "/").map(String.init)
    if let i = parts.lastIndex(of: "worktrees"), i > 0 { return parts[i - 1] == ".claude" && i > 1 ? parts[i - 2] : parts[i - 1] }
    if let last = parts.last, last == "repo", parts.count > 1 { return parts[parts.count - 2] }
    return parts.last ?? "no folder"
}

/// Plain words for a tool call, from its name only.
func activity(_ name: String?) -> String {
    guard let name = name?.lowercased(), !name.isEmpty else { return "thinking" }
    func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
    if has("update_plan", "update_steps", "update_focus", "todo", "task_boundary") { return "planning" }
    if has("askuserquestion", "ask_question", "request_user_input") { return "asking you" }
    if has("web_search", "websearch", "search_web", "webfetch", "web-fetch", "web__") { return "searching the web" }
    if has("browser", "chrome", "computer") { return "using a browser or app" }
    if has("apply_patch", "edit", "write") { return "editing files" }
    if name == "bash" || has("exec", "run_command", "shell", "terminal") { return "running a command" }
    if has("read", "grep", "glob", "view", "list_dir", "find") { return "reading files" }
    if name == "agent" || name == "task" || has("subagent", "spawn_agent") { return "working with subagents" }
    if name == "wait" { return "waiting for a command" }
    if has("mcp") { return "using a connected tool" }
    return "using a tool"
}

/// A time in seconds or milliseconds. Other tools' files are not trusted: a time that cannot be
/// real (after the year 2100) is left out, because the window cannot count that far and would crash.
func date(milliseconds value: Any?) -> Date? {
    guard let n = (value as? NSNumber)?.doubleValue, n > 0 else { return nil }
    let seconds = n > 1e11 ? n / 1000 : n
    return seconds <= 4_102_444_800 ? Date(timeIntervalSince1970: seconds) : nil
}

/// Whole seconds from `start` to `now`: never negative, and never more than a number can hold.
func elapsed(since start: Date, now: Date) -> Int {
    Int(min(max(0, now.timeIntervalSince(start)), 4e9))
}

/// One parser for every timestamp: making one costs far more than using it.
private let isoParser = ISO8601DateFormatter()

func date(iso text: String?) -> Date? {
    guard var s = text, s.count >= 19 else { return nil }
    s = s.replacingOccurrences(of: " ", with: "T")
    // Drop fractions of a second: tools write 0, 3, 6 or 9 digits.
    if let dot = s.firstIndex(of: ".") {
        let rest = s[s.index(after: dot)...].drop { $0.isNumber }
        s = String(s[..<dot]) + rest
    }
    return isoParser.date(from: s) ?? isoParser.date(from: s + "Z")
}

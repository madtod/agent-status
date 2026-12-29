import Foundation

enum Tool: String, CaseIterable {
    case claude = "Claude", codex = "Codex", antigravity = "Antigravity", cursor = "Cursor", chatgpt = "ChatGPT"
}

/// `unknown`: the tool does not record whether the session is working.
enum Group: Int { case needsYou, working, unknown, finished }

enum Outcome { case done, stopped, failed }

struct Session: Identifiable, Equatable {
    let tool: Tool
    let key: String
    var title: String
    var project: String
    var group: Group
    var outcome: Outcome = .done
    /// What it is doing, waiting for, or how it ended. Never message text.
    var detail: String
    /// Needs you: waiting since. Working: turn started. Finished: ended. Unknown: last changed.
    var since: Date
    var subagents = 0
    /// Nil when there is no chat to open, such as a session in a terminal.
    var target: Target?
    var id: String { tool.rawValue + ":" + key }
}

/// Everything a reader needs from outside, so checks can swap in a made-up home folder.
struct Context {
    var home: URL
    var now: Date
    /// Full paths of running programs, by process id.
    var processes: [Int32: String]
    /// When the program with a process id started; nil when macOS will not say.
    var started: (Int32) -> Date? = { _ in nil }

    func path(_ relative: String) -> URL { home.appendingPathComponent(relative) }
}

enum Limits {
    /// Finished sessions stay listed for an hour; unanswered questions for a day.
    static let finished: TimeInterval = 3600
    static let question: TimeInterval = 86400
    /// A tool that cannot be read keeps its last rows this long, so a database that is only busy does not empty the list.
    static let kept: TimeInterval = 10
}

struct ReadError: Error {
    let message: String
    /// What could still be read, when only part of a tool failed.
    var rows: [Session]? = nil
}

/// How a stopped turn ended, turned into a row (or nothing when it is too old to list).
func ended(_ base: Session, outcome: Outcome, asked: Bool, at end: Date, now: Date) -> Session? {
    var row = base
    row.since = end
    row.outcome = outcome
    let age = now.timeIntervalSince(end)
    if outcome == .done && asked {
        guard age < Limits.question else { return nil }
        row.group = .needsYou
        row.detail = "asked you a question"
        return row
    }
    guard age < Limits.finished else { return nil }
    row.group = .finished
    switch outcome {
    case .done: row.detail = "done"
    case .stopped: row.detail = "stopped"
    case .failed: row.detail = "stopped with an error"
    }
    return row
}

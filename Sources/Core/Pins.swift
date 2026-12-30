import Foundation

/// A pinned chat, as it is shown once its tool no longer lists it. Never holds message text.
struct Pin: Codable, Equatable {
    let tool: Tool
    let key: String
    var title: String
    var project: String
    var group: Group
    var outcome: Outcome
    var detail: String
    var since: Date
    var target: Target?
    var id: String { tool.rawValue + ":" + key }

    init(_ row: Session) {
        tool = row.tool; key = row.key; title = row.title; project = row.project; outcome = row.outcome; since = row.since; target = row.target
        // Whether it still works or waits cannot be known when it is no longer listed.
        switch row.group {
        case .working: group = .unknown; detail = "last seen working"
        case .needsYou: group = .unknown; detail = "last seen waiting for you"
        case .unknown, .finished: group = row.group; detail = row.detail
        }
    }

    var session: Session {
        Session(tool: tool, key: key, title: title, project: project, group: group, outcome: outcome, detail: detail,
                since: since, target: target, listed: false)
    }
}

extension [Pin] {
    /// Pins a chat, or unpins it.
    mutating func toggle(_ row: Session) {
        if contains(where: { $0.id == row.id }) { removeAll { $0.id == row.id } } else { append(Pin(row)) }
    }

    /// Keeps the saved copies like the chats, while those are still listed.
    func following(_ now: Snapshot, before: Snapshot) -> [Pin] {
        guard now.updated != nil else { return self }
        return map { pin in
            if let row = now.sessions.first(where: { $0.id == pin.id }) { return Pin(row) }
            var pin = pin
            // It just went from the list: from here on it shows when it was last seen, not when its turn began.
            if let last = before.sessions.first(where: { $0.id == pin.id }), last.group == .working || last.group == .needsYou, let seen = before.updated {
                pin.since = seen
            }
            return pin
        }
    }

    // Each on its own, so one that cannot be read does not take the others with it.
    var saved: [Data] { compactMap { try? JSONEncoder().encode($0) } }
    init(saved: [Data]) { self = saved.compactMap { try? JSONDecoder().decode(Pin.self, from: $0) } }
}

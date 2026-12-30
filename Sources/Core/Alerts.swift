import Foundation

enum Alert: Equatable { case needsYou, finished }

/// Compares each refresh with the one before and says when something is worth a sound.
struct Alerts {
    private var known: [String: Session] = [:]
    private var started = false

    /// At most one per refresh; a session that needs you comes first.
    mutating func next(_ s: Snapshot) -> Alert? {
        guard let now = s.updated else { return nil }
        var found: Alert?
        // A pinned chat that is no longer listed is not news.
        let listed = s.sessions.filter(\.listed)
        for row in listed {
            guard started, let alert = Self.alert(row, before: known[row.id], now: now) else { continue }
            if found != .needsYou { found = alert }
        }
        // A tool that can't be read right now keeps its last state, so nothing sounds when it comes back unchanged.
        known = known.filter { s.problems[$0.value.tool] != nil }
        for row in listed { known[row.id] = row }
        started = true
        return found
    }

    private static func alert(_ row: Session, before: Session?, now: Date) -> Alert? {
        // Not listed before: only news if it happened just now.
        let isNew = before == nil && now.timeIntervalSince(row.since) < 10
        switch row.group {
        case .needsYou:
            return isNew || (before != nil && before?.group != .needsYou) ? .needsYou : nil
        case .finished:
            // Stopping a session is something you did yourself.
            guard row.outcome != .stopped else { return nil }
            guard let before else { return isNew ? .finished : nil }
            // The second part catches a turn that began and ended between two refreshes.
            return before.group != .finished || row.since.timeIntervalSince(before.since) > 1 ? .finished : nil
        case .working, .unknown: return nil
        }
    }
}

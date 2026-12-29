import Foundation

/// How much of a plan limit is used, as the tool last recorded it.
struct Usage: Equatable, Identifiable {
    let tool: Tool
    /// Length of the limit's window.
    let minutes: Int
    let percent: Double
    let resets: Date
    let read: Date
    var id: String { "\(tool.rawValue):\(minutes)" }

    var name: String {
        switch minutes {
        case 10080: return "\(tool.rawValue) weekly"
        case 1440...: return "\(tool.rawValue) \(minutes / 1440)-day"
        default: return "\(tool.rawValue) \(max(1, minutes / 60))-hour"
        }
    }

    /// The recorded number stops being true once the limit has reset.
    func hasReset(at now: Date) -> Bool { now >= resets }

    /// Reads the `rate_limits` of a Codex log entry.
    static func codex(_ limits: [String: Any], read: Date) -> [Usage] {
        // Other ids are separate allowances, not the plan's own limit.
        guard limits["limit_id"] == nil || limits["limit_id"] is NSNull || limits["limit_id"] as? String == "codex" else { return [] }
        return ["primary", "secondary"].compactMap { key in
            guard let window = limits[key] as? [String: Any],
                  let percent = (window["used_percent"] as? NSNumber)?.doubleValue,
                  let minutes = (window["window_minutes"] as? NSNumber)?.intValue, minutes > 0,
                  let resets = (window["resets_at"] as? NSNumber)?.doubleValue else { return nil }
            return Usage(tool: .codex, minutes: minutes, percent: min(100, max(0, percent)), resets: Date(timeIntervalSince1970: resets), read: read)
        }.sorted { $0.minutes < $1.minutes }
    }
}

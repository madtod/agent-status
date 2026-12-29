import SwiftUI

struct StatusView: View {
    @ObservedObject var monitor: Monitor

    var body: some View {
        VStack(spacing: 0) {
            content(monitor.snapshot)
            Divider()
            // On its own clock, so a stuck refresh still shows up as old.
            TimelineView(.periodic(from: .now, by: 5)) { time in footer(monitor.snapshot, now: time.date) }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder private func content(_ s: Snapshot) -> some View {
        if s.updated == nil {
            message("Reading sessions…", nil)
        } else if s.sessions.isEmpty {
            message("No recent sessions", "Claude, Codex and Antigravity sessions on this Mac appear here, along with recent ChatGPT chats.")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    section("Needs you", s.rows(.needsYou), highlighted: true)
                    section("Working", s.rows(.working))
                    section("Online chats", s.rows(.unknown), note: "No live status")
                    section("Finished", s.rows(.finished), note: "Last hour")
                }
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ rows: [Session], highlighted: Bool = false, note: String? = nil) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(title).foregroundStyle(highlighted ? Color.primary : Color.secondary).fontWeight(highlighted ? .semibold : .regular)
                    Spacer()
                    Text(note ?? "\(rows.count)").foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
                ForEach(rows) { row in
                    SessionRow(row: row)
                    if row.id != rows.last?.id { Divider().padding(.leading, 36) }
                }
            }
            .padding(.bottom, 6)
            .background(highlighted ? Color.orange.opacity(0.14) : Color.clear)
            Divider()
        }
    }

    private func message(_ title: String, _ detail: String?) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.headline)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func footer(_ s: Snapshot, now: Date) -> some View {
        let age = s.updated.map { max(0, Int(now.timeIntervalSince($0))) }
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Tool.allCases.filter { s.problems[$0] != nil }, id: \.self) { tool in
                Label("\(tool.rawValue) can’t be read right now", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.primary).help(s.problems[tool] ?? "")
            }
            HStack {
                Text("Read-only")
                Spacer()
                if let age {
                    if age > 10 { Label("Last updated \(age) s ago", systemImage: "exclamationmark.triangle").foregroundStyle(.primary) }
                    else { Text("Up to date") }
                }
            }
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
}

struct SessionRow: View {
    let row: Session

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 9)).foregroundStyle(color).frame(width: 10).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).fontWeight(.medium).lineLimit(1).truncationMode(.tail)
                Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            // Only the time redraws between refreshes.
            TimelineView(.periodic(from: row.since, by: row.group == .working ? 1 : 15)) { clock in
                Text(time(at: clock.date)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 7)
        .help("\(row.title)\n\(line)")
        .accessibilityElement(children: .combine)
    }

    private var line: String {
        var parts = [row.tool.rawValue, row.project, row.detail]
        if row.subagents > 0 { parts.append(row.subagents == 1 ? "1 subagent" : "\(row.subagents) subagents") }
        return parts.joined(separator: " · ")
    }

    /// Shape as well as color, so the state does not depend on color alone.
    private var symbol: String {
        switch row.group {
        case .needsYou: return "exclamationmark.circle.fill"
        case .working: return "circle.fill"
        case .unknown: return "cloud"
        case .finished: return row.outcome == .done ? "checkmark" : row.outcome == .failed ? "xmark" : "stop.fill"
        }
    }

    private var color: Color {
        switch row.group {
        case .needsYou: return .orange
        case .working: return .blue
        case .unknown: return .secondary
        case .finished: return row.outcome == .done ? .green : row.outcome == .failed ? .red : .secondary
        }
    }

    private func time(at now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(row.since)))
        switch row.group {
        case .finished, .unknown: return seconds < 60 ? "just now" : "\(seconds / 60) min ago"
        case .needsYou: return seconds < 60 ? "\(seconds) s" : seconds < 3600 ? "\(seconds / 60) min" : "\(seconds / 3600) h"
        case .working:
            let clock = String(format: "%d:%02d", seconds / 60 % 60, seconds % 60)
            return seconds < 3600 ? clock : String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
    }
}

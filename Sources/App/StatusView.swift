import SwiftUI

struct StatusView: View {
    @ObservedObject var monitor: Monitor

    var body: some View {
        VStack(spacing: 0) {
            content(monitor.snapshot)
            if monitor.snapshot.updated != nil {
                Divider()
                TimelineView(.periodic(from: .now, by: 30)) { time in UsageView(usage: monitor.snapshot.usage, now: time.date, expanded: $monitor.showsUsage) }
            }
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
            message("No recent sessions", "Claude, Codex, Antigravity and Cursor sessions on this Mac appear here, along with recent ChatGPT chats.")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    section("Needs you", s.rows(.needsYou), highlighted: true)
                    section("Working", s.rows(.working))
                    section("Pinned", s.pinned)
                    section("Online chats", s.rows(.unknown), note: "No live status")
                    section("Finished", s.rows(.finished), note: monitor.keepFinished.note)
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
                    clickable(row)
                    if row.id != rows.last?.id { Divider().padding(.leading, 36) }
                }
            }
            .padding(.bottom, 6)
            .background(highlighted ? Color.orange.opacity(0.14) : Color.clear)
            Divider()
        }
    }

    private func clickable(_ row: Session) -> some View {
        ZStack {
            if let target = row.target {
                Button { monitor.open(target) } label: {
                    SessionRow(row: row, hint: hint(row, target)).contentShape(Rectangle())
                        .background(Color.primary.opacity(monitor.hovered == row.id ? 0.08 : 0))
                }
                .buttonStyle(.plain)
            } else {
                SessionRow(row: row, hint: "No chat to open").contentShape(Rectangle())
            }
        }
        // Beside the row's button, not inside it, so a click on the pin does not open the chat.
        .overlay(alignment: .bottomTrailing) {
            if row.pin != nil || monitor.hovered == row.id { pinButton(row) }
        }
        .onHover { inside in
            if inside { monitor.hovered = row.id } else if monitor.hovered == row.id { monitor.hovered = nil }
        }
        .contextMenu { Button(row.pin == nil ? "Pin" : "Unpin") { monitor.togglePin(row) } }
    }

    private func pinButton(_ row: Session) -> some View {
        Button { monitor.togglePin(row) } label: {
            Image(systemName: row.pin == nil ? "pin" : "pin.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                .frame(width: 26, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 9).padding(.bottom, 2)
        .help(row.pin == nil ? "Keep this chat in the list" : "Unpin this chat")
        .accessibilityLabel(row.pin == nil ? "Pin \(row.title)" : "Unpin \(row.title)")
    }

    private func hint(_ row: Session, _ target: Target) -> String {
        if case .app = target { return "Click to bring \(row.tool.rawValue) forward" }
        return "Click to open this chat"
    }

    private func message(_ title: String, _ detail: String?) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.headline)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func footer(_ s: Snapshot, now: Date) -> some View {
        let age = s.updated.map { elapsed(since: $0, now: now) }
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Tool.allCases.filter { s.problems[$0] != nil }, id: \.self) { tool in
                Label("\(tool.rawValue) can’t be read right now", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.primary).help(s.problems[tool] ?? "")
            }
            HStack {
                Text("Keep finished chats for")
                Picker("Keep finished chats for", selection: $monitor.keepFinished) {
                    ForEach(KeepFinished.allCases, id: \.self) { Text($0.name) }
                }
                .labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
                Spacer()
                Button("Clear now") { monitor.clear() }
                    .controlSize(.small)
                    .disabled(s.rows(.finished).isEmpty && s.rows(.unknown).isEmpty)
                    .help("Take all finished and online chats off this list. The chats stay in their own apps.")
            }
            HStack {
                Text("Read-only")
                Spacer()
                Button { monitor.playsSounds.toggle() } label: {
                    Image(systemName: monitor.playsSounds ? "speaker.wave.2" : "speaker.slash").frame(width: 18)
                }
                .buttonStyle(.plain)
                .help(monitor.playsSounds ? "Sounds are on. Click to turn them off." : "Sounds are off. Click to turn them on.")
                .accessibilityLabel(monitor.playsSounds ? "Turn sounds off" : "Turn sounds on")
                if let age {
                    if age > 10 { Label("Last updated \(age) s ago", systemImage: "exclamationmark.triangle").foregroundStyle(.primary) }
                    else { Text("Live").help("The list refreshes every two seconds.") }
                }
            }
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
}

struct UsageView: View {
    let usage: [Usage]
    let now: Date
    @Binding var expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The whole line can be clicked, not only the arrow.
            Button { expanded.toggle() } label: {
                HStack {
                    Text("Plan limits")
                    Spacer()
                    if let warning {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(color(warning.worst))
                        Text(warning.text).foregroundStyle(.primary).monospacedDigit().lineLimit(1)
                    }
                    Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.caption).frame(width: 12)
                }
                .font(.subheadline).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, expanded ? 6 : 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(expanded ? "Hide the plan limit bars" : "Show the plan limit bars")
            .accessibilityLabel("Plan limits").accessibilityValue(expanded ? "Expanded" : ["Collapsed", warning?.text].compactMap { $0 }.joined(separator: ", ")).accessibilityAddTraits(.isHeader)
            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(usage) { bar($0) }
                    Text(missing).font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16).padding(.bottom, 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// With the bars folded away, a limit that is nearly used up is still named.
    private var warning: (text: String, worst: Usage)? {
        let all = Usage.warnings(usage, at: now)
        guard !expanded, let worst = all.first else { return nil }
        return ("\(worst.name) \(Int(worst.percent.rounded()))%" + (all.count > 1 ? ", \(all.count - 1) more" : ""), worst)
    }

    private func color(_ u: Usage) -> Color {
        switch u.level {
        case .fine: return .blue
        case .high: return .orange
        case .nearlyOut: return .red
        }
    }

    private var missing: String {
        if usage.isEmpty { return "None saved on this Mac yet." }
        return usage.contains { $0.tool == .claude } ? "Antigravity and Cursor save no figure on this Mac."
            : "Claude, Antigravity and Cursor save no up-to-date figure."
    }

    private func bar(_ u: Usage) -> some View {
        let reset = u.hasReset(at: now)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(u.name)
                Spacer()
                Text(reset ? "Reset since last use" : "\(Int(u.percent.rounded()))% used").monospacedDigit()
            }
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.2))
                    if !reset && u.percent > 0 {
                        Capsule().fill(color(u))
                            .frame(width: max(5, space.size.width * u.percent / 100))
                    }
                }
            }
            .frame(height: 5).accessibilityHidden(true)
            Text(note(u, reset)).font(.caption).foregroundStyle(.secondary)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private func note(_ u: Usage, _ reset: Bool) -> String {
        let day = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        let read = Calendar.current.isDate(u.read, inSameDayAs: now) ? u.read.formatted(date: .omitted, time: .shortened) : u.read.formatted(day)
        return reset ? "Last recorded \(read)" : "Resets \(u.resets.formatted(day)) · as of \(read)"
    }
}

struct SessionRow: View {
    let row: Session
    let hint: String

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
        .help("\(row.title)\n\(line)\n\(hint)")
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
        case .unknown: return row.tool == .chatgpt ? "cloud" : "circle.dashed"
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
        let seconds = elapsed(since: row.since, now: now)
        switch row.group {
        case .finished, .unknown: return seconds < 60 ? "just now" : seconds < 3600 ? "\(seconds / 60) min ago" : seconds < 172800 ? "\(seconds / 3600) h ago" : "\(seconds / 86400) days ago"
        case .needsYou: return seconds < 60 ? "\(seconds) s" : seconds < 3600 ? "\(seconds / 60) min" : "\(seconds / 3600) h"
        case .working:
            let clock = String(format: "%d:%02d", seconds / 60 % 60, seconds % 60)
            return seconds < 3600 ? clock : String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
    }
}

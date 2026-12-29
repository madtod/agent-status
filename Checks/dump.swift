import Foundation
// Prints what the window would show right now, for checking against the real apps.
@main struct Dump {
    static func main() {
        let board = Board(), titles = CommandLine.arguments.contains("--titles")
        for pass in 1...2 {
            let start = Date()
            let s = board.read(Context(home: FileManager.default.homeDirectoryForCurrentUser, now: Date(), processes: runningProcesses(), started: processStart))
            if pass == 1 {
                for g in [Group.needsYou, .working, .unknown, .finished] { for r in s.rows(g) {
                    print(g, "|", r.tool.rawValue, "|", titles ? r.title : String(r.key.prefix(8)), "|", r.project, "|", r.detail, "|", r.subagents, "|", elapsed(since: r.since, now: Date()), "s")
                } }
                for u in s.usage { print("usage |", u.name, "|", u.percent, "% | resets", u.resets, "| read", u.read) }
                print("problems:", s.problems)
            }
            print("pass", pass, "took", Int(Date().timeIntervalSince(start) * 1000), "ms")
        }
    }
}

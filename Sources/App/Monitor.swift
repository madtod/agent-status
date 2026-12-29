import Foundation

/// Refreshes the list every two seconds, away from the window's own thread.
final class Monitor: ObservableObject {
    static let shared = Monitor()
    /// What the window, the counts and the sounds go by.
    @Published private(set) var snapshot = Snapshot()
    /// Everything last read, so a changed choice shows at once.
    private var latest = Snapshot()
    private let board = Board()
    private let queue = DispatchQueue(label: "agent-status.read", qos: .utility)
    private var timer: DispatchSourceTimer?

    private let refreshes: Bool
    // The app's settings are kept with its own preferences.
    @Published var playsSounds = UserDefaults.standard.object(forKey: "playsSounds") as? Bool ?? true {
        didSet { UserDefaults.standard.set(playsSounds, forKey: "playsSounds") }
    }

    @Published var keepFinished = KeepFinished(rawValue: UserDefaults.standard.integer(forKey: "keepFinishedHours")) ?? .hour {
        didSet { UserDefaults.standard.set(keepFinished.rawValue, forKey: "keepFinishedHours"); set(latest) }
    }
    private var clearedAt = UserDefaults.standard.object(forKey: "finishedClearedAt") as? Date

    /// Checks pass made-up sessions and turn refreshing off.
    init(snapshot: Snapshot = Snapshot(), refreshes: Bool = true) { self.refreshes = refreshes; set(snapshot) }

    /// Takes finished sessions off the list. The chats themselves are not touched.
    func clearFinished() {
        // Up to the last refresh, not up to now: one that finished since then has not been seen yet.
        guard let seen = latest.updated else { return }
        clearedAt = seen
        UserDefaults.standard.set(seen, forKey: "finishedClearedAt")
        set(latest)
    }

    /// Checks listen here instead of opening apps.
    var open: (Target) -> Void = Opener.open
    /// The row under the pointer.
    @Published var hovered: String?

    func set(_ snapshot: Snapshot) {
        latest = snapshot
        self.snapshot = snapshot.keeping(keepFinished, clearedAt: clearedAt)
    }

    func start() {
        guard refreshes, timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 2, leeway: .milliseconds(300))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let next = self.board.read(Context(home: FileManager.default.homeDirectoryForCurrentUser,
                                               now: Date(), processes: runningProcesses(), started: processStart))
            DispatchQueue.main.async { self.set(next) }
        }
        self.timer = timer
        timer.resume()
    }
}

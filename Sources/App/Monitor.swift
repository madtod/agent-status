import Foundation

/// Refreshes the list every two seconds, away from the window's own thread.
final class Monitor: ObservableObject {
    static let shared = Monitor()
    @Published private(set) var snapshot: Snapshot
    private let board = Board()
    private let queue = DispatchQueue(label: "agent-status.read", qos: .utility)
    private var timer: DispatchSourceTimer?

    private let refreshes: Bool
    /// The app's only setting, kept with its own preferences.
    @Published var playsSounds = UserDefaults.standard.object(forKey: "playsSounds") as? Bool ?? true {
        didSet { UserDefaults.standard.set(playsSounds, forKey: "playsSounds") }
    }

    /// Checks pass made-up sessions and turn refreshing off.
    init(snapshot: Snapshot = Snapshot(), refreshes: Bool = true) { self.snapshot = snapshot; self.refreshes = refreshes }

    /// Checks listen here instead of opening apps.
    var open: (Target) -> Void = Opener.open
    /// The row under the pointer.
    @Published var hovered: String?

    func set(_ snapshot: Snapshot) { self.snapshot = snapshot }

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

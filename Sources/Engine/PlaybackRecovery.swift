import AppKit
import Network

// One instance per live playback. A new link or a player exit cancels the old session.
struct RecoveryState {
    enum Action { case wait, reopen, stop }
    private static let wakeGrace: Duration = .seconds(4)
    private static let reconnectDelay: Duration = .seconds(10)
    private var hadLocalViewer = false
    private var idleSince: Duration?
    private var recoveryStart: Duration?
    private var isSleeping = false
    private var isOnline = true

    mutating func pathChanged(isOnline: Bool, now: Duration) {
        self.isOnline = isOnline
        if hadLocalViewer { recoveryStart = now }
    }

    mutating func sleepChanged(isSleeping: Bool, now: Duration) {
        self.isSleeping = isSleeping
        idleSince = nil
        if hadLocalViewer { recoveryStart = now }
    }

    mutating func probe(_ snapshot: RelaySnapshot, now: Duration, idleSeconds: Int) -> Action {
        if isSleeping { return .wait }
        // Network changes may delay a reopen, but must not restart the idle timer.
        if snapshot.hasViewers || idleSeconds == 0 {
            idleSince = nil
        } else {
            idleSince = idleSince ?? now
            if let idleSince, now - idleSince >= .seconds(idleSeconds) { return .stop }
        }
        guard isOnline else { return .wait }
        if let start = recoveryStart {
            // Give the existing connection time to recover before reopening the player.
            guard now - start >= Self.wakeGrace else { return .wait }
            if !snapshot.hasViewers {
                guard now - start >= Self.reconnectDelay else { return .wait }
                recoveryStart = nil
                hadLocalViewer = false
                return .reopen
            }
            recoveryStart = nil
        }
        hadLocalViewer = snapshot.hasLocalViewer
        return .wait
    }
}

@MainActor
final class PlaybackRecovery {
    private static let pollInterval: Duration = .seconds(3)
    private let path = NWPathMonitor()
    private let start = ContinuousClock.now
    private var now: Duration { start.duration(to: .now) }
    private var state = RecoveryState()
    private var pollingTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var isInitialPath = true

    func startMonitoring(
        engine: any PlaybackEngine, localID: String,
        onUpdate: @escaping @MainActor (RecoveryState.Action, RelaySnapshot) -> Void
    ) {
        let center = NSWorkspace.shared.notificationCenter
        // Both callbacks are explicitly delivered on the main queue.
        observers = [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.state.sleepChanged(isSleeping: name == NSWorkspace.willSleepNotification, now: self.now)
                }
            }
        }
        path.pathUpdateHandler = { [weak self] path in
            MainActor.assumeIsolated {
                guard let self else { return }
                let isOnline = path.status == .satisfied
                defer { self.isInitialPath = false }
                if !self.isInitialPath || !isOnline { self.state.pathChanged(isOnline: isOnline, now: self.now) }
            }
        }
        path.start(queue: .main)
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                let snapshot = await engine.snapshot(localID: localID)
                guard let self, !Task.isCancelled else { return }
                let action = state.probe(
                    snapshot, now: now, idleSeconds: Preferences.idleSeconds)
                onUpdate(action, snapshot)
                if action == .stop { return }
                do { try await Task.sleep(for: Self.pollInterval) } catch { return }
            }
        }
    }

    func cancel() {
        pollingTask?.cancel()
        pollingTask = nil
        path.cancel()
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
    }
}

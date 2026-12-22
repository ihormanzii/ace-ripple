import AppKit
import Network

// One instance per live playback. A new link or a player exit cancels the old session.
struct RecoveryState {
    enum Action { case wait, reopen, stop }
    private var wasConnected = false
    private var idleSince: Duration?
    private var recoveryStart: Duration?
    private var isSleeping = false
    private var isOnline = true

    mutating func pathChanged(isOnline: Bool, now: Duration) {
        self.isOnline = isOnline
        resetAfterChange(now)
    }

    mutating func sleepChanged(isSleeping: Bool, now: Duration) {
        self.isSleeping = isSleeping
        resetAfterChange(now)
    }

    private mutating func resetAfterChange(_ now: Duration) {
        idleSince = nil
        if wasConnected { recoveryStart = now }
    }

    mutating func probe(hasViewers: Bool, now: Duration, idleSeconds: Int) -> Action {
        if isSleeping || !isOnline { return .wait }
        if let start = recoveryStart {
            // Give the existing connection time to recover before reopening the player.
            guard now - start >= .seconds(4) else { return .wait }
            if !hasViewers {
                guard now - start >= .seconds(10) else { return .wait }
                recoveryStart = nil
                wasConnected = false
                return .reopen
            }
            recoveryStart = nil
        }
        wasConnected = hasViewers
        guard idleSeconds > 0, !hasViewers else {
            idleSince = nil
            return .wait
        }
        if let start = idleSince, now - start >= .seconds(idleSeconds) { return .stop }
        idleSince = idleSince ?? now
        return .wait
    }
}

@MainActor
final class PlaybackRecovery {
    private let path = NWPathMonitor()
    private let start = ContinuousClock.now
    private var now: Duration { start.duration(to: .now) }
    private var state = RecoveryState()
    private var pollingTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var isInitialPath = true

    func startMonitoring(engine: Outpace, onAction: @escaping @MainActor (RecoveryState.Action) -> Void) {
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
                let hasViewers = await engine.hasViewers()
                guard let self, !Task.isCancelled else { return }
                let action = state.probe(hasViewers: hasViewers, now: now, idleSeconds: Preferences.idleSeconds)
                if action != .wait {
                    onAction(action)
                    return
                }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
        }
    }

    func cancel() {
        pollingTask?.cancel()
        path.cancel()
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
    }
}

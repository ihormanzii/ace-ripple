import Network
import AppKit

// One instance per live playback. A new link or a player exit cancels the old session.
struct RecoveryState {
    enum Action { case wait, reopen, stop }
    private var connected = false
    private var idleSince: Duration?
    private var recoveryStart: Duration?
    private var sleeping = false
    private var online = true

    mutating func pathChanged(online: Bool, now: Duration) {
        self.online = online
        resetAfterChange(now)
    }

    mutating func sleepChanged(sleeping: Bool, now: Duration) {
        self.sleeping = sleeping
        resetAfterChange(now)
    }

    private mutating func resetAfterChange(_ now: Duration) {
        idleSince = nil
        if connected { recoveryStart = now }
    }

    mutating func probe(status: Int?, now: Duration, idleSeconds: Int) -> Action {
        if sleeping || !online { return .wait }
        if let start = recoveryStart {
            // Give the existing connection time to recover before reopening the player.
            guard now - start >= .seconds(4) else { return .wait }
            if status != 200 {
                guard now - start >= .seconds(10) else { return .wait }
                recoveryStart = nil
                connected = false
                return .reopen
            }
            recoveryStart = nil
        }
        if status == 200 { connected = true }
        if status == 204 { connected = false }
        guard idleSeconds > 0, status == 204 else {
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
    private var polling: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var initialPath = true

    func startMonitoring(onAction: @escaping @MainActor (RecoveryState.Action) -> Void) {
        let center = NSWorkspace.shared.notificationCenter
        // Both callbacks are explicitly delivered on the main queue.
        observers = [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.state.sleepChanged(sleeping: name == NSWorkspace.willSleepNotification, now: self.now)
                }
            }
        }
        path.pathUpdateHandler = { [weak self] path in
            MainActor.assumeIsolated {
                guard let self else { return }
                let online = path.status == .satisfied
                defer { self.initialPath = false }
                if !self.initialPath || !online { self.state.pathChanged(online: online, now: self.now) }
            }
        }
        path.start(queue: .main)
        polling = Task { [weak self] in
            while !Task.isCancelled {
                let status = await Outpace.relayStatus()
                guard let self, !Task.isCancelled else { return }
                let action = state.probe(status: status, now: now, idleSeconds: Preferences.idleSeconds)
                if action != .wait {
                    onAction(action)
                    return
                }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
        }
    }

    func cancel() {
        polling?.cancel()
        path.cancel()
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
    }
}

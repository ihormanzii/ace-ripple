import AppKit
import Observation

@MainActor
protocol PlaybackEngine: AnyObject {
    var memoryBytes: Int64? { get }
    func start() async throws
    func snapshot(localID: String) async -> RelaySnapshot
    @discardableResult func stop() -> Task<Void, Never>?
}

extension Outpace: PlaybackEngine {}

@MainActor @Observable
final class Playback {
    let engine: any PlaybackEngine
    let player: Player
    let history: PlaybackHistory
    private let showAlert: @MainActor (String, String) -> Void
    private let openPlayer: @MainActor (URL, URL) async throws -> Void
    private var monitor: PlaybackRecovery?
    private var pending: (channel: Channel, playerURL: URL)?
    private var launchTask: Task<Void, Never>?
    var isStarting: Bool { launchTask != nil }
    private(set) var currentChannel: Channel?

    init(
        engine: any PlaybackEngine = Outpace(), player: Player = Player(),
        history: PlaybackHistory = PlaybackHistory(),
        openPlayer: @escaping @MainActor (URL, URL) async throws -> Void = { url, player in
            _ = try await NSWorkspace.shared.open(
                [url], withApplicationAt: player,
                configuration: NSWorkspace.OpenConfiguration())
        },
        showAlert: @escaping @MainActor (String, String) -> Void = Playback.presentAlert
    ) {
        self.engine = engine
        self.player = player
        self.history = history
        self.showAlert = showAlert
        self.openPlayer = openPlayer
    }

    @discardableResult
    func stop() -> Task<Void, Never>? {
        launchTask?.cancel()
        launchTask = nil
        monitor?.cancel()
        monitor = nil
        currentChannel = nil
        pending = nil
        return engine.stop()
    }

    @discardableResult
    func play(_ channel: Channel?) -> Bool {
        guard let channel else {
            showAlert("Invalid link", "Enter an acestream:// link or a 40-character hexadecimal content ID.")
            return false
        }
        guard let playerURL = player.url ?? player.choose() else { return false }
        enqueue(channel, playerURL: playerURL)
        return true
    }

    private func enqueue(_ channel: Channel, playerURL: URL) {
        pending = (channel, playerURL)
        guard launchTask == nil else { return }
        launchTask = Task {
            defer { if !Task.isCancelled { launchTask = nil } }
            while !Task.isCancelled && pending != nil {
                monitor?.cancel()
                do {
                    try await openPendingChannel()
                } catch {
                    guard !Task.isCancelled else { return }
                    stop()
                    showAlert("Could not play stream", error.localizedDescription)
                }
            }
        }
    }

    private func openPendingChannel() async throws {
        try await engine.start()
        guard !Task.isCancelled, let next = pending else { return }
        pending = nil
        do {
            try await openPlayer(next.channel.playbackURL, next.playerURL)
        } catch {
            guard !Task.isCancelled, pending == nil else { return }
            let localID = currentChannel?.id ?? next.channel.id
            let snapshot = await engine.snapshot(localID: localID)
            guard !Task.isCancelled, pending == nil else { return }
            guard snapshot.hasViewers else { throw error }
            // Keep the relay and idle monitoring alive without retrying the failed player.
            let active = snapshot.channelID.flatMap(Channel.init) ?? currentChannel ?? next.channel
            currentChannel = active
            monitorPlayback(active, playerURL: nil)
            showAlert("Could not open player", error.localizedDescription)
            return
        }
        guard !Task.isCancelled else { return }
        currentChannel = next.channel
        history.record(next.channel)
        monitorPlayback(next.channel, playerURL: next.playerURL)
    }

    private func monitorPlayback(_ channel: Channel, playerURL: URL?) {
        let recovery = PlaybackRecovery()
        monitor = recovery
        recovery.startMonitoring(engine: engine, localID: channel.id) { [weak self] action, snapshot in
            guard let self else { return }
            if let id = snapshot.channelID, currentChannel?.id != id, let active = Channel(id) {
                currentChannel = active
            }
            switch action {
            case .wait: break
            case .stop: stop()
            case .reopen:
                guard let playerURL, currentChannel?.id == channel.id,
                    NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL == playerURL })
                else { return }
                enqueue(channel, playerURL: playerURL)
            }
        }
    }

    private static func presentAlert(_ title: String, _ message: String) {
        let dialog = NSAlert()
        dialog.messageText = title
        dialog.informativeText = message
        NSApp.activate()
        dialog.runModal()
    }
}

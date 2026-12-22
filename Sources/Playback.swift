import AppKit
import Observation

@MainActor @Observable
final class Playback {
    static let shared = Playback()
    let engine = Outpace()
    private var monitor: PlaybackRecovery?
    private var pending: (channel: Channel, playerURL: URL)?
    private(set) var isStarting = false
    private(set) var currentChannel: Channel?
    private(set) var recentIDs = UserDefaults.standard.stringArray(forKey: "recent") ?? []

    func clearHistory() {
        recentIDs.removeAll()
        UserDefaults.standard.removeObject(forKey: "recent")
    }

    @discardableResult
    func stop() -> Task<Void, Never>? {
        monitor?.cancel()
        monitor = nil
        currentChannel = nil
        pending = nil
        return engine.stop()
    }

    func play(_ channel: Channel?) {
        guard let channel else {
            showAlert("Invalid link", "Enter an acestream:// link or a 40-character hexadecimal content ID.")
            return
        }
        guard let playerURL = Player.shared.url ?? Player.shared.choose() else { return }
        pending = (channel, playerURL)
        guard !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            while pending != nil {
                monitor?.cancel()
                do {
                    try await engine.start()
                    guard let (next, playerURL) = pending else {
                        stop()
                        return
                    }
                    pending = nil
                    _ = try await NSWorkspace.shared.open(
                        [next.playbackURL], withApplicationAt: playerURL,
                        configuration: NSWorkspace.OpenConfiguration())
                    currentChannel = next
                    recentIDs = [next.id] + recentIDs.filter { $0 != next.id }.prefix(9)
                    UserDefaults.standard.set(recentIDs, forKey: "recent")
                    monitorPlayback(next, playerURL: playerURL)
                } catch {
                    stop()
                    showAlert("Could not play stream", error.localizedDescription)
                }
            }
        }
    }

    private func monitorPlayback(_ channel: Channel, playerURL: URL) {
        let recovery = PlaybackRecovery()
        monitor = recovery
        recovery.startMonitoring(engine: engine) { [weak self] action in
            if action == .reopen
                && NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL == playerURL })
            {
                self?.play(channel)
            } else {
                self?.stop()
            }
        }
    }

    private func showAlert(_ title: String, _ message: String) {
        let dialog = NSAlert()
        dialog.messageText = title
        dialog.informativeText = message
        NSApp.activate()
        dialog.runModal()
    }
}

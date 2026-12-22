import AppKit
import Observation

@Observable @MainActor
final class Playback {
    static let shared = Playback()
    let engine = Outpace()
    private var monitor: PlaybackRecovery?
    private var pending: (channel: Channel, player: URL)?
    private(set) var starting = false
    private(set) var current: Channel?
    private(set) var recent = UserDefaults.standard.stringArray(forKey: "recent") ?? []

    func clearHistory() {
        recent.removeAll()
        UserDefaults.standard.removeObject(forKey: "recent")
    }

    @discardableResult
    func stop() -> Task<Void, Never>? {
        monitor?.cancel()
        monitor = nil
        current = nil
        pending = nil
        return engine.stop()
    }

    func play(_ channel: Channel?) {
        guard let channel else {
            alert("Invalid link", "Enter an acestream:// link or a 40-character hexadecimal content ID.")
            return
        }
        guard let player = Player.shared.url ?? Player.shared.choose() else { return }
        pending = (channel, player)
        guard !starting else { return }
        starting = true
        Task {
            defer { starting = false }
            while pending != nil {
                monitor?.cancel()
                do {
                    try await engine.start()
                    guard let (next, player) = pending else { stop(); return }
                    pending = nil
                    _ = try await NSWorkspace.shared.open([next.playback], withApplicationAt: player,
                                                           configuration: NSWorkspace.OpenConfiguration())
                    current = next
                    recent = [next.id] + recent.filter { $0 != next.id }.prefix(9)
                    UserDefaults.standard.set(recent, forKey: "recent")
                    watch(next, player: player)
                } catch {
                    stop()
                    alert("Could not play stream", error.localizedDescription)
                }
            }
        }
    }

    private func watch(_ channel: Channel, player: URL) {
        let recovery = PlaybackRecovery()
        monitor = recovery
        recovery.startMonitoring(engine: engine) { [weak self] action in
            if action == .reopen && NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL == player }) {
                self?.play(channel)
            } else {
                self?.stop()
            }
        }
    }

    private func alert(_ title: String, _ message: String) {
        let dialog = NSAlert()
        dialog.messageText = title
        dialog.informativeText = message
        NSApp.activate()
        dialog.runModal()
    }
}

import AppKit
import Observation

enum Player: String, CaseIterable, Identifiable {
    case vlc = "VLC"
    case iina = "IINA"
    var id: String { rawValue }
    var url: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: self == .vlc ? "org.videolan.vlc" : "com.colliderli.iina")
    }
    static var selected: Player? {
        let choice = Player(rawValue: UserDefaults.standard.string(forKey: "player") ?? "")
        return choice?.url != nil ? choice : allCases.first { $0.url != nil }
    }
}

@Observable @MainActor
final class Playback {
    static let shared = Playback()
    let engine = Outpace()
    private var monitor: PlaybackRecovery?
    private var pending: Channel?
    private(set) var starting = false
    private(set) var current: Channel?
    private(set) var recent = UserDefaults.standard.stringArray(forKey: "recent") ?? []

    func clearHistory() {
        recent.removeAll()
        UserDefaults.standard.removeObject(forKey: "recent")
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
        current = nil
        pending = nil
        engine.stop()
    }

    func play(_ input: String) {
        guard let channel = Channel(input) else {
            alert("Invalid link", "Enter an acestream:// link or a 40-character hexadecimal content ID.")
            return
        }
        guard Player.selected != nil else {
            let dialog = NSAlert()
            dialog.messageText = "Choose a player for Ace Ripple"
            dialog.informativeText = "Install VLC or IINA, then open your link again."
            for title in ["Get VLC", "Get IINA", "Cancel"] { dialog.addButton(withTitle: title) }
            NSApp.activate()
            switch dialog.runModal() {
            case .alertFirstButtonReturn: NSWorkspace.shared.open(URL(string: "https://www.videolan.org/vlc/")!)
            case .alertSecondButtonReturn: NSWorkspace.shared.open(URL(string: "https://iina.io/")!)
            default: break
            }
            return
        }
        pending = channel
        guard !starting else { return }
        starting = true
        Task {
            defer { starting = false }
            while pending != nil {
                monitor?.cancel()
                do {
                    try await engine.start()
                    guard let next = pending, let player = Player.selected?.url else { stop(); return }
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
        recovery.startMonitoring { [weak self] action in
            if action == .reopen && NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL == player }) {
                self?.play(channel.id)
            } else if action != .wait {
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

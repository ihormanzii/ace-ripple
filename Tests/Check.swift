import Foundation

@main
struct Check {
    @MainActor
    static func main() {
        let suite = "AceRippleTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let custom = URL(filePath: "/System/Applications/QuickTime Player.app", directoryHint: .isDirectory)
        let player = Player(defaults: defaults)
        precondition(player.select(custom))
        precondition(Player(defaults: defaults).url?.path == custom.path)
        precondition(!player.select(URL(filePath: "/bin/sh")))
        precondition(player.url?.path == custom.path)
        defaults.set("/missing/Player.app", forKey: "player")
        precondition(Player(defaults: defaults).url == nil)
        print("PASS custom player selection, persistence, invalid and removed apps")

        let id = String(repeating: "a", count: 40)
        for value in [id, " ACESTREAM://\(id.uppercased())\n", "acestream://\(id)/"] {
            let channel = Channel(value)!
            precondition(channel.playback.absoluteString == "http://127.0.0.1:6888/live?id=\(id)")
            precondition(channel.status.absoluteString == "http://127.0.0.1:6878/streams/ace/\(id)/status")
        }
        for input in ["", id+"a", "acestream://bad", "acestream://\(id)/path", "https://\(id)", "acestream://user@\(id)"] {
            precondition(Channel(input) == nil)
        }
        print("PASS content IDs, links and URL validation")
        var state = RecoveryState()
        func check(_ seconds: Int, _ status: Int?, _ expected: RecoveryState.Action = .wait) {
            let action = state.probe(status: status, now: .seconds(seconds), idleSeconds: 90)
            precondition(action == expected, "Unexpected action at \(seconds)s")
        }
        state.pathChanged(online: false, now: .zero)
        check(0, 204)
        check(100, 204)
        state = RecoveryState()
        check(0, 200)
        state.sleepChanged(sleeping: true, now: .seconds(1))
        check(600, 204)
        state.sleepChanged(sleeping: false, now: .seconds(601))
        check(602, nil)
        check(612, 204, .reopen)
        check(615, 204)
        check(620, 200)
        state.pathChanged(online: false, now: .seconds(621))
        check(800, nil)
        check(900, 204)
        state.pathChanged(online: true, now: .seconds(901))
        check(904, 204)
        check(906, 200)
        check(920, 204)
        state.pathChanged(online: true, now: .seconds(925))
        check(937, 204)
        check(1027, 204, .stop)
        check(1050, 200)
        state.pathChanged(online: true, now: .seconds(1051))
        check(1062, nil, .reopen)
        print("PASS sleep, wake, network loss, healthy handoff, manual stop and idle timeout")
    }
}

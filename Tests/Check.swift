import Foundation

@main
@MainActor
struct Check {
    static func main() async throws {
        try await checkShutdown()
        checkPlayerSelection()
        checkChannels()
        try checkStreamStatistics()
        checkRecovery()
    }

    private static func checkShutdown() async throws {
        let child = Process()
        let ready = Pipe()
        child.executableURL = URL(filePath: "/bin/sh")
        child.arguments = ["-c", "trap '' INT; echo ready; exec /bin/sleep 10"]
        child.standardOutput = ready
        try child.run()
        precondition(ready.fileHandleForReading.availableData == Data("ready\n".utf8))
        let shutdown = Task { await Outpace.stopChild(child) }
        try await Task.sleep(for: .milliseconds(100))
        precondition(child.isRunning, "Shutdown blocked the main actor")
        await shutdown.value
        precondition(!child.isRunning && child.terminationStatus == SIGKILL)
        print("PASS nonblocking shutdown of a child ignoring SIGINT")
    }

    private static func checkPlayerSelection() {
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
    }

    private static func checkChannels() {
        precondition(Channel.engineAddress == "127.0.0.1:6878")
        let id = String(repeating: "a", count: 40)
        for value in [id, " ACESTREAM://\(id.uppercased())\n", "acestream://\(id)/"] {
            let channel = Channel(value)!
            precondition(channel.playbackURL.absoluteString == "http://127.0.0.1:6888/live?id=\(id)")
            precondition(channel.statusURL.absoluteString == "http://127.0.0.1:6878/streams/ace/\(id)/status")
        }
        for input in [
            "", id + "a", "acestream://bad", "acestream://\(id)/path", "https://\(id)", "acestream://user@\(id)",
        ] {
            precondition(Channel(input) == nil)
        }
        print("PASS content IDs, links and URL validation")
    }

    private static func checkStreamStatistics() throws {
        let decoder = JSONDecoder()
        let data = Data(#"{"bitrate":6200000,"peers":18,"buffer_ms":5800}"#.utf8)
        let sample = try decoder.decode(Outpace.StreamStatistics.self, from: data)
        precondition(sample.bufferMilliseconds == 5_800 && sample.bitrate == 6_200_000 && sample.peers == 18)
        let missing = try decoder.decode(Outpace.StreamStatistics.self, from: Data("{}".utf8))
        precondition(missing.bufferMilliseconds == nil)
        print("PASS Outpace statistics with and without buffer_ms")
    }

    private static func checkRecovery() {
        var state = RecoveryState()
        func check(_ seconds: Int, _ hasViewers: Bool, _ expected: RecoveryState.Action = .wait) {
            let action = state.probe(hasViewers: hasViewers, now: .seconds(seconds), idleSeconds: 90)
            precondition(action == expected, "Unexpected action at \(seconds)s")
        }
        state.pathChanged(isOnline: false, now: .zero)
        check(0, false)
        check(100, false)
        state = RecoveryState()
        check(0, true)
        state.sleepChanged(isSleeping: true, now: .seconds(1))
        check(600, false)
        state.sleepChanged(isSleeping: false, now: .seconds(601))
        check(602, false)
        check(612, false, .reopen)
        check(615, false)
        check(620, true)
        state.pathChanged(isOnline: false, now: .seconds(621))
        check(800, false)
        check(900, false)
        state.pathChanged(isOnline: true, now: .seconds(901))
        check(904, false)
        check(906, true)
        check(920, false)
        state.pathChanged(isOnline: true, now: .seconds(925))
        check(937, false)
        check(1027, false, .stop)
        check(1050, true)
        state.pathChanged(isOnline: true, now: .seconds(1051))
        check(1062, false, .reopen)
        state = RecoveryState()
        check(0, false)
        check(89, false)
        check(90, true)
        check(400, true)
        check(401, false)
        check(490, false)
        check(491, false, .stop)
        state = RecoveryState()
        for time in [0, 600] {
            precondition(state.probe(hasViewers: false, now: .seconds(time), idleSeconds: 0) == .wait)
        }
        print("PASS last viewer departure, reconnect and Never")
        print("PASS sleep, wake, network loss, healthy handoff, manual stop and idle timeout")
    }
}

import Foundation
import Testing

@testable import AceRippleCore

@MainActor
struct CoreTests {
    @Test func checkShutdown() async throws {
        let child = Process()
        let ready = Pipe()
        child.executableURL = URL(filePath: "/bin/sh")
        child.arguments = ["-c", "trap '' INT; echo ready; exec /bin/sleep 10"]
        child.standardOutput = ready
        try child.run()
        #expect(ready.fileHandleForReading.availableData == Data("ready\n".utf8))
        let shutdown = Task { await Outpace.stopChild(child) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(child.isRunning, "Shutdown blocked the main actor")
        await shutdown.value
        #expect(!child.isRunning && child.terminationStatus == SIGKILL)
    }

    @Test func checkPlayerSelection() throws {
        let suite = "AceRippleTests-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let custom = URL(filePath: "/System/Applications/QuickTime Player.app", directoryHint: .isDirectory)
        let player = Player(defaults: defaults)
        #expect(player.select(custom))
        #expect(Player(defaults: defaults).url?.path == custom.path)
        #expect(!player.select(URL(filePath: "/bin/sh")))
        #expect(player.url?.path == custom.path)
        defaults.set("/missing/Player.app", forKey: Preferences.playerKey)
        #expect(Player(defaults: defaults).url == nil)
    }

    @Test func tvLinks() throws {
        let server = try #require(URL(string: "http://192.168.1.20:6888"))
        let id = String(repeating: "a", count: 40)
        let channel = try #require(Channel(id))
        #expect(Channel.liveURL(on: server).absoluteString == "http://192.168.1.20:6888/live")
        #expect(Channel.liveURL(on: server, id: channel.id).absoluteString == "http://192.168.1.20:6888/live?id=\(id)")
    }

    @Test func localAndTVLinksUseTheSameRoute() throws {
        let channel = try #require(Channel(String(repeating: "d", count: 40)))
        let server = try #require(URL(string: "http://192.168.1.20:6888"))
        let tv = Channel.liveURL(on: server, id: channel.id)
        #expect(tv.path == channel.playbackURL.path)
        #expect(tv.query == channel.playbackURL.query)
        #expect(Channel.liveURL(on: server, id: "CONTENT_ID").query == "id=CONTENT_ID")
    }

    @Test func checkChannels() throws {
        #expect(Channel.engineAddress == "127.0.0.1:6878")
        let id = String(repeating: "a", count: 40)
        for value in [id, " ACESTREAM://\(id.uppercased())\n", "acestream://\(id)/"] {
            let channel = try #require(Channel(value))
            #expect(channel.playbackURL.absoluteString == "http://127.0.0.1:6888/live?id=\(id)")
            #expect(channel.statusURL.absoluteString == "http://127.0.0.1:6878/streams/ace/\(id)/status")
        }
        for input in [
            "", id + "a", "acestream://bad", "acestream://\(id)/path", "https://\(id)", "acestream://user@\(id)",
        ] {
            #expect(Channel(input) == nil)
        }
    }

    @Test func checkStreamStatistics() throws {
        let decoder = JSONDecoder()
        let data = Data(#"{"bitrate":6200000,"peers":18,"buffer_ms":5800}"#.utf8)
        let sample = try decoder.decode(OutpaceAPI.StreamStatistics.self, from: data)
        #expect(sample.bufferMilliseconds == 5_800 && sample.bitrate == 6_200_000 && sample.peers == 18)
        let missing = try decoder.decode(OutpaceAPI.StreamStatistics.self, from: Data("{}".utf8))
        #expect(missing.bufferMilliseconds == nil)
    }

    @Test func offlineIdleTimerSurvivesPathChanges() {
        var state = RecoveryState()
        func probe(_ seconds: Int, viewers: Bool = false) -> RecoveryState.Action {
            state.probe(
                RelaySnapshot(hasViewers: viewers, hasLocalViewer: viewers), now: .seconds(seconds), idleSeconds: 90)
        }
        #expect(probe(0, viewers: true) == .wait)
        #expect(probe(3) == .wait)
        state.pathChanged(isOnline: false, now: .seconds(10))
        state.pathChanged(isOnline: false, now: .seconds(80))
        #expect(probe(92) == .wait)
        #expect(probe(93) == .stop)
    }

    @Test func offlineViewerAndNeverPreventAutoStop() {
        var state = RecoveryState()
        state.pathChanged(isOnline: false, now: .zero)
        for time in [0, 600] {
            #expect(
                state.probe(RelaySnapshot(hasViewers: true, hasLocalViewer: true), now: .seconds(time), idleSeconds: 90)
                    == .wait)
        }
        for time in [601, 1200] {
            #expect(
                state.probe(
                    RelaySnapshot(hasViewers: false, hasLocalViewer: false), now: .seconds(time), idleSeconds: 0)
                    == .wait)
        }
    }

    @Test(arguments: [0, 90])
    func tvDisconnectDoesNotRelaunchMacPlayer(idle: Int) {
        var state = RecoveryState()
        let tv = RelaySnapshot(hasViewers: true)
        let empty = RelaySnapshot()
        #expect(state.probe(tv, now: .zero, idleSeconds: idle) == .wait)
        state.pathChanged(isOnline: false, now: .seconds(1))
        #expect(state.probe(empty, now: .seconds(2), idleSeconds: idle) == .wait)
        state.pathChanged(isOnline: true, now: .seconds(3))
        #expect(state.probe(empty, now: .seconds(14), idleSeconds: idle) == .wait)
        #expect(state.probe(empty, now: .seconds(92), idleSeconds: idle) == (idle == 0 ? .wait : .stop))
    }

    @Test func checkRecovery() {
        var state = RecoveryState()
        func check(_ seconds: Int, _ hasViewers: Bool, _ expected: RecoveryState.Action = .wait) {
            let action = state.probe(
                RelaySnapshot(hasViewers: hasViewers, hasLocalViewer: hasViewers), now: .seconds(seconds),
                idleSeconds: 90)
            #expect(action == expected, "Unexpected action at \(seconds)s")
        }
        state.pathChanged(isOnline: false, now: .zero)
        check(0, false)
        check(100, false, .stop)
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
        check(850, false)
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
            #expect(
                state.probe(
                    RelaySnapshot(hasViewers: false, hasLocalViewer: false), now: .seconds(time), idleSeconds: 0)
                    == .wait)
        }
    }
}

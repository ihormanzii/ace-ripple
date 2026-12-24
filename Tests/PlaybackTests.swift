import Foundation
import Testing

@testable import AceRippleCore

@MainActor
private final class TestEngine: PlaybackEngine {
    var memoryBytes: Int64? { nil }
    private(set) var stops = 0
    var onStart: () async throws -> Void = {}
    func start() async throws { try await onStart() }
    var viewers = RelaySnapshot(hasViewers: true)
    func snapshot(localID: String) async -> RelaySnapshot { viewers }
    func stop() -> Task<Void, Never>? {
        stops += 1
        return nil
    }
}

@MainActor
struct PlaybackTests {
    private let suite = "AceRippleTests-" + UUID().uuidString
    private let engine = TestEngine()
    private let defaults: UserDefaults
    private let history: PlaybackHistory
    private let player: Player
    private let channel: Channel

    init() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        self.defaults = defaults
        history = PlaybackHistory(defaults: defaults)
        player = Player(defaults: defaults)
        channel = try #require(Channel(String(repeating: "a", count: 40)))
        try #require(
            player.select(URL(filePath: "/System/Applications/QuickTime Player.app", directoryHint: .isDirectory)))
    }

    @Test func historyKeepsTenUniqueChannels() throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        for i in 0...10 {
            history.record(try #require(Channel(String(format: "%040x", i))))
        }
        history.record(channel)
        history.record(channel)
        #expect(history.recentIDs.count == 10)
        #expect(history.recentIDs.first == channel.id)
        #expect(Set(history.recentIDs).count == 10)
        #expect(PlaybackHistory(defaults: defaults).recentIDs == history.recentIDs)
        history.clear()
        #expect(PlaybackHistory(defaults: defaults).recentIDs.isEmpty)
    }

    @Test func stopCancelsStartup() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        var started = false
        var cancelled = false
        engine.onStart = {
            started = true
            defer { cancelled = Task.isCancelled }
            try await Task.sleep(for: .seconds(5))
        }
        let playback = Playback(engine: engine, player: player, history: history) { _, _ in
            Issue.record("Cancelled startup opened a player")
        }
        playback.play(channel)
        try await waitUntil { started }
        playback.stop()
        try await waitUntil { cancelled }
        #expect(!playback.isStarting)
        #expect(playback.currentChannel == nil)
        #expect(history.recentIDs.isEmpty)
        #expect(engine.stops == 1)
    }

    @Test func stopDiscardsLatePlayerCallback() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        var started = false
        var returned = false
        let playback = Playback(engine: engine, player: player, history: history) { _, _ in
            started = true
            try? await Task.sleep(for: .seconds(5))
            returned = true
        }
        playback.play(channel)
        try await waitUntil { started }
        playback.stop()
        try await waitUntil { returned }
        #expect(playback.currentChannel == nil)
        #expect(history.recentIDs.isEmpty)
    }

    @Test func newerChannelSurvivesPlayerError() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        var calls = 0
        var allowFailure = false
        let next = try #require(Channel(String(repeating: "b", count: 40)))
        let playback = Playback(engine: engine, player: player, history: history) { _, _ in
            calls += 1
            if calls == 1 {
                try await waitUntil { allowFailure }
                throw URLError(.cancelled)
            }
        }
        defer { playback.stop() }
        playback.play(channel)
        try await waitUntil { calls == 1 }
        playback.play(next)
        allowFailure = true
        try await waitUntil { !playback.isStarting }
        #expect(calls == 2)
        #expect(playback.currentChannel?.id == next.id)
        #expect(history.recentIDs == [next.id])
    }

    @Test func tvChannelUpdatesMenuWithoutLaunchingPlayerOrChangingHistory() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let tvID = String(repeating: "b", count: 40)
        engine.viewers = RelaySnapshot(hasViewers: true, channelID: tvID)
        var launches = 0
        let playback = Playback(engine: engine, player: player, history: history) { _, _ in launches += 1 }
        defer { playback.stop() }
        playback.play(channel)
        try await waitUntil { playback.currentChannel?.id == tvID }
        #expect(launches == 1)
        #expect(history.recentIDs == [channel.id])
    }

    @Test(arguments: [true, false])
    func playerFailureRespectsExistingViewers(watching: Bool) async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let tvID = String(repeating: "b", count: 40)
        engine.viewers = RelaySnapshot(hasViewers: watching, channelID: watching ? tvID : nil)
        var alerts = 0
        let playback = Playback(
            engine: engine, player: player, history: history,
            openPlayer: { _, _ in throw URLError(.cannotOpenFile) },
            showAlert: { _, _ in alerts += 1 })
        defer { playback.stop() }
        playback.play(channel)
        try await waitUntil { !playback.isStarting }
        #expect(alerts == 1)
        #expect(engine.stops == (watching ? 0 : 1))
        #expect(playback.currentChannel?.id == (watching ? tvID : nil))
        #expect(history.recentIDs.isEmpty)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition())
    }
}

import Foundation
import Observation

@MainActor @Observable
final class PlaybackHistory {
    private static let capacity = 10
    private let defaults: UserDefaults
    private(set) var recentIDs: [String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recentIDs = defaults.stringArray(forKey: Preferences.recentKey) ?? []
    }

    func record(_ channel: Channel) {
        recentIDs.removeAll { $0 == channel.id }
        recentIDs.insert(channel.id, at: 0)
        recentIDs = Array(recentIDs.prefix(Self.capacity))
        defaults.set(recentIDs, forKey: Preferences.recentKey)
    }

    func clear() {
        recentIDs.removeAll()
        defaults.removeObject(forKey: Preferences.recentKey)
    }
}

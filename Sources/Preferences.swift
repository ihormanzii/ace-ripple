import Foundation

enum Preferences {
    static let recentKey = "recent"
    static let playerKey = "player"
    static let bufferKey = "buffer"
    static let idleKey = "idle"
    static let statisticsKey = "statistics"
    static let defaultBuffer = 6
    static let defaultIdle = 90
    static let defaultStatistics = true
    static let bufferRange = 2...30

    static var bufferSeconds: Int {
        let seconds = UserDefaults.standard.integer(forKey: bufferKey)
        return bufferRange.contains(seconds) ? seconds : defaultBuffer
    }
    static var idleSeconds: Int { UserDefaults.standard.object(forKey: idleKey) as? Int ?? defaultIdle }
}

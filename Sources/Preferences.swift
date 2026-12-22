import Foundation

enum Preferences {
    static let recentKey = "recent"
    static let playerKey = "player"
    static let bufferKey = "buffer"
    static let idleKey = "idle"
    static let statisticsKey = "statistics"
    static let defaultBuffer = 6
    static let defaultIdle = 90
    static let idleOptions: [(seconds: Int, label: String)] = [
        (30, "30 seconds"), (defaultIdle, "\(defaultIdle) seconds"), (300, "5 minutes"), (0, "Never"),
    ]
    static let defaultStatistics = true
    static let bufferRange = 2...30

    static var bufferSeconds: Int {
        let seconds = UserDefaults.standard.integer(forKey: bufferKey)
        return bufferRange.contains(seconds) ? seconds : defaultBuffer
    }
    static var idleSeconds: Int {
        guard let value = UserDefaults.standard.object(forKey: idleKey) as? Int,
            idleOptions.contains(where: { $0.seconds == value })
        else { return defaultIdle }
        return value
    }
}

import Foundation

struct Channel {
    static let enginePort: UInt16 = 6878
    static let relayPort: UInt16 = 6888
    static let engine = URL(string: "http://127.0.0.1:\(enginePort)")!
    static let relay = URL(string: "http://127.0.0.1:\(relayPort)")!
    let id: String

    init?(_ input: String) {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let raw: String
        if value.hasPrefix("acestream://") {
            guard let url = URLComponents(string: value), let host = url.host,
                  url.user == nil, url.password == nil, url.port == nil,
                  url.path.isEmpty || url.path == "/" else { return nil }
            raw = host
        } else {
            raw = value
        }
        guard Self.validID(raw) else { return nil }
        id = raw
    }

    static func validID(_ value: String) -> Bool {
        value.wholeMatch(of: /[a-fA-F0-9]{40}/) != nil
    }

    var playback: URL {
        Self.relay.appending(path: "live").appending(queryItems: [URLQueryItem(name: "id", value: id)])
    }

    var status: URL { Self.engine.appending(path: "streams/ace/\(id)/status") }
}

struct AppError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum Preferences {
    static let bufferKey = "buffer"
    static let idleKey = "idle"
    static let statisticsKey = "statistics"
    static let defaultBuffer = 6
    static let defaultIdle = 90
    static let defaultStatistics = true
    static let bufferRange = 2...30

    static var buffer: Int {
        let seconds = UserDefaults.standard.integer(forKey: bufferKey)
        return bufferRange.contains(seconds) ? seconds : defaultBuffer
    }
    static var idleSeconds: Int { UserDefaults.standard.object(forKey: idleKey) as? Int ?? defaultIdle }
}

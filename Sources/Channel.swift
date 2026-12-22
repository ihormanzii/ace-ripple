import Foundation

struct Channel: Equatable {
    static let engine = URL(string: "http://127.0.0.1:6878")!
    static let relay = URL(string: "http://127.0.0.1:6888")!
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
        guard raw.wholeMatch(of: /[0-9a-f]{40}/) != nil else { return nil }
        id = raw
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
    static var buffer: Int {
        let seconds = UserDefaults.standard.integer(forKey: "buffer")
        return (2...30).contains(seconds) ? seconds : 6
    }
    static var idleSeconds: Int { UserDefaults.standard.object(forKey: "idle") as? Int ?? 90 }
}

import Foundation

struct Channel {
    static let enginePort: UInt16 = 6878
    static let relayPort: UInt16 = 6888
    static let engineAddress = "127.0.0.1:\(enginePort)"
    static let engineURL = URL(string: "http://\(engineAddress)")!
    static let relayURL = URL(string: "http://127.0.0.1:\(relayPort)")!
    static let livePath = "/live"
    let id: String

    init?(_ input: String) {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let raw: String
        if value.hasPrefix("acestream://") {
            guard let url = URLComponents(string: value), let host = url.host,
                url.user == nil, url.password == nil, url.port == nil,
                url.path.isEmpty || url.path == "/"
            else { return nil }
            raw = host
        } else {
            raw = value
        }
        guard Self.isValidID(raw) else { return nil }
        id = raw
    }

    static func isValidID(_ value: String) -> Bool {
        value.wholeMatch(of: /[a-fA-F0-9]{40}/) != nil
    }

    static func tvLink(host: String, channel: Channel? = nil) -> String {
        let base = "http://\(host):\(relayPort)\(livePath)"
        return base + (channel.map { "?id=\($0.id)" } ?? "")
    }

    var playbackURL: URL {
        Self.relayURL.appending(path: Self.livePath).appending(queryItems: [URLQueryItem(name: "id", value: id)])
    }

    static func streamURL(for id: String) -> URL {
        engineURL.appending(path: "streams/ace").appending(component: id)
    }

    var statusURL: URL { Self.streamURL(for: id).appending(path: "status") }
}

import Foundation

struct RelayRequest {
    private static let upstreamTimeout: TimeInterval = 60

    enum Failure: String, Error {
        case malformed = "400 Bad Request"
        case notFound = "404 Not Found"
    }

    var selectsChannel: Bool { isGET && hasExplicitID }
    var isGET: Bool { method == "GET" }
    private let hasExplicitID: Bool
    let method: String
    let channelID: String
    let range: String?

    init(_ header: String, currentChannelID: String?) throws(Failure) {
        let lines = header.components(separatedBy: "\r\n")
        let tokens = lines.first?.split(separator: " ") ?? []
        guard tokens.count == 3, tokens[0] == "GET" || tokens[0] == "HEAD",
            tokens[1].hasPrefix("/"), !tokens[1].hasPrefix("//"),
            let url = URLComponents(string: String(tokens[1])), url.fragment == nil
        else { throw .malformed }

        let id = url.query == nil ? currentChannelID : url.queryItems?.first { $0.name == "id" }?.value
        guard url.path == Channel.livePath, let id, Channel.isValidID(id) else { throw .notFound }
        method = String(tokens[0])
        hasExplicitID = url.query != nil
        channelID = id.lowercased()
        let value = lines.dropFirst().first { $0.lowercased().hasPrefix("range:") }?
            .dropFirst(6).trimmingCharacters(in: .whitespaces)
        range = value?.wholeMatch(of: /bytes=([0-9]+-[0-9]*|-[0-9]+)/) == nil ? nil : value
    }

    func upstreamRequest(to url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: Self.upstreamTimeout)
        request.httpMethod = method
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue(range, forHTTPHeaderField: "Range")
        return request
    }
}

extension HTTPURLResponse {
    var isSuccessful: Bool { (200...299).contains(statusCode) }
}

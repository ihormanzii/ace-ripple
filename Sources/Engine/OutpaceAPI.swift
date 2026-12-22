import Foundation

enum OutpaceAPI {
    struct StreamStatistics: Decodable {
        let bitrate: Double?
        let peers: Int?
        let bufferMilliseconds: Double?

        private enum CodingKeys: String, CodingKey {
            case bitrate
            case peers
            case bufferMilliseconds = "buffer_ms"
        }
    }

    static func statistics(for channel: Channel) async -> StreamStatistics? {
        try? await read(channel.statusURL)
    }

    static func version() async throws -> String {
        struct Version: Decodable {
            struct Result: Decodable { let version: String }
            let result: Result
        }
        let url = Channel.engineURL.appending(path: "server/api")
            .appending(queryItems: [URLQueryItem(name: "method", value: "get_version")])
        let response: Version = try await read(url)
        return response.result.version
    }

    private static func read<T: Decodable>(_ url: URL) async throws -> T {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.isSuccessful else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

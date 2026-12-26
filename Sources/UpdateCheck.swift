import Foundation

enum UpdateCheck: Equatable {
    case idle, checking, current
    case available(String)
    case failed

    static let installedVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    static let releases = URL(string: "https://github.com/ihormanzii/ace-ripple/releases/tag/")!

    static func check() async -> Self {
        let url = URL(string: "https://api.github.com/repos/ihormanzii/ace-ripple/releases/latest")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("Ace-Ripple", forHTTPHeaderField: "User-Agent")
        guard let installedVersion,
            let (data, response) = try? await URLSession.shared.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return .failed }
        return result(for: data, installed: installedVersion)
    }

    static func result(for data: Data, installed: String) -> Self {
        struct Release: Decodable {
            let tagName: String
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let format = /[0-9]+\.[0-9]+\.[0-9]+/
        guard let tag = try? decoder.decode(Release.self, from: data).tagName,
            tag.first == "v", installed.wholeMatch(of: format) != nil
        else { return .failed }
        let version = String(tag.dropFirst())
        guard version.wholeMatch(of: format) != nil else { return .failed }
        return version.compare(installed, options: .numeric) == .orderedDescending ? .available(version) : .current
    }
}

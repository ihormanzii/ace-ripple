import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor @Observable
final class Player {
    private let defaults: UserDefaults
    private var selection: String
    private static let knownPlayers = [
        (name: "VLC", id: "org.videolan.vlc"), (name: "IINA", id: "com.colliderli.iina"),
    ]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selection = defaults.string(forKey: Preferences.playerKey) ?? ""
    }

    var url: URL? {
        // Keep 1.0 preferences and auto-detect a player only before the first choice.
        for player in Self.knownPlayers where selection.isEmpty || selection == player.name {
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.id)
            if app != nil || !selection.isEmpty { return app }
        }
        guard !selection.isEmpty else { return nil }
        let saved = URL(filePath: selection, directoryHint: .isDirectory)
        return Self.isValidPlayer(saved) ? saved : nil
    }

    var name: String? {
        url.map { $0.deletingPathExtension().lastPathComponent }
    }

    private static func isValidPlayer(_ url: URL) -> Bool {
        guard url.isFileURL, url.pathExtension.lowercased() == "app",
            let app = Bundle(url: url), let executable = app.executableURL,
            FileManager.default.isExecutableFile(atPath: executable.path)
        else { return false }
        return app.bundleIdentifier != "com.ihormanzii.aceripple"
    }

    @discardableResult
    func select(_ url: URL) -> Bool {
        guard Self.isValidPlayer(url) else { return false }
        selection = url.path
        defaults.set(selection, forKey: Preferences.playerKey)
        return true
    }

    @discardableResult
    func choose() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose a Media Player"
        panel.message = "Choose an installed app that can play HTTP MPEG-TS streams."
        panel.prompt = "Choose"
        panel.directoryURL = .applicationDirectory
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        NSApp.activate()
        guard panel.runModal() == .OK, let app = panel.url else { return nil }
        guard select(app) else {
            let alert = NSAlert()
            alert.messageText = "Choose a different application"
            alert.informativeText = "Select a media player that can open network streams."
            alert.runModal()
            return nil
        }
        return app
    }
}

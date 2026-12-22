import SwiftUI

@main
struct AceRipple: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            RipplePanel(playback: delegate.playback)
        } label: {
            Image(nsImage: RippleMark.menuIcon)
                .accessibilityLabel("Ace Ripple")
        }
        .menuBarExtraStyle(.window)
        Settings { PreferencesView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let playback = Playback()
    private let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGTERM, SIG_IGN)
        termination.setEventHandler { NSApp.terminate(nil) }
        termination.resume()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let link = urls.last { playback.play(Channel(link.absoluteString)) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let shutdown = playback.stop() else { return .terminateNow }
        Task {
            await shutdown.value
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

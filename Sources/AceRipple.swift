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
        Settings { PreferencesView(player: delegate.playback.player) }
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

private struct RipplePanel: View {
    let playback: Playback
    @State private var link = ""
    @AppStorage(Preferences.statisticsKey) private var showsStatistics = Preferences.defaultStatistics
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ace Ripple").font(.headline)
                    Text("Current video player: \(playback.player.name ?? "None")")
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Button("Choose video player") { playback.player.choose() }
                        .buttonStyle(.link).font(.caption)
                }
                Spacer()
                Button {
                    NSApp.activate()
                    openSettings()
                } label: {
                    Image(systemName: "gearshape")
                }.buttonStyle(.plain).help("Settings")
            }
            HStack {
                TextField("Ace Stream link or content ID", text: $link)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if !link.isEmpty { submit(link) } }
                Button {
                    submit(link)
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(.borderedProminent).disabled(link.isEmpty || playback.isStarting)
            }
            Button {
                playback.play(Channel(NSPasteboard.general.string(forType: .string) ?? ""))
            } label: {
                Label("Play from Clipboard", systemImage: "doc.on.clipboard")
            }.disabled(playback.isStarting)
            if playback.isStarting {
                ProgressView("Starting Outpace…").controlSize(.small)
            } else if let channel = playback.currentChannel {
                Divider()
                HStack {
                    Text(channel.id.prefix(12) + "…").monospaced()
                    Spacer()
                    Button("Stop") { playback.stop() }
                }
                if showsStatistics { StreamStatisticsView(channel: channel, engine: playback.engine).id(channel.id) }
            }
            Divider()
            HStack {
                Menu("Recent") {
                    ForEach(playback.history.recentIDs, id: \.self) { id in
                        Button(String(id.prefix(16)) + "…") { playback.play(Channel(id)) }
                    }
                    Divider()
                    Button("Clear History") { playback.history.clear() }
                }.fixedSize().disabled(playback.history.recentIDs.isEmpty)
                Spacer()
                Button("Quit Ace Ripple") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .padding(16).frame(width: 330)
    }

    private func submit(_ text: String) {
        if playback.play(Channel(text)) { link = "" }
    }
}

private struct StreamStatisticsView: View {
    let channel: Channel
    let engine: any PlaybackEngine
    @State private var sample: OutpaceAPI.StreamStatistics?
    @State private var memoryBytes: Int64?

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Bitrate")
                Text(sample?.bitrate.map { String(format: "%.1f Mb/s", $0 / 1e6) } ?? "—")
                Text("Peers")
                Text(sample?.peers.map(String.init) ?? "—")
            }
            GridRow {
                Text("Buffer")
                Text(sample?.bufferMilliseconds.map { String(format: "%.1f s", $0 / 1000) } ?? "—")
                Text("Outpace")
                Text(memoryBytes.map { "\($0 / 1_048_576) MiB" } ?? "—")
            }
        }.font(.caption).monospacedDigit().task {
            while !Task.isCancelled {
                let next = await OutpaceAPI.statistics(for: channel)
                guard !Task.isCancelled else { return }
                sample = next
                memoryBytes = engine.memoryBytes
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }
}

private struct PreferencesView: View {
    let player: Player
    @AppStorage(Preferences.bufferKey) private var bufferSeconds = Preferences.defaultBuffer
    @AppStorage(Preferences.idleKey) private var idleSeconds = Preferences.defaultIdle
    @AppStorage(Preferences.statisticsKey) private var showsStatistics = Preferences.defaultStatistics
    @State private var error: String?

    var body: some View {
        Form {
            LabeledContent("Media player") {
                Text(player.name ?? "None").lineLimit(1).truncationMode(.middle)
                Button("Choose…") { player.choose() }
            }
            Stepper("Startup buffer · \(bufferSeconds) s", value: $bufferSeconds, in: Preferences.bufferRange)
            Picker("Stop after last viewer", selection: $idleSeconds) {
                Text("30 seconds").tag(30)
                Text("90 seconds").tag(90)
                Text("5 minutes").tag(300)
                Text("Never").tag(0)
            }
            Toggle("Show stream statistics", isOn: $showsStatistics)
            Button("Make Default for acestream://") {
                Task {
                    do {
                        try await NSWorkspace.shared.setDefaultApplication(
                            at: Bundle.main.bundleURL, toOpenURLsWithScheme: "acestream")
                        self.error = nil
                    } catch { self.error = error.localizedDescription }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            Text(
                verbatim:
                    "Peers can see your IP. Anyone on your network can watch or change the stream on port \(Channel.relayPort) without a password. Use a trusted network."
            )
            .font(.caption).foregroundStyle(.secondary)
        }.formStyle(.grouped).frame(width: 420, height: 355)
    }
}

import SwiftUI

@main
struct AceRipple: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            RipplePanel()
        } label: {
            Image(nsImage: RippleMark.menuIcon)
                .accessibilityLabel("Ace Ripple")
        }
        .menuBarExtraStyle(.window)
        Settings { PreferencesView() }
    }
}

@MainActor
final class Delegate: NSObject, NSApplicationDelegate {
    private let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGTERM, SIG_IGN)
        termination.setEventHandler { NSApp.terminate(nil) }
        termination.resume()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let link = urls.last { Playback.shared.play(Channel(link.absoluteString)) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let shutdown = Playback.shared.stop() else { return .terminateNow }
        Task {
            await shutdown.value
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

private struct RipplePanel: View {
    private let player = Playback.shared
    @State private var link = ""
    @AppStorage(Preferences.statisticsKey) private var statistics = Preferences.defaultStatistics
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ace Ripple").font(.headline)
                    Text("Current video player: \(Player.shared.name ?? "None")")
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Button("Choose video player") { Player.shared.choose() }
                        .buttonStyle(.link).font(.caption)
                }
                Spacer()
                Button { NSApp.activate(); openSettings() } label: {
                    Image(systemName: "gearshape")
                }.buttonStyle(.plain).help("Settings")
            }
            HStack {
                TextField("Ace Stream link or content ID", text: $link)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if !link.isEmpty { submit(link) } }
                Button { submit(link) } label: { Image(systemName: "play.fill") }
                    .buttonStyle(.borderedProminent).disabled(link.isEmpty || player.starting)
            }
            Button {
                submit(NSPasteboard.general.string(forType: .string) ?? "")
            } label: {
                Label("Play from Clipboard", systemImage: "doc.on.clipboard")
            }.disabled(player.starting)
            if player.starting {
                ProgressView("Starting Outpace…").controlSize(.small)
            } else if let channel = player.current {
                Divider()
                HStack {
                    Text(channel.id.prefix(12) + "…").monospaced()
                    Spacer()
                    Button("Stop") { player.stop() }
                }
                if statistics { Metrics(channel: channel).id(channel.id) }
            }
            Divider()
            HStack {
                Menu("Recent") {
                    ForEach(player.recent, id: \.self) { id in
                        Button(String(id.prefix(16)) + "…") { player.play(Channel(id)) }
                    }
                    Divider()
                    Button("Clear History") { player.clearHistory() }
                }.fixedSize().disabled(player.recent.isEmpty)
                Spacer()
                Button("Quit Ace Ripple") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .padding(16).frame(width: 330)
    }

    private func submit(_ text: String) {
        let channel = Channel(text)
        if channel != nil { link = "" }
        player.play(channel)
    }
}

private struct Metrics: View {
    struct Sample: Decodable {
        let bitrate: Double?
        let peers: Int?
        let buffer_ms: Double?
    }
    let channel: Channel
    @State private var sample: Sample?
    @State private var memory: Int64?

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
                Text(sample?.buffer_ms.map { String(format: "%.1f s", $0 / 1000) } ?? "—")
                Text("Outpace")
                Text(memory.map { "\($0 / 1_048_576) MiB" } ?? "—")
            }
        }.font(.caption).monospacedDigit().task {
            while !Task.isCancelled {
                sample = await Outpace.read(channel.status)
                memory = Playback.shared.engine.memoryBytes
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }
}

private struct PreferencesView: View {
    @AppStorage(Preferences.bufferKey) private var buffer = Preferences.defaultBuffer
    @AppStorage(Preferences.idleKey) private var idle = Preferences.defaultIdle
    @AppStorage(Preferences.statisticsKey) private var stats = Preferences.defaultStatistics
    @State private var error: String?

    var body: some View {
        Form {
            LabeledContent("Media player") {
                Text(Player.shared.name ?? "None").lineLimit(1).truncationMode(.middle)
                Button("Choose…") { Player.shared.choose() }
            }
            Stepper("Startup buffer · \(buffer) s", value: $buffer, in: Preferences.bufferRange)
            Picker("Stop after last viewer", selection: $idle) {
                Text("30 seconds").tag(30)
                Text("90 seconds").tag(90)
                Text("5 minutes").tag(300)
                Text("Never").tag(0)
            }
            Toggle("Show stream statistics", isOn: $stats)
            Button("Make Default for acestream://") {
                Task {
                    do {
                        try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: "acestream")
                        self.error = nil
                    } catch { self.error = error.localizedDescription }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            Text(verbatim: "P2P playback shares your IP with peers. Ports \(Channel.enginePort) and \(Channel.relayPort) are open without authentication while streaming. Use a trusted network.")
                .font(.caption).foregroundStyle(.secondary)
        }.formStyle(.grouped).frame(width: 420, height: 355)
    }
}

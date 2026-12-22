import SwiftUI

struct RipplePanel: View {
    let playback: Playback
    @State private var link = ""
    @AppStorage(Preferences.statisticsKey) private var showsStatistics = Preferences.defaultStatistics
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Ace Ripple").font(.headline)
                        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                            as? String
                        {
                            Text(verbatim: "v\(version)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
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
            TVLinksView(channel: playback.currentChannel)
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

import SwiftUI

struct RipplePanel: View {
    let playback: Playback
    @State private var update = UpdateCheck.idle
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
                        if let version = UpdateCheck.installedVersion {
                            Text(verbatim: "v\(version)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    updateButton.font(.caption)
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
            let canSubmit = !link.isEmpty && !playback.isStarting
            HStack {
                TextField("Ace Stream link or content ID", text: $link)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if canSubmit { submit() } }
                Button {
                    submit()
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(.borderedProminent).disabled(!canSubmit)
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

    @ViewBuilder private var updateButton: some View {
        if case .available(let version) = update {
            Link("Get v\(version) on GitHub", destination: UpdateCheck.releases.appending(component: "v\(version)"))
        } else {
            Button {
                update = .checking
                Task { update = await UpdateCheck.check() }
            } label: {
                switch update {
                case .idle, .available: Text("Check for Updates…")
                case .checking: Text("Checking…")
                case .current: Text("Up to date · Check again")
                case .failed: Text("Check failed · Try again")
                }
            }
            .buttonStyle(.link).disabled(update == .checking)
        }
    }

    private func submit() {
        if playback.play(Channel(link)) { link = "" }
    }
}

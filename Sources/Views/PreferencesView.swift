import SwiftUI

struct PreferencesView: View {
    @AppStorage(Preferences.bufferKey) private var bufferSeconds = Preferences.defaultBuffer
    @AppStorage(Preferences.idleKey) private var idleSeconds = Preferences.defaultIdle
    @AppStorage(Preferences.statisticsKey) private var showsStatistics = Preferences.defaultStatistics
    @State private var error: String?

    var body: some View {
        Form {
            Stepper("Startup buffer · \(bufferSeconds) s", value: $bufferSeconds, in: Preferences.bufferRange)
            Picker("Stop after last viewer", selection: $idleSeconds) {
                ForEach(Preferences.idleOptions, id: \.self) { seconds in
                    Text(
                        seconds == 0
                            ? "Never"
                            : Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
                    ).tag(seconds)
                }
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
        }.formStyle(.grouped).frame(width: 420, height: 315)
    }
}

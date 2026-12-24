import SwiftUI
import SystemConfiguration

struct TVLinksView: View {
    let channel: Channel?
    @State private var expanded = false
    @State private var addresses: [String] = []
    @State private var address = ""

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Start playback on this Mac, then open a link on a TV on the same trusted network.")
                if addresses.count > 1 {
                    Picker("Mac IP", selection: $address) {
                        ForEach(addresses, id: \.self) { Text($0) }
                    }
                }
                if address.isEmpty {
                    Text("Connect to Wi-Fi or Ethernet, then reopen this section.")
                }
                let host = address.isEmpty ? "MAC-IP" : address
                if let server = URL(string: "http://\(host):\(Channel.relayPort)") {
                    link("Current stream", Channel.liveURL(on: server), enabled: !address.isEmpty)
                    link(
                        "Specific channel", Channel.liveURL(on: server, id: channel?.id ?? "CONTENT_ID"),
                        enabled: !address.isEmpty && channel != nil)
                }
                Text(
                    verbatim:
                        "To switch channels, replace the ID with 40 hex characters. The Outpace API on port \(Channel.enginePort) is Mac-only."
                )
                .foregroundStyle(.secondary)
            }
            .font(.caption).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
        } label: {
            Label("Watch on TV", systemImage: "tv")
        }
        .onChange(of: expanded, initial: true) { _, open in
            if open { refresh() }
        }
    }

    private func link(_ title: String, _ url: URL, enabled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).bold()
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .buttonStyle(.link).help("Copy \(title.lowercased()) link").disabled(!enabled)
            }
            Text(verbatim: url.absoluteString).monospaced().fixedSize(horizontal: false, vertical: true).textSelection(
                .enabled)
        }
    }

    private func refresh() {
        let pattern = "State:/Network/Interface/en[0-9]+/IPv4"
        let interfaces = SCDynamicStoreCopyMultiple(nil, nil, [pattern] as CFArray) as? [String: [String: Any]] ?? [:]
        addresses = interfaces.keys.sorted().flatMap { interfaces[$0]?["Addresses"] as? [String] ?? [] }
        if !addresses.contains(address) { address = addresses.first ?? "" }
    }
}

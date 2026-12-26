import SwiftUI

struct TVLinksView: View {
    let channel: Channel?
    @State private var expanded = false
    @State private var addresses: [TVAddress] = []
    @State private var address = ""

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Start playback on this Mac, then open a link on a TV on the same trusted network.")
                if addresses.count > 1 {
                    Picker("Mac IP", selection: $address) {
                        ForEach(addresses, id: \.ip) { item in
                            Text(verbatim: "\(item.interface) · \(item.ip)").tag(item.ip)
                        }
                    }
                }
                if address.isEmpty {
                    Text("Connect to Wi-Fi or Ethernet, then reopen this section.")
                }
                link("Current stream")
                link("Specific channel", id: channel?.id ?? "CONTENT_ID")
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
        .onAppear { if expanded { refresh() } }
        .onChange(of: expanded) { _, open in if open { refresh() } }
    }

    private func linkURL(id: String?) -> URL? {
        let host = address.isEmpty ? "MAC-IP" : address
        guard let server = URL(string: "http://\(host):\(Channel.relayPort)") else { return nil }
        return Channel.liveURL(on: server, id: id)
    }

    private func link(_ title: String, id: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).bold()
                Spacer()
                Button {
                    refresh()
                    guard !address.isEmpty, let url = linkURL(id: id) else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .buttonStyle(.link).help("Copy \(title.lowercased()) link").disabled(
                    address.isEmpty || (id != nil && channel == nil))
            }
            Text(verbatim: linkURL(id: id)?.absoluteString ?? "").monospaced().fixedSize(
                horizontal: false, vertical: true
            ).textSelection(
                .enabled)
        }
    }

    private func refresh() {
        addresses = TVAddress.available()
        if !addresses.contains(where: { $0.ip == address }) { address = addresses.first?.ip ?? "" }
    }
}

import Foundation
import SystemConfiguration

struct TVAddress {
    let ip: String
    let interface: String

    static func available() -> [Self] {
        let pattern = "State:/Network/Interface/en[0-9]+/IPv4"
        let state = SCDynamicStoreCopyMultiple(nil, nil, [pattern] as CFArray) as? [String: [String: Any]] ?? [:]
        var names: [String: String] = [:]
        for interface in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
            guard let device = SCNetworkInterfaceGetBSDName(interface) as String? else { continue }
            let type = SCNetworkInterfaceGetInterfaceType(interface) as String?
            if type == kSCNetworkInterfaceTypeIEEE80211 as String {
                names[device] = "Wi-Fi"
            } else if type == kSCNetworkInterfaceTypeEthernet as String {
                names[device] = "Ethernet"
            } else {
                names[device] = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String?
            }
        }
        return state.keys.sorted().flatMap { key -> [Self] in
            guard let device = key.split(separator: "/").dropLast().last,
                let ips = state[key]?["Addresses"] as? [String]
            else { return [] }
            let name = names[String(device)] ?? String(device)
            return ips.map { TVAddress(ip: $0, interface: name) }
        }
    }
}

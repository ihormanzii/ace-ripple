import Foundation

@main
struct RelayHarness {
    static func main() throws {
        let port = UInt16(CommandLine.arguments[1])!
        let target = CommandLine.arguments[2]
        let relay = try LiveRelay(port: port, loopback: true) { id in
            URL(string: target.replacingOccurrences(of: "{id}", with: id))!
        }
        Task.detached {
            while readLine() != nil {
                let status = await relay.hasViewers() ? "active" : "idle"
                FileHandle.standardOutput.write(Data((status + "\n").utf8))
            }
        }
        dispatchMain()
    }
}

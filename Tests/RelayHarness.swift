import Foundation

@main
struct RelayHarness {
    static func main() throws {
        guard CommandLine.arguments.count == 3, let port = UInt16(CommandLine.arguments[1]),
            let target = URL(string: CommandLine.arguments[2]), target.host == "127.0.0.1"
        else { throw URLError(.badURL) }
        let relay = try LiveRelay(port: port, loopback: true) { id in
            target.appending(component: id)
        }
        Task.detached {
            while let command = readLine() {
                let snapshot = await relay.snapshot(localID: command)
                let status =
                    command == "status" ? (snapshot.hasViewers ? "active" : "idle") : (snapshot.channelID ?? "none")
                FileHandle.standardOutput.write(Data((status + "\n").utf8))
            }
        }
        dispatchMain()
    }
}

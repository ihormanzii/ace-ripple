import Foundation

@MainActor
final class Outpace {
    private var process: Process?
    private var relay: LiveRelay?
    private var buffer: Int?

    var memoryBytes: Int64? {
        guard let process, process.isRunning else { return nil }
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(process.processIdentifier, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
        return Int64(info.pti_resident_size)
    }

    func start() async throws {
        let seconds = Preferences.buffer
        if let process, process.isRunning, relay?.isReady == true, buffer == seconds, await healthy() { return }
        stop()
        guard let executable = Bundle.main.url(forAuxiliaryExecutable: "outpace") else {
            throw AppError("The bundled Outpace executable is missing.")
        }
        let busy = await Self.relayStatus()
        guard busy == nil, !(await healthy()) else { throw AppError("Ports 6878 and 6888 must be free. Quit the previous engine first.") }
        let directory = URL.applicationSupportDirectory.appending(path: "Ace Ripple", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let child = Process()
        child.executableURL = executable
        child.arguments = ["serve"]
        child.currentDirectoryURL = directory
        child.environment = [
            "HOME": directory.path(), "PATH": "/usr/bin:/bin",
            "OUTPACE_BIND": "0.0.0.0:6878", "OUTPACE_RTMP_BIND": "127.0.0.1:0",
            "OUTPACE_DATA_DIR": directory.appending(path: "Engine").path(),
            "OUTPACE_CACHE_DIR": directory.appending(path: "Cache").path(),
            "OUTPACE_ENABLE_INBOUND": "false", "OUTPACE_ENABLE_SEEDING": "false",
            "OUTPACE_ENABLE_PORT_MAPPING": "false", "OUTPACE_PREBUFFER_MS": String(seconds * 1000),
            "OUTPACE_PREBUFFER_TIMEOUT_MS": String(max(15, seconds) * 1000)
        ]
        try child.run()
        process = child
        buffer = seconds
        do {
            relay = try LiveRelay { id in
                Channel.engine.appending(path: "streams/ace").appending(component: id)
            }
        } catch {
            stop()
            throw error
        }
        let deadline = ContinuousClock.now + .seconds(5)
        while child.isRunning && ContinuousClock.now < deadline {
            if relay?.isReady == true, await healthy(), child.isRunning { return }
            try await Task.sleep(for: .milliseconds(35))
        }
        stop()
        throw AppError("Outpace failed to start. Check that ports 6878 and 6888 are available.")
    }

    static func relayStatus() async -> Int? {
        let url = Channel.relay.appending(path: "clients")
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1)
        let result = try? await URLSession.shared.data(for: request)
        return (result?.1 as? HTTPURLResponse)?.statusCode
    }

    private func healthy() async -> Bool {
        struct Version: Decodable {
            struct Result: Decodable { let version: String }
            let result: Result
        }
        let url = Channel.engine.appending(path: "server/api")
            .appending(queryItems: [URLQueryItem(name: "method", value: "get_version")])
        let version: Version? = await Self.read(url)
        return version?.result.version == "1.5.1"
    }

    static func read<T: Decodable>(_ url: URL) async -> T? {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    func stop() {
        relay?.stop()
        relay = nil
        if let process, process.isRunning {
            process.interrupt()
            process.waitUntilExit()
        }
        process = nil
    }
}

import Foundation

@MainActor
final class Outpace {
    struct StreamStatistics: Decodable {
        let bitrate: Double?
        let peers: Int?
        let bufferMilliseconds: Double?

        private enum CodingKeys: String, CodingKey {
            case bitrate
            case peers
            case bufferMilliseconds = "buffer_ms"
        }
    }

    static func statistics(for channel: Channel) async -> StreamStatistics? {
        await read(channel.statusURL)
    }

    private var process: Process?
    private var relay: LiveRelay?
    private var bufferSeconds: Int?
    private var shutdownTask: Task<Void, Never>?
    private static let ports = "\(Channel.enginePort) and \(Channel.relayPort)"

    var memoryBytes: Int64? {
        guard let process, process.isRunning else { return nil }
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(process.processIdentifier, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
        return Int64(info.pti_resident_size)
    }

    func start() async throws {
        let seconds = Preferences.bufferSeconds
        if let process, process.isRunning, relay?.isReady == true, bufferSeconds == seconds, await isHealthy() {
            return
        }
        await stop()?.value
        guard let executable = Bundle.main.url(forAuxiliaryExecutable: "outpace") else {
            throw EngineError("The bundled Outpace executable is missing.")
        }
        let relayResponse = await Self.request(Channel.relayURL.appending(path: "clients"))
        guard relayResponse == nil, !(await isHealthy()) else {
            throw EngineError("Ports \(Self.ports) must be free. Quit the previous engine first.")
        }
        let directory = URL.applicationSupportDirectory.appending(path: "Ace Ripple", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let child = Process()
        child.executableURL = executable
        child.arguments = ["serve"]
        child.currentDirectoryURL = directory
        child.environment = [
            "HOME": directory.path(), "PATH": "/usr/bin:/bin",
            "OUTPACE_BIND": Channel.engineAddress, "OUTPACE_RTMP_BIND": "127.0.0.1:0",
            "OUTPACE_DATA_DIR": directory.appending(path: "Engine").path(),
            "OUTPACE_CACHE_DIR": directory.appending(path: "Cache").path(),
            "OUTPACE_ENABLE_INBOUND": "false", "OUTPACE_ENABLE_SEEDING": "false",
            "OUTPACE_ENABLE_PORT_MAPPING": "false", "OUTPACE_PREBUFFER_MS": String(seconds * 1000),
            "OUTPACE_PREBUFFER_TIMEOUT_MS": String(max(15, seconds) * 1000),
        ]
        try child.run()
        process = child
        bufferSeconds = seconds
        do {
            relay = try LiveRelay { id in
                Channel.engineURL.appending(path: "streams/ace").appending(component: id)
            }
        } catch {
            stop()
            throw error
        }
        let deadline = ContinuousClock.now + .seconds(5)
        while child.isRunning && ContinuousClock.now < deadline {
            if relay?.isReady == true, await isHealthy(), child.isRunning { return }
            try await Task.sleep(for: .milliseconds(35))
        }
        stop()
        throw EngineError("Outpace failed to start. Check that ports \(Self.ports) are available.")
    }

    func hasViewers() async -> Bool {
        await relay?.hasViewers() ?? false
    }

    private func isHealthy() async -> Bool {
        struct Version: Decodable {
            struct Result: Decodable { let version: String }
            let result: Result
        }
        let url = Channel.engineURL.appending(path: "server/api")
            .appending(queryItems: [URLQueryItem(name: "method", value: "get_version")])
        let version: Version? = await Self.read(url)
        guard let expected = Bundle.main.object(forInfoDictionaryKey: "OutpaceVersion") as? String else { return false }
        return version?.result.version == expected
    }

    private static func request(_ url: URL) async -> (Data, URLResponse)? {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1)
        return try? await URLSession.shared.data(for: request)
    }

    private static func read<T: Decodable>(_ url: URL) async -> T? {
        guard let (data, response) = await request(url),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    @discardableResult
    func stop() -> Task<Void, Never>? {
        relay?.stop()
        relay = nil
        guard let child = process else { return shutdownTask }
        process = nil
        shutdownTask = Task { await Self.stopChild(child) }
        return shutdownTask
    }

    static func stopChild(_ child: Process) async {
        guard child.isRunning else { return }
        child.interrupt()
        let deadline = ContinuousClock.now + .seconds(2)
        while child.isRunning && ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        if child.isRunning {
            kill(child.processIdentifier, SIGKILL)
            // Give Foundation time to observe the exit before a restart reuses the ports.
            for _ in 0..<20 {
                guard child.isRunning else { return }
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
    }
}

private struct EngineError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

import Foundation
import Network

@MainActor
final class Outpace {
    private static let startupTimeout: Duration = .seconds(5)
    private static let startupPollInterval: Duration = .milliseconds(35)
    private static let portProbeTimeout: DispatchTimeInterval = .seconds(1)
    private static let shutdownTimeout: Duration = .seconds(2)
    private static let exitPollInterval: Duration = .milliseconds(25)
    private static let minimumPrebufferTimeout = 15

    private var process: Process?
    private var relay: LiveRelay?
    private var bufferSeconds: Int?
    private var shutdownTask: Task<Void, Never>?

    var memoryBytes: Int64? {
        guard let process, process.isRunning else { return nil }
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(process.processIdentifier, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
        return Int64(info.pti_resident_size)
    }

    func start() async throws {
        try Task.checkCancellation()
        guard let expected = Bundle.main.object(forInfoDictionaryKey: "OutpaceVersion") as? String,
            let executable = Bundle.main.url(forAuxiliaryExecutable: "outpace")
        else {
            throw EngineError.missingEngine
        }
        let seconds = Preferences.bufferSeconds
        let reuse = await canReuse(buffer: seconds, version: expected)
        try Task.checkCancellation()
        if reuse { return }
        await stop()?.value
        try Task.checkCancellation()
        try await Self.checkPort(Channel.enginePort)
        try await Self.checkPort(Channel.relayPort)
        try Task.checkCancellation()
        let child = try Self.makeProcess(executable: executable, bufferSeconds: seconds)
        let listener = try LiveRelay(source: Channel.streamURL)
        relay = listener
        do {
            try child.run()
            process = child
            bufferSeconds = seconds
            try await waitForStartup(child, listener: listener, expected: expected)
        } catch {
            if relay === listener { await stop()?.value }
            throw error
        }
    }

    private func canReuse(buffer: Int, version: String) async -> Bool {
        guard let process, process.isRunning, let relay, relay.readiness == .ready else { return false }
        // Reconfigure only when no player depends on the running engine.
        if await relay.snapshot().hasViewers { return process.isRunning }
        guard bufferSeconds == buffer else { return false }
        return (try? await OutpaceAPI.version()) == version && process.isRunning
    }

    private static func makeProcess(executable: URL, bufferSeconds seconds: Int) throws -> Process {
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
            "OUTPACE_PREBUFFER_TIMEOUT_MS": String(max(Self.minimumPrebufferTimeout, seconds) * 1000),
        ]
        return child
    }

    private func waitForStartup(_ child: Process, listener: LiveRelay, expected: String) async throws {
        let deadline = ContinuousClock.now + Self.startupTimeout
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            guard child.isRunning else { throw EngineError.exited(child.terminationStatus) }
            switch listener.readiness {
            case .ready:
                if let actual = try? await OutpaceAPI.version() {
                    try Task.checkCancellation()
                    guard actual == expected else { throw EngineError.versionMismatch(expected, actual) }
                    if child.isRunning { return }
                }
            case .failed(let error), .waiting(let error):
                if error == .posix(.EADDRINUSE) { throw EngineError.portInUse(Channel.relayPort) }
                throw EngineError.listener(error)
            case .cancelled: throw CancellationError()
            default: break
            }
            try await Task.sleep(for: Self.startupPollInterval)
        }
        throw EngineError.timeout
    }

    // A TCP probe distinguishes a listener from sockets still in TIME_WAIT.
    // Do not send HTTP requests to an unknown service.
    private static func checkPort(_ port: UInt16) async throws {
        guard let endpoint = NWEndpoint.Port(rawValue: port) else { throw NWError.posix(.EINVAL) }
        let connection = NWConnection(host: "127.0.0.1", port: endpoint, using: .tcp)
        defer { connection.cancel() }
        let (states, continuation) = AsyncStream<NWConnection.State>.makeStream()
        connection.stateUpdateHandler = { continuation.yield($0) }
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + portProbeTimeout) { continuation.finish() }
        for await state in states {
            switch state {
            case .ready: throw EngineError.portInUse(port)
            case .waiting(.posix(.ECONNREFUSED)), .failed(.posix(.ECONNREFUSED)): return
            case .waiting(let error), .failed(let error): throw error
            default: continue
            }
        }
        try Task.checkCancellation()
        throw EngineError.portCheckTimeout(port)
    }

    func snapshot(localID: String) async -> RelaySnapshot {
        await relay?.snapshot(localID: localID) ?? RelaySnapshot()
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
        await waitForExit(child, timeout: shutdownTimeout)
        if child.isRunning {
            kill(child.processIdentifier, SIGKILL)
            await waitForExit(child, timeout: .milliseconds(500))
        }
    }

    private static func waitForExit(_ child: Process, timeout: Duration) async {
        let deadline = ContinuousClock.now + timeout
        while child.isRunning && ContinuousClock.now < deadline {
            try? await Task.sleep(for: exitPollInterval)
        }
    }
}

enum EngineError: LocalizedError {
    case missingEngine
    case portInUse(UInt16)
    case portCheckTimeout(UInt16)
    case exited(Int32)
    case listener(NWError)
    case versionMismatch(String, String)
    case timeout

    var errorDescription: String? {
        switch self {
        case .missingEngine: "Outpace or its version is missing. Reinstall Ace Ripple."
        case .portCheckTimeout(let port): "Timed out checking port \(port)."
        case .portInUse(let port): "Port \(port) is in use. Quit the app using it and try again."
        case .exited(let code): "Outpace exited during startup (status \(code))."
        case .listener(let error):
            "Cannot start the TV relay on port \(Channel.relayPort). \(error.localizedDescription)"
        case .versionMismatch(let expected, let actual): "Expected Outpace \(expected), received \(actual)."
        case .timeout: "Outpace did not respond on port \(Channel.enginePort) in time."
        }
    }
}

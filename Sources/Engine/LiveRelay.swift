import Foundation
import Network
import Synchronization

final class LiveRelay: Sendable {
    enum Limits {
        static let viewers = 128
        static let transportPacketBytes = 188
        static let headerBytes = 16 * 1024
        static let headerTimeout: DispatchTimeInterval = .seconds(5)
        static let stallTimeout: DispatchTimeInterval = .seconds(12)
        static let slowClientTimeout: DispatchTimeInterval = .seconds(30)
        static let pauseBytes = 512 * 1024
        static let resumeBytes = 128 * 1024
        static let retryDelays = [1, 2, 4, 8, 8, 8]
        static let stableStream: Duration = .seconds(10)
    }

    private struct State {
        var viewers: [ObjectIdentifier: Viewer] = [:]
        var currentChannelID: String?
        var stopped = false
    }

    private let queue = DispatchQueue(label: "com.ihormanzii.aceripple.relay", qos: .userInitiated)
    private let listener: NWListener
    private let state = Mutex(State())
    private let listenerState = Mutex<NWListener.State>(.setup)
    private let source: @Sendable (String) -> URL
    var readiness: NWListener.State { listenerState.withLock { $0 } }

    init(port: UInt16 = Channel.relayPort, loopback: Bool = false, source: @escaping @Sendable (String) -> URL) throws {
        self.source = source
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        if loopback { parameters.requiredInterfaceType = .loopback }
        guard let endpoint = NWEndpoint.Port(rawValue: port) else { throw NWError.posix(.EINVAL) }
        listener = try NWListener(using: parameters, on: endpoint)
        listener.stateUpdateHandler = { [weak self] state in
            self?.listenerState.withLock { $0 = state }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else {
                connection.cancel()
                return
            }
            let viewer = Viewer(connection, queue: self.queue, relay: self)
            let accepted = self.state.withLock { state in
                guard !state.stopped, state.viewers.count < Limits.viewers else { return false }
                state.viewers[ObjectIdentifier(viewer)] = viewer
                return true
            }
            if accepted { viewer.start() } else { connection.cancel() }
        }
        listener.start(queue: queue)
    }

    func hasViewers() async -> Bool {
        await withCheckedContinuation { result in
            queue.async {
                result.resume(returning: self.state.withLock { $0.viewers.values.contains { $0.isStreaming } })
            }
        }
    }

    func stop() {
        listener.cancel()
        queue.async { [self] in
            let viewers = state.withLock { state in
                state.stopped = true
                return Array(state.viewers.values)
            }
            for viewer in viewers { viewer.close() }
        }
    }

    func route(_ viewer: Viewer, request: String) {
        do {
            let parsed = try RelayRequest(request, currentChannelID: state.withLock { $0.currentChannelID })
            viewer.play(parsed.upstreamRequest(to: source(parsed.channelID)), channelID: parsed.channelID)
        } catch {
            viewer.finish(error.rawValue)
        }
    }

    func didStart(_ channelID: String) {
        state.withLock { $0.currentChannelID = channelID }
    }

    func remove(_ viewer: Viewer) {
        _ = state.withLock { $0.viewers.removeValue(forKey: ObjectIdentifier(viewer)) }
    }
}

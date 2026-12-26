import Foundation
import Network
import Synchronization

struct RelaySnapshot: Sendable {
    var hasViewers = false
    var hasLocalViewer = false
    var channelID: String?
}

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
        var nextOrder = 0
        var selectedOrder = 0
        var stopped = false
        var readiness: NWListener.State = .setup

        func snapshot(localID: String?) -> RelaySnapshot {
            var snapshot = RelaySnapshot()
            var newestOrder = 0
            for viewer in viewers.values where viewer.isStreaming {
                snapshot.hasViewers = true
                guard let id = viewer.activeID else { continue }
                if id == localID && viewer.isLocal {
                    return RelaySnapshot(hasViewers: true, hasLocalViewer: true, channelID: id)
                }
                if viewer.order > newestOrder {
                    newestOrder = viewer.order
                    snapshot.channelID = id
                }
            }
            return snapshot
        }
    }

    private let queue = DispatchQueue(label: "com.ihormanzii.aceripple.relay", qos: .userInitiated)
    private let listener: NWListener
    private let state = Mutex(State())
    let source: @Sendable (String) -> URL
    var readiness: NWListener.State { state.withLock { $0.readiness } }

    init(port: UInt16 = Channel.relayPort, loopback: Bool = false, source: @escaping @Sendable (String) -> URL) throws {
        self.source = source
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        if loopback { parameters.requiredInterfaceType = .loopback }
        guard let endpoint = NWEndpoint.Port(rawValue: port) else { throw NWError.posix(.EINVAL) }
        listener = try NWListener(using: parameters, on: endpoint)
        listener.stateUpdateHandler = { [weak self] state in
            self?.state.withLock { $0.readiness = state }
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

    func snapshot(localID: String? = nil) async -> RelaySnapshot {
        await withCheckedContinuation { result in
            queue.async {
                result.resume(returning: self.state.withLock { $0.snapshot(localID: localID) })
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
            let (currentID, order) = state.withLock {
                $0.nextOrder += 1
                return ($0.currentChannelID, $0.nextOrder)
            }
            let parsed = try RelayRequest(request, currentChannelID: currentID)
            viewer.play(parsed, order: order)
        } catch {
            viewer.finish(error.rawValue)
        }
    }

    func didStart(_ channelID: String, order: Int) {
        state.withLock { state in
            // A slow response must not undo a newer successful selection.
            guard order > state.selectedOrder else { return }
            state.selectedOrder = order
            state.currentChannelID = channelID
        }
    }

    func remove(_ viewer: Viewer) {
        _ = state.withLock { $0.viewers.removeValue(forKey: ObjectIdentifier(viewer)) }
    }
}

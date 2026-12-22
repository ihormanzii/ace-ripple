import Foundation
import Network
import Synchronization

final class LiveRelay: Sendable {
    private enum Limits {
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

    private func route(_ viewer: Viewer, request: String) {
        do {
            let parsed = try RelayRequest(request, currentChannelID: state.withLock { $0.currentChannelID })
            viewer.play(parsed.upstreamRequest(to: source(parsed.channelID)), channelID: parsed.channelID)
        } catch {
            viewer.finish(error.rawValue)
        }
    }

    // NWConnection, the timer and the serial URLSession delegate all use the same queue.
    // Never read or mutate a Viewer's fields outside that queue.
    private final class Viewer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let client: NWConnection
        private let queue: DispatchQueue
        private weak var relay: LiveRelay?
        private var header = Data()
        private var request: URLRequest?
        private var channelID: String?
        private var session: URLSession?
        private var task: URLSessionDataTask?
        private var retries = 0
        private var hasSentHeader = false
        private var isLive = false
        private var packetSize = 1
        private var remainder = Data()
        private var queuedBytes = 0
        private var isPaused = false
        private var connectedAt = ContinuousClock.now
        private var isClosed = false
        private let timeout: DispatchSourceTimer
        var isStreaming: Bool { request?.httpMethod == "GET" && !isClosed }

        init(_ client: NWConnection, queue: DispatchQueue, relay: LiveRelay) {
            self.client = client
            self.queue = queue
            self.relay = relay
            timeout = DispatchSource.makeTimerSource(queue: queue)
        }

        func start() {
            timeout.setEventHandler { [weak self] in
                guard let self else { return }
                if self.isLive && !self.isPaused { self.task?.cancel() } else { self.close() }
            }
            timeout.schedule(deadline: .now() + Limits.headerTimeout)
            timeout.activate()
            client.stateUpdateHandler = { [weak self] state in
                if case .failed = state { self?.close() }
            }
            client.start(queue: queue)
            receive()
        }

        private func receive() {
            client.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, end, error in
                guard let self, !isClosed else { return }
                guard error == nil, !end, request == nil, let data else {
                    close()
                    return
                }
                header.append(data)
                guard header.count <= Limits.headerBytes else {
                    finish("431 Request Header Fields Too Large")
                    return
                }
                if let boundary = header.range(of: Data("\r\n\r\n".utf8)) {
                    timeout.schedule(deadline: .distantFuture)
                    let text = String(decoding: header[..<boundary.lowerBound], as: UTF8.self)
                    relay?.route(self, request: text)
                    if request != nil && !isClosed { receive() }  // Detect a player disconnect even during backoff.
                } else {
                    receive()
                }
            }
        }

        func play(_ upstream: URLRequest, channelID: String) {
            self.channelID = channelID
            request = upstream
            let callbacks = OperationQueue()
            callbacks.maxConcurrentOperationCount = 1
            callbacks.underlyingQueue = queue
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.httpCookieStorage = nil
            config.timeoutIntervalForResource = .infinity
            session = URLSession(configuration: config, delegate: self, delegateQueue: callbacks)
            connect()
        }

        private func connect() {
            guard !isClosed, let request, let session else { return }
            remainder.removeAll(keepingCapacity: true)
            isLive = false
            isPaused = false
            task = session.dataTask(with: request)
            task?.resume()
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }

        func urlSession(
            _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
            completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
        ) {
            guard !isClosed, let http = response as? HTTPURLResponse, http.isSuccessful else {
                completionHandler(.cancel)
                return
            }
            isLive = request?.httpMethod == "GET" && http.expectedContentLength < 0 && http.statusCode != 206
            packetSize = isLive && http.mimeType?.lowercased() == "video/mp2t" ? Limits.transportPacketBytes : 1
            connectedAt = .now
            if !hasSentHeader {
                if request?.httpMethod == "GET", let channelID {
                    relay?.state.withLock { $0.currentChannelID = channelID }
                }
                var fields = ""
                for key in ["Content-Type", "Content-Length", "Content-Range", "Accept-Ranges"] {
                    if let value = http.value(forHTTPHeaderField: key), !value.contains(where: { $0.isNewline }) {
                        fields += "\(key): \(value)\r\n"
                    }
                }
                let status = http.statusCode == 206 ? "206 Partial Content" : "\(http.statusCode) OK"
                sendHeader(status, fields)
            }
            if isLive { timeout.schedule(deadline: .now() + Limits.stallTimeout) }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !isClosed else { return }
            if isLive && !isPaused { timeout.schedule(deadline: .now() + Limits.stallTimeout) }
            if connectedAt.duration(to: .now) > Limits.stableStream { retries = 0 }
            // Do not splice a partial TS packet onto the next upstream connection.
            var bytes = remainder
            bytes.append(data)
            let tail = bytes.count % packetSize
            remainder = Data(bytes.suffix(tail))
            bytes.removeLast(tail)
            guard !bytes.isEmpty else { return }
            let size = bytes.count
            queuedBytes += size
            if queuedBytes >= Limits.pauseBytes && !isPaused {
                isPaused = true
                dataTask.suspend()
                timeout.schedule(deadline: .now() + Limits.slowClientTimeout)
            }
            client.send(
                content: bytes,
                completion: .contentProcessed { [weak self] error in
                    guard let self, !isClosed else { return }
                    if error != nil {
                        close()
                        return
                    }
                    queuedBytes -= size
                    if isPaused && queuedBytes < Limits.resumeBytes {
                        isPaused = false
                        timeout.schedule(deadline: isLive ? .now() + Limits.stallTimeout : .distantFuture)
                        task?.resume()
                    }
                })
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard !isClosed else { return }
            timeout.schedule(deadline: .distantFuture)
            if hasSentHeader && !isLive
                && (task.response as? HTTPURLResponse)?.isSuccessful == true
            {
                finish()
                return
            }
            guard retries < Limits.retryDelays.count else {
                finish("503 Service Unavailable")
                return
            }
            let delay = Limits.retryDelays[retries]
            retries += 1
            queue.asyncAfter(deadline: .now() + .seconds(delay)) { [weak self] in self?.connect() }
        }

        private func sendHeader(_ status: String, _ fields: String = "") {
            hasSentHeader = true
            let text = "HTTP/1.1 \(status)\r\nConnection: close\r\nCache-Control: no-store\r\n\(fields)\r\n"
            client.send(
                content: Data(text.utf8),
                completion: .contentProcessed { [weak self] error in
                    if error != nil { self?.close() }
                })
        }

        func finish(_ status: String = "200 OK") {
            if !hasSentHeader { sendHeader(status) }
            client.send(
                content: nil, contentContext: .finalMessage, isComplete: true,
                completion: .contentProcessed { [weak self] _ in self?.close() })
        }

        func close() {
            guard !isClosed else { return }
            isClosed = true
            timeout.cancel()
            task?.cancel()
            session?.invalidateAndCancel()
            client.cancel()
            _ = relay?.state.withLock { $0.viewers.removeValue(forKey: ObjectIdentifier(self)) }
        }
    }
}

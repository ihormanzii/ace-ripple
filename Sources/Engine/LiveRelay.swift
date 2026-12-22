import Foundation
import Network
import Synchronization

// The listener, connections, timers and URLSession delegate callbacks share one serial queue.
// Only readiness is read outside that queue.
final class LiveRelay: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.ihormanzii.aceripple.relay", qos: .userInitiated)
    private let listener: NWListener
    private let ready = Mutex(false)
    private var viewers: [ObjectIdentifier: Viewer] = [:]
    private var currentChannelID: String?
    private let source: @Sendable (String) -> URL
    var isReady: Bool { ready.withLock { $0 } }

    init(port: UInt16 = Channel.relayPort, loopback: Bool = false, source: @escaping @Sendable (String) -> URL) throws {
        self.source = source
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        if loopback { parameters.requiredInterfaceType = .loopback }
        listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)
        listener.stateUpdateHandler = { [weak self] state in
            self?.ready.withLock { $0 = state == .ready }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self, self.viewers.count < 128 else {
                connection.cancel()
                return
            }
            let viewer = Viewer(connection, queue: self.queue, relay: self)
            self.viewers[ObjectIdentifier(viewer)] = viewer
            viewer.start()
        }
        listener.start(queue: queue)
    }

    private var hasActiveViewers: Bool { viewers.values.contains { $0.isStreaming } }

    func hasViewers() async -> Bool {
        await withCheckedContinuation { result in
            queue.async { result.resume(returning: self.hasActiveViewers) }
        }
    }

    func stop() {
        listener.cancel()
        queue.async { [self] in
            for viewer in Array(viewers.values) { viewer.close() }
        }
    }

    private func route(_ viewer: Viewer, request: String) {
        let lines = request.components(separatedBy: "\r\n")
        let tokens = lines[0].split(separator: " ")
        guard tokens.count == 3, ["GET", "HEAD"].contains(tokens[0]),
            tokens[1].hasPrefix("/"), !tokens[1].hasPrefix("//"),
            let url = URLComponents(string: String(tokens[1])), url.fragment == nil
        else {
            viewer.finish("400 Bad Request")
            return
        }
        if url.path == "/clients", tokens[0] == "GET" {
            viewer.finish(hasActiveViewers ? "200 OK" : "204 No Content")
            return
        }
        let id = url.query == nil ? currentChannelID : url.queryItems?.first { $0.name == "id" }?.value
        guard url.path == "/live", let id, Channel.isValidID(id) else {
            viewer.finish("404 Not Found")
            return
        }
        if tokens[0] == "GET" { currentChannelID = id }
        var upstream = URLRequest(url: source(id), timeoutInterval: 60)
        upstream.httpMethod = String(tokens[0])
        upstream.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let line = lines.first(where: { $0.lowercased().hasPrefix("range:") }) {
            let value = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            if value.wholeMatch(of: /bytes=([0-9]+-[0-9]*|-[0-9]+)/) != nil {
                upstream.setValue(value, forHTTPHeaderField: "Range")
            }
        }
        viewer.play(upstream)
    }

    private final class Viewer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let client: NWConnection
        private let queue: DispatchQueue
        private weak var relay: LiveRelay?
        private var header = Data()
        private var request: URLRequest?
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
            timeout.schedule(deadline: .now() + 5)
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
                guard header.count <= 16384 else {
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

        func play(_ upstream: URLRequest) {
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
            guard !isClosed, let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                completionHandler(.cancel)
                return
            }
            isLive = request?.httpMethod == "GET" && http.expectedContentLength < 0 && http.statusCode != 206
            packetSize = isLive && http.mimeType?.lowercased() == "video/mp2t" ? 188 : 1
            connectedAt = .now
            if !hasSentHeader {
                var fields = ""
                for key in ["Content-Type", "Content-Length", "Content-Range", "Accept-Ranges"] {
                    if let value = http.value(forHTTPHeaderField: key), !value.contains(where: { $0.isNewline }) {
                        fields += "\(key): \(value)\r\n"
                    }
                }
                let status = http.statusCode == 206 ? "206 Partial Content" : "\(http.statusCode) OK"
                sendHeader(status, fields)
            }
            if isLive { timeout.schedule(deadline: .now() + 12) }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !isClosed else { return }
            if isLive && !isPaused { timeout.schedule(deadline: .now() + 12) }
            if connectedAt.duration(to: .now) > .seconds(10) { retries = 0 }
            // Do not splice a partial TS packet onto the next upstream connection.
            var bytes = remainder
            bytes.append(data)
            let tail = bytes.count % packetSize
            remainder = Data(bytes.suffix(tail))
            bytes.removeLast(tail)
            guard !bytes.isEmpty else { return }
            let size = bytes.count
            queuedBytes += size
            if queuedBytes >= 512 * 1024 && !isPaused {
                isPaused = true
                dataTask.suspend()
                timeout.schedule(deadline: .now() + 30)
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
                    if isPaused && queuedBytes < 128 * 1024 {
                        isPaused = false
                        timeout.schedule(deadline: isLive ? .now() + 12 : .distantFuture)
                        task?.resume()
                    }
                })
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard !isClosed else { return }
            timeout.schedule(deadline: .distantFuture)
            if hasSentHeader && !isLive
                && (task.response as? HTTPURLResponse).map({ (200...299).contains($0.statusCode) }) == true
            {
                finish()
                return
            }
            guard retries < 6 else {
                finish("503 Service Unavailable")
                return
            }
            let delay = 1 << min(retries, 3)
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
            relay?.viewers.removeValue(forKey: ObjectIdentifier(self))
        }
    }
}

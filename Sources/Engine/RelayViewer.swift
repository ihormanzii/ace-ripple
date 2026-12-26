import Foundation
import Network

extension LiveRelay {
    // NWConnection, the timer and the serial URLSession delegate all use the same queue.
    // Never read or mutate a Viewer's fields outside that queue.
    final class Viewer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let client: NWConnection
        private let queue: DispatchQueue
        private weak var relay: LiveRelay?
        private var header = Data()
        private var stream: RelayRequest?
        private(set) var order = 0
        private(set) var activeID: String?
        var isLocal: Bool { client.currentPath?.usesInterfaceType(.loopback) == true }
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
        var isStreaming: Bool { stream?.isGET == true && !isClosed }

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
                guard error == nil, !end, stream == nil, !hasSentHeader, let data else {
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
                    header.removeAll()
                    relay?.route(self, request: text)
                    if stream != nil && !isClosed { receive() }  // Detect a player disconnect even during backoff.
                } else {
                    receive()
                }
            }
        }

        func play(_ stream: RelayRequest, order: Int) {
            self.stream = stream
            self.order = order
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

        private func scheduleStallTimeout() {
            timeout.schedule(deadline: isLive ? .now() + Limits.stallTimeout : .distantFuture)
        }

        private func connect() {
            guard !isClosed, let stream, let relay, let session else { return }
            let request = stream.upstreamRequest(to: relay.source(stream.channelID))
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
            guard !isClosed, let http = response as? HTTPURLResponse else {
                completionHandler(.cancel)
                return
            }
            guard http.isSuccessful else {
                // Outpace can also return 404 for a transient provider failure.
                switch http.statusCode {
                case 400, 401, 403, 405, 416, 422:
                    task = nil
                    finish("\(http.statusCode) Client Error")
                default: break
                }
                completionHandler(.cancel)
                return
            }
            isLive = isStreaming && http.expectedContentLength < 0 && http.statusCode != 206
            packetSize = isLive && http.mimeType?.lowercased() == "video/mp2t" ? Limits.transportPacketBytes : 1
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
            scheduleStallTimeout()
            completionHandler(.allow)
        }

        // Forward complete blocks directly. Only retain the incomplete packet across reads.
        static func completePackets(_ data: Data, size: Int, remainder: inout Data) -> Data {
            if remainder.isEmpty && data.count.isMultiple(of: size) { return data }
            let bytes = remainder.isEmpty ? data : remainder + data
            let tail = bytes.count % size
            remainder = Data(bytes.suffix(tail))
            return bytes.dropLast(tail)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !isClosed else { return }
            if isLive && !isPaused { scheduleStallTimeout() }
            if connectedAt.duration(to: .now) > Limits.stableStream { retries = 0 }
            let bytes = Self.completePackets(data, size: packetSize, remainder: &remainder)
            guard !bytes.isEmpty else { return }
            // Headers alone do not prove the selected stream has playable data.
            if activeID == nil, let stream {
                activeID = stream.channelID
                if stream.selectsChannel { relay?.didStart(stream.channelID, order: order) }
            }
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
                        scheduleStallTimeout()
                        task?.resume()
                    }
                })
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard !isClosed, task === self.task else { return }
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
            if !hasSentHeader {
                stream = nil
                sendHeader(status)
            }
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
            relay?.remove(self)
        }
    }
}

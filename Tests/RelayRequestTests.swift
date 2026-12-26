import Foundation
import Testing

@testable import AceRippleCore

struct RelayRequestTests {
    let current = String(repeating: "a", count: 40)
    let next = String(repeating: "b", count: 40)

    @Test func tvSelectsChannel() throws {
        let request = try RelayRequest("GET /live?id=\(next) HTTP/1.1\r\nRange: bytes=2-4", currentChannelID: current)
        #expect(request.channelID == next)
        #expect(request.range == "bytes=2-4")
        let head = try RelayRequest("HEAD /live HTTP/1.1", currentChannelID: current)
        #expect(head.channelID == current)
        #expect(head.upstreamRequest(to: Channel.streamURL(for: current)).httpMethod == "HEAD")
    }

    @Test(arguments: ["GET /clients HTTP/1.1", "GET /live?id=bad HTTP/1.1", "GET /live HTTP/1.1"])
    func unavailableRoutes(_ request: String) {
        #expect(throws: RelayRequest.Failure.notFound) {
            try RelayRequest(request, currentChannelID: nil)
        }
    }

    @Test func onlyExplicitGETSelectsChannel() throws {
        let selected = try RelayRequest("GET /live?id=\(next.uppercased()) HTTP/1.1", currentChannelID: nil)
        #expect(selected.channelID == next)
        #expect(selected.selectsChannel)
        let currentStream = try RelayRequest("GET /live HTTP/1.1", currentChannelID: current)
        #expect(currentStream.isGET && !currentStream.selectsChannel)
        let head = try RelayRequest("HEAD /live?id=\(next) HTTP/1.1", currentChannelID: current)
        #expect(!head.isGET && !head.selectsChannel)
    }

    @Test func retriesPreserveRangeAndMethod() throws {
        let stream = try RelayRequest("GET /live HTTP/1.1\r\nRange: bytes=2-", currentChannelID: current)
        let url = Channel.streamURL(for: current)
        let request = stream.upstreamRequest(to: url)
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Range") == "bytes=2-")
        #expect(request.value(forHTTPHeaderField: "Accept-Encoding") == "identity")
        #expect(stream.upstreamRequest(to: url) == request)
    }

    @Test(arguments: [1, 7, 187, 188, 189, 376, 1024])
    func packetBoundariesPreserveEveryByte(chunkSize: Int) {
        let size = LiveRelay.Limits.transportPacketBytes
        let input = Data((0..<(size * 8 + 17)).map { UInt8(truncatingIfNeeded: $0) })
        var output = Data()
        var remainder = Data()
        for start in stride(from: 0, to: input.count, by: chunkSize) {
            let part = input.dropFirst(start).prefix(chunkSize)
            let bytes = LiveRelay.Viewer.completePackets(part, size: size, remainder: &remainder)
            #expect(bytes.count.isMultiple(of: size))
            output.append(bytes)
        }
        #expect(remainder.count == 17)
        #expect(output + remainder == input)
    }

    @Test func invalidMethod() {
        #expect(throws: RelayRequest.Failure.malformed) {
            try RelayRequest("POST /live HTTP/1.1", currentChannelID: current)
        }
    }
}

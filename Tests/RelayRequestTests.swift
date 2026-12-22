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
        #expect(head.method == "HEAD")
    }

    @Test(arguments: ["GET /clients HTTP/1.1", "GET /live?id=bad HTTP/1.1", "GET /live HTTP/1.1"])
    func unavailableRoutes(_ request: String) {
        #expect(throws: RelayRequest.Failure.notFound) {
            try RelayRequest(request, currentChannelID: nil)
        }
    }

    @Test func invalidMethod() {
        #expect(throws: RelayRequest.Failure.malformed) {
            try RelayRequest("POST /live HTTP/1.1", currentChannelID: current)
        }
    }
}

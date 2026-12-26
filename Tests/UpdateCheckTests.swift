import Foundation
import Testing

@testable import AceRippleCore

struct UpdateCheckTests {
    @Test func comparesVersionNumbers() {
        let data = Data(#"{"tag_name":"v1.1.11"}"#.utf8)
        #expect(UpdateCheck.result(for: data, installed: "1.1.9") == .available("1.1.11"))
        #expect(UpdateCheck.result(for: data, installed: "1.1.11") == .current)
        #expect(UpdateCheck.result(for: data, installed: "1.2.0") == .current)
        #expect(UpdateCheck.result(for: data, installed: "invalid") == .failed)
    }

    @Test(arguments: ["{}", "invalid", #"{"tag_name":"v1.2.0-beta"}"#, #"{"tag_name":"v1.2.3/path"}"#])
    func rejectsUnexpectedResponses(_ body: String) {
        #expect(UpdateCheck.result(for: Data(body.utf8), installed: "1.1.11") == .failed)
    }
}

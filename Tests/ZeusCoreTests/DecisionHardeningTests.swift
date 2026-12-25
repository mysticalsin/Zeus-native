import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import ZeusCore

@Suite("Decision transport hardening")
struct DecisionHardeningTests {
    @Test func systemOneClientTreats307RedirectAsHTTPFailureRatherThanFollowing() async {
        let endpoint = URL(string: "https://decision.example.invalid/v1/systemone")!
        let client = SystemOneClient(source: .jev, endpoint: endpoint, key: "test-key", timeout: 1) { request in
            let response = HTTPURLResponse(
                url: request.url ?? endpoint,
                statusCode: 307,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": "https://attacker.example.invalid/steal"]
            )!
            return (Data(), response)
        }
        let body = SystemOneRequest(
            model: "m",
            state: ["screen": "hello"],
            questions: ["q": SystemOneQuestion(type: .choice, instructions: "pick", choices: ["a": "x"], levels: nil)]
        )
        do {
            _ = try await client.decide(body)
            Issue.record("expected HTTP 307 refusal")
        } catch let error as DecisionError {
            #expect(error == .http(307))
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }
}

import Foundation
import Testing
@testable import ZeusCore

/// The remaining text paths to a cloud model: the browser agent's prompt and the Jev decision request.
/// Secrets are assembled at run time.
@Suite("Egress coverage")
struct EgressCoverageTests {
    private let key = "sk-ant-" + String(repeating: "j", count: 30)

    @Test func theBrowserAgentPromptLosesItsSecretsAndKeepsItsText() {
        let prompt = BrowserAgentPrompt(system: "Remembered: api key = \"\(key)\". Be brief.",
                                        user: "Goal: sign in\nPage text: password: hunter2 and card 4111 1111 1111 1111\nCurrent page: Inbox")
        let clean = prompt.egressScrubbed()
        for text in [clean.system, clean.user, clean.combined] {
            #expect(!text.contains(key) && !text.contains("hunter2") && !text.contains("4111"))
        }
        #expect(clean.system.contains("Be brief.") && clean.user.contains("Goal: sign in") && clean.user.contains("Current page: Inbox"))
    }

    private final class Capture: @unchecked Sendable {
        private let lock = NSLock()
        private var bodies: [Data] = []
        func add(_ data: Data?) { lock.lock(); bodies.append(data ?? Data()); lock.unlock() }
        var all: [Data] { lock.lock(); defer { lock.unlock() }; return bodies }
    }

    @Test func theJevDecisionRequestLosesItsSecretsAndStaysValidJSON() async throws {
        let capture = Capture()
        let client = SystemOneClient(source: .jev, endpoint: URL(string: "https://decision.example.invalid/v1/systemone")!, key: nil, timeout: 1,
                                     transport: { request in
            capture.add(request.httpBody)
            throw URLError(.cannotConnectToHost)
        })
        let body = SystemOneRequest(
            model: "m", state: ["screen": "Mail. password: hunter2 and \(key)", "ok": "fine"],
            questions: ["q": SystemOneQuestion(type: .choice, instructions: "Ask about this: your verification code is 482913.", choices: ["a": "x"], levels: nil)])
        _ = try? await client.decide(body)
        let sent = try #require(capture.all.first)
        let text = String(decoding: sent, as: UTF8.self)
        #expect(!text.contains(key) && !text.contains("hunter2") && !text.contains("482913"))
        let object = try #require(try JSONSerialization.jsonObject(with: sent) as? [String: Any])
        #expect(object["model"] as? String == "m")
        #expect((object["state"] as? [String: String])?["ok"] == "fine")
    }
}

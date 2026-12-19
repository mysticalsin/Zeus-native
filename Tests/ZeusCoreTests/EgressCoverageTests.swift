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

/// Findings of the second review: protocol ids, the envelope nonce, bounded rules and the accepted-cost label rule.
@Suite("Egress re-review")
struct EgressReReviewTests {
    private let hex32 = String(repeating: "a1b2c3d4", count: 4)

    @Test func theEnvelopeNonceSurvivesTheScrubAndASecretInsideStillGoes() {
        let key = "sk-ant-" + String(repeating: "q", count: 30)
        let plain = UntrustedEnvelope.wrap("Inbox for today. Reply to Sam.", source: "page").text
        let clean = EgressScrubber.scrub(plain)
        #expect(clean.hiddenCount == 0)
        #expect(clean.text == plain)
        // wrap() scrubs its body itself, so build the block by hand to show the outer pass keeps the nonce and still finds a key.
        let nonce = UntrustedEnvelope.makeNonce()
        let withKey = "<untrusted_data nonce=\"\(nonce)\" source=\"page\">\nInbox. api key \(key)\n</untrusted_data nonce=\"\(nonce)\">"
        let result = EgressScrubber.scrub(withKey)
        #expect(result.hiddenCount == 1)
        #expect(!result.text.contains(key))
        #expect(result.text.contains("nonce=\"\(nonce)\" source"))
        #expect(result.text.contains("</untrusted_data nonce=\"\(nonce)\">"))
        #expect(!result.text.contains("[hidden secret]\""), "the nonce attribute must stay intact")
    }

    @Test func protocolFieldsKeepTheirIdsAndContentStillGoes() {
        let message: [String: Any] = [
            "role": "tool", "tool_call_id": hex32, "id": hex32, "call_id": hex32, "name": "read_page", "type": "function",
            "content": "digest " + hex32,
            "tool_calls": [["id": hex32, "type": "function", "function": ["name": "read_page", "arguments": "{}"]]],
        ]
        let result = EgressScrubber.scrubJSON(message)
        let dict = result.value as? [String: Any]
        #expect(dict?["tool_call_id"] as? String == hex32)
        #expect(dict?["id"] as? String == hex32)
        #expect(dict?["call_id"] as? String == hex32)
        let calls = dict?["tool_calls"] as? [[String: Any]]
        #expect(calls?.first?["id"] as? String == hex32)
        #expect(dict?["content"] as? String == "digest [hidden secret]")
        #expect(result.hiddenCount == 1)
    }

    @Test func anUnterminatedPrivateKeyHidesAtMostFourKilobytes() {
        let line = String(repeating: "A", count: 63) + "\n"
        let tail = "the rest of the document survives"
        let text = "-----BEGIN PRIVATE KEY-----\n" + String(repeating: line, count: 200) + tail
        let result = EgressScrubber.scrub(text)
        #expect(result.hiddenCount >= 1)
        #expect(!result.text.contains("BEGIN PRIVATE KEY"))
        #expect(result.text.contains(tail))
        #expect(result.text.utf8.count > 8_000, "most of the 12.8 KB body stays")
    }

    @Test func aTerminatedPrivateKeyStillGoesWhole() {
        let body = String(repeating: String(repeating: "B", count: 63) + "\n", count: 30)
        let text = "before\n-----BEGIN RSA PRIVATE KEY-----\n\(body)-----END RSA PRIVATE KEY-----\nafter"
        let result = EgressScrubber.scrub(text)
        #expect(result.text == "before\n[hidden secret]\nafter")
    }

    @Test func aLongRunOfDottedLettersIsScrubbedInBoundedTime() {
        let hostile = String(repeating: "a.", count: 40_000)
        let started = Date()
        let result = EgressScrubber.scrub(hostile)
        #expect(Date().timeIntervalSince(started) < 2.0)
        #expect(result.hiddenCount == 0)
        let hostileUser = "http://" + String(repeating: "u", count: 5_000) + ":" + String(repeating: "p", count: 5_000)
        let begun = Date()
        _ = EgressScrubber.scrub(hostileUser)
        #expect(Date().timeIntervalSince(begun) < 2.0)
    }

    @Test func aLabelWithAnyQuotedValueIsHiddenButCodeIsNotAccepted() {
        // Accepted cost: a quoted value after a label is hidden without a shape check.
        let label = EgressScrubber.scrub(#"{"password": "Mot de passe"}"#)
        #expect(label.hiddenCount == 1)
        #expect(label.text == #"{"password": "[hidden secret]"}"#)
        let code = "password = input()"
        #expect(EgressScrubber.scrub(code).text == code)
    }

    @Test func aProviderKeyInAProtocolFieldIsStillHiddenButAHexIdSurvives() {
        let key = "sk-ant-" + String(repeating: "n", count: 30)
        let result = EgressScrubber.scrubJSON(["name": key, "id": key, "type": "function", "tool_call_id": hex32, "role": "tool"])
        let dict = result.value as? [String: Any]
        #expect(dict?["name"] as? String == "[hidden secret]")
        #expect(dict?["id"] as? String == "[hidden secret]")
        #expect(dict?["tool_call_id"] as? String == hex32)
        #expect(dict?["type"] as? String == "function")
        #expect(result.hiddenCount == 2)
    }

    @Test func aFunctionNameIsScrubbedLikeAnyOtherText() {
        let result = EgressScrubber.scrubJSON(["name": hex32])
        #expect((result.value as? [String: Any])?["name"] as? String == "[hidden secret]", "name is not a protocol id")
    }

    @Test func theNonceExemptionNeedsTheRealEnvelopeTagAndTheExactLength() {
        let nonce = UntrustedEnvelope.makeNonce()
        let real = "<untrusted_data nonce=\"\(nonce)\" source=\"page\">x</untrusted_data nonce=\"\(nonce)\">"
        #expect(EgressScrubber.scrub(real).hiddenCount == 0)
        let longer = String(repeating: "c1", count: 24)
        #expect(EgressScrubber.scrub("<untrusted_data nonce=\"\(longer)\" source=\"page\">").hiddenCount == 1)
        #expect(EgressScrubber.scrub("page text: nonce=\"\(nonce)\"").hiddenCount == 1, "a bare nonce= is page text")
        #expect(EgressScrubber.scrub("<other nonce=\"\(nonce)\">").hiddenCount == 1)
    }
}

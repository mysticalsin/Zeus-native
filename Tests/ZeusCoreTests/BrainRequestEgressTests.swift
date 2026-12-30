import Foundation
import Testing
@testable import ZeusCore

/// Secrets are assembled from pieces at run time; no real-looking key sits in the repository.
@Suite("Egress scrub at the request choke point")
struct BrainRequestEgressTests {
    private let key = "sk-ant-" + String(repeating: "m", count: 30)
    private let card = "4111 1111 " + "1111 1111"

    private func request() -> BrainRequest {
        let tab = TabContext(
            url: "https://example.test/page?token=" + String(repeating: "u", count: 6),
            title: "Billing", selection: "code \(card)", text: "Your verification code is 482913",
            controls: ["Copy \(key)"], elementsState: "s1",
            elements: [PageElement(index: 1, role: "textbox", text: "password: hunter2")],
            extract: "plain text")
        return BrainRequest(
            transcript: "my key is \(key)", axSummary: "Mail - OTP: 90817265", activeTab: tab,
            history: [Exchange(user: "pin 4821 please", assistant: "ok")],
            systemPrompt: "Remembered: api key = \(key) and the weather is fine.", deep: true)
    }

    @Test func everyTextFieldLosesItsSecretsAndTheCountAddsUp() {
        let (clean, hidden) = request().egressScrubbed()
        var all: [String] = [clean.transcript, clean.systemPrompt]
        all.append(clean.axSummary ?? "")
        all.append(clean.activeTab?.selection ?? "")
        all.append(clean.activeTab?.text ?? "")
        all.append(clean.activeTab?.controls?.joined() ?? "")
        all.append(clean.activeTab?.elements?.map(\.text).joined() ?? "")
        all.append(clean.history.map(\.user).joined())
        let secrets: [String] = [key, "4111", "482913", "hunter2", "90817265", "4821"]
        for text in all {
            for secret in secrets {
                #expect(!text.contains(secret), "a secret survived the scrub")
            }
        }
        #expect(hidden == 8)
        #expect(clean.activeTab?.extract == "plain text")
        #expect(clean.systemPrompt.contains("the weather is fine"))
    }

    @Test func nonTextFieldsSurviveTheScrub() {
        let original = request()
        let (clean, _) = original.egressScrubbed()
        #expect(clean.turn == original.turn)
        #expect(clean.deep == original.deep)
        #expect(clean.activeTab?.elementsState == "s1")
        #expect(clean.activeTab?.elements?.first?.index == 1)
        #expect(clean.history.first?.assistant == "ok")
    }

    /// A field added later and left out of the copy fails here: every field is set away from its default, and all survive.
    @Test func everyFieldSurvivesTheScrub() {
        func fields(_ request: BrainRequest) -> [String: String] {
            Dictionary(uniqueKeysWithValues: Mirror(reflecting: request).children.map { ($0.label ?? "", String(reflecting: $0.value)) })
        }
        let full = BrainRequest(
            transcript: "hello",
            screenshots: [ScreenShot(jpegData: Data([1]), label: "one", pixelWidth: 1, pixelHeight: 1, displayFrame: .zero)],
            axSummary: "Front app", activeTab: TabContext(url: "https://example.com", title: "Page"),
            history: [Exchange(user: "earlier", assistant: "answer", fromScreen: true)], systemPrompt: "rules", deep: true, firstTextBudget: 8,
            carriesDrawImage: true, screenReason: .turnedOff, maxTokens: 100, carriesScreenContent: true, isolated: true
        )
        let plain = fields(BrainRequest(transcript: "", systemPrompt: "")), before = fields(full)
        for (name, value) in before { #expect(plain[name] != value, "give \(name) a value of its own in this test") }
        #expect(fields(full.egressScrubbed().request) == before)
    }

    @Test func aCleanRequestIsReturnedUnchangedWithNothingHidden() {
        let plain = BrainRequest(transcript: "what time is it", systemPrompt: "Be brief.")
        let (clean, hidden) = plain.egressScrubbed()
        #expect(hidden == 0)
        #expect(clean.transcript == "what time is it" && clean.systemPrompt == "Be brief.")
    }

    @Test func jsonMessagesAreScrubbedInsideToolResultsAndArguments() {
        let messages: [[String: Any]] = [
            ["role": "tool", "content": "result: password: hunter2"],
            ["role": "assistant", "tool_calls": [["function": ["arguments": "{\"key\":\"\(key)\"}"]]]],
            ["role": "user", "content": [["type": "text", "text": "code \(card)"],
                                          ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,AAAA"]]]],
        ]
        let (value, hidden) = EgressScrubber.scrubJSON(messages)
        #expect(hidden == 3)
        let flat = String(describing: value)
        #expect(!flat.contains("hunter2") && !flat.contains("4111"))
        #expect(flat.contains("data:image/jpeg;base64,AAAA"), "inline image payloads are skipped, not scanned")
        #expect(((value as? [[String: Any]])?.count) == 3)
    }

    @Test func theLedgerCountsAndNeverKeepsValues() {
        let ledger = EgressLedger()
        #expect(ledger.badge == nil)
        ledger.record(hidden: 2)
        ledger.record(hidden: 0)
        ledger.record(hidden: 1)
        #expect(ledger.total == 3)
        #expect(ledger.lastRequest == 1)
        #expect(ledger.badge == "3 secrets hidden from the cloud")
        #expect(EgressLedger.badge(hidden: 1) == "1 secret hidden from the cloud")
        #expect(EgressLedger.badge(hidden: 0) == nil)
    }

    @Test func logsAndTheFlightRecorderNeverKeepASecret() {
        let line = DiagnosticsRedactor.redact("card \(card) and verification code 482913 and PIN: 4821", home: "/Users/nobody")
        #expect(!line.contains("4111") && !line.contains("482913") && !line.contains("4821"))
        let recorder = FlightRecorder(capacity: 4)
        recorder.record("voice", "turn", "otp: 90817265 key \(key)")
        let detail = recorder.events.first?.detail ?? ""
        #expect(!detail.contains("90817265") && !detail.contains(key))
        let record = VoiceLogRecord(stage: "brain", detail: "said \(card)")
        #expect(!record.detail.contains("4111"))
        #expect(VoiceLogRecord.contentDescription("pin 4821", includeContent: true).contains("4821") == false)
    }

    @Test func theScrubbersLuhnCheckAgreesWithTheWikiScanner() {
        var seed: UInt64 = 7
        for length in [2, 13, 14, 15, 16, 19] {
            for _ in 0..<200 {
                var digits = ""
                for _ in 0..<length {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    digits += String((seed >> 33) % 10)
                }
                #expect(SecretPatterns.isLuhnValid(digits) == SensitiveInfoScanner.isLuhnValid(digits), "disagree on \(digits)")
            }
        }
        for text in ["", "1", "12a4", "4111 1111", "4111111111111111"] {
            #expect(SecretPatterns.isLuhnValid(text) == SensitiveInfoScanner.isLuhnValid(text))
        }
    }
}

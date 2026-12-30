import Foundation
import Testing
@testable import ZeusCore

@Suite("Diagnostics redactor hardening")
struct DiagnosticsRedactorHardeningTests {
    private func redact(_ text: String) -> String { DiagnosticsRedactor.redact(text, home: "/Users/nobody") }

    @Test func multiWordQuotedAndDoubleEscapedPasswordsAreCompletelyMasked() {
        let mask = DiagnosticsRedactor.mask
        let quoted = redact("password: \"correct horse battery staple\" done")
        #expect(quoted == "password: \"\(mask)\" done")
        #expect(!quoted.contains("horse") && !quoted.contains("battery") && !quoted.contains("staple"))

        let singleQuoted = redact("passphrase = 'four random words here' ok")
        #expect(singleQuoted == "passphrase = '\(mask)' ok")
        #expect(!singleQuoted.contains("random") && !singleQuoted.contains("words"))

        let jsonLine = redact(#"{"password": "my secret phrase", "ok": true}"#)
        #expect(jsonLine == #"{"password": "[redacted]", "ok": true}"#)
        #expect(!jsonLine.contains("secret") && !jsonLine.contains("phrase"))

        let escaped = redact(#"{\"password\":\"correct horse battery\"}"#)
        #expect(!escaped.contains("correct") && !escaped.contains("horse") && !escaped.contains("battery"))

        // Idempotent on second redaction pass.
        #expect(redact(quoted) == quoted)
        #expect(redact(jsonLine) == jsonLine)
    }

    @Test func invisibleObfuscatedKeysInLogsAreStillRedacted() {
        let splitKey = "sk-ant-\u{200B}" + String(repeating: "z", count: 30)
        let out = redact("err: \(splitKey)")
        #expect(!out.contains(String(repeating: "z", count: 10)))
    }
}

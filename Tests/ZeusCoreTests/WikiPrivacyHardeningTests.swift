import Foundation
import Testing
@testable import ZeusCore

@Suite("Wiki privacy hardening: modern cloud/DB secrets, SSN validation, punctuated names, and 300-seed fuzz")
struct WikiPrivacyHardeningTests {

    private struct SplitMix64 {
        private var state: UInt64
        init(seed: UInt64) { self.state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func nextInt(in range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound + 1)
            return range.lowerBound + Int(next() % span)
        }
    }

    @Test func sensitiveScannerCatchesModernCloudKeysDatabaseURIsAgeKeysAndSSNs() {
        let modernSecrets: [(String, String)] = [
            ("gemini", "AIzaSy" + String(repeating: "Ab12c", count: 6) + "XYZ"),
            ("github-fine-grained", "github_pat_" + String(repeating: "Ab12Cd34", count: 4)),
            ("stripe-pk", "pk_live_" + String(repeating: "9a8b7c6d", count: 3)),
            ("stripe-webhook", "whsec_" + String(repeating: "A1b2C3d4", count: 3)),
            ("gitlab", "glpat-" + String(repeating: "Xy12_z", count: 4)),
            ("xai", "xai-" + String(repeating: "Mn34_p", count: 4)),
            ("huggingface", "hf_" + String(repeating: "AbCdEfGh12", count: 3)),
            ("groq", "gsk_" + String(repeating: "QwErTyUi12", count: 3)),
            ("resend", "re_" + String(repeating: "ZxCvBnMa12", count: 3)),
            ("sendgrid", "SG." + String(repeating: "Ab12Cd34", count: 2) + "." + String(repeating: "Ef56Gh78", count: 2)),
            ("digitalocean", "dop_v1_" + String(repeating: "0123456789abcdef", count: 2)),
            ("age-key", "AGE-SECRET-KEY-1" + String(repeating: "QPZRY9X8GF", count: 4)),
            ("postgres-uri", "postgresql://admin:s3cr3tPass@db.internal.example:5432/prod"),
            ("mongo-uri", "mongodb+srv://root:myPass99@cluster0.example.net/app"),
            ("redis-uri", "rediss://default:tok987654@cache.example.net:6379"),
            ("us-ssn", "123-45-6789"),
        ]

        for (label, secret) in modernSecrets {
            let findings = SensitiveInfoScanner.scan("Notes mention \(secret) here.")
            #expect(findings.contains { $0.kind == .secret }, "missed secret \(label)")
            // Secrets redact to prefix...suffix without exposing middle characters.
            let secretFinding = findings.first { $0.kind == .secret }
            #expect(secretFinding?.redacted.contains("…") == true, "expected redaction for \(label)")
        }

        // Invalid SSA ranges and normal dates must not trigger SSN detection.
        #expect(!SensitiveInfoScanner.isValidSSN("000-12-3456"))
        #expect(!SensitiveInfoScanner.isValidSSN("666-12-3456"))
        #expect(!SensitiveInfoScanner.isValidSSN("900-12-3456"))
        #expect(!SensitiveInfoScanner.isValidSSN("123-00-3456"))
        #expect(!SensitiveInfoScanner.isValidSSN("123-45-0000"))
        #expect(!SensitiveInfoScanner.scan("Release date 2026-12-25 and ticket 000-00-0000").contains { $0.kind == .secret })
    }

    @Test func sensitiveScannerMatchesPunctuatedParticipantNamesWithoutFalsePositives() {
        let text = "Dr. O'Connor reviewed the roadmap with Jr. Patel before shipping."
        let findings = SensitiveInfoScanner.scan(text, participantNames: ["Dr. O'Connor", "Jr. Patel"])
        let names = findings.filter { $0.kind == .personName }.map(\.matched)
        #expect(names.contains("Dr. O'Connor"))
        #expect(names.contains("Jr. Patel"))

        // Substrings inside larger words remain ignored.
        let clean = SensitiveInfoScanner.scan("Annual patience is valuable", participantNames: ["Ann", "Pat"])
        #expect(clean.filter { $0.kind == .personName }.isEmpty)
    }

    @Test func splitMix64Fuzz300SeedsSensitiveScannerAndWikiPromotionStayFailClosed() {
        let secretPool = [
            "AIzaSy" + String(repeating: "Ab12c", count: 6) + "XYZ",
            "github_pat_" + String(repeating: "Ab12Cd34", count: 4),
            "postgresql://svc:superPass123@db.local:5432/main",
            "sk-" + String(repeating: "ab12", count: 6),
            "123-45-6789",
        ]
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        for seed in UInt64(1)...300 {
            var rng = SplitMix64(seed: seed ^ 0x517C_C1B7_0000_1234)
            let injected = secretPool[rng.nextInt(in: 0...(secretPool.count - 1))]
            let page = WikiPage(
                id: "page-\(seed)",
                title: "Sync \(seed)",
                body: "Action item \(seed): rotate \(injected) before launch.",
                updatedAt: now
            )

            // Promotion without acknowledging the secret MUST throw .blocked.
            var blocked = false
            do {
                _ = try WikiPromotion.promote(page, promotedBy: "Tony", acknowledged: [], now: now)
            } catch WikiPromotionError.blocked(let findings) {
                blocked = findings.contains { $0.kind == .secret }
            } catch {
                blocked = false
            }
            #expect(blocked, "seed \(seed): unacknowledged secret was not blocked before global promotion")
        }
    }
}

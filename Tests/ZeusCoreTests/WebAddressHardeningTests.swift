import Foundation
import Testing
@testable import ZeusCore

@Suite("WebAddress security and authority differential hardening")
struct WebAddressHardeningTests {
    private struct SplitMix64 {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    @Test func pageAndNavigablePageRejectBidiC1ControlsAndAuthorityDifferentials() {
        let hostilePages = [
            "https://trusted.com\\@evil.com/login",
            "https://evil.com\\path",
            "trusted.com\\@evil.com",
            "https://example.com/\u{202E}gpj.trusted",
            "https://example.com/\u{2066}spoof\u{2069}",
            "https://example.com/\u{200E}ltr",
            "https://example.com/\u{0085}nextline",
            "https://example.com/\u{009B}csi",
            "https://example.com/\u{2028}linesep",
            "https://example.com/\u{2029}parasep",
        ]
        for raw in hostilePages {
            #expect(WebAddress.page(raw) == nil, "page must reject \(raw.debugDescription)")
            #expect(WebAddress.navigablePage(raw) == nil, "navigablePage must reject \(raw.debugDescription)")
        }

        // Empty-userinfo and embedded-credential URLs must never pass navigablePage.
        let credentialURLs = [
            "https://@evil.com/",
            "https://:@evil.com/",
            "https://user@evil.com/account",
            "https://user:pass@evil.com/account",
            "http://admin:secret@localhost:3000/",
        ]
        for raw in credentialURLs {
            #expect(WebAddress.navigablePage(raw) == nil, "navigablePage must reject \(raw)")
        }
    }

    @Test func navigablePageAllowsAtSignsInPathWhileBlockingAuthorityCredentials() {
        #expect(WebAddress.navigablePage("https://youtube.com/@zeus") == "https://youtube.com/@zeus")
        #expect(WebAddress.navigablePage("https://example.com/search?email=a@b.com#sec@1") == "https://example.com/search?email=a@b.com#sec@1")
        #expect(WebAddress.navigablePage("example.com/@profile") == "https://example.com/@profile")
        #expect(WebAddress.navigablePage("localhost:3000/api") == "https://localhost:3000/api")
    }

    @Test func webAddressFuzzAcross500SeedsNeverAcceptsHostileAuthorityOrControls() {
        var rng = SplitMix64(state: 0x0EB0_ADD0_5EED_4242)
        let schemes = ["https://", "http://", "", "javascript:", "file://", "data:"]
        let tokens = [
            "example.com", "sub.docs.test", "localhost:3000", "trusted.com\\@evil.com",
            "@evil.com", "user:pass@example.com", "evil.com\\x",
            "example.com/\u{202E}txt", "example.com/\u{0085}x", "example.com/\u{2028}y",
            "example.com/@handle", "example.com/ok?a=1#h",
        ]

        for _ in 0..<500 {
            let scheme = schemes[Int(rng.next() % UInt64(schemes.count))]
            let body = tokens[Int(rng.next() % UInt64(tokens.count))]
            let candidate = scheme + body

            if let parsed = WebAddress.navigablePage(candidate) {
                #expect(parsed.hasPrefix("https://") || parsed.hasPrefix("http://"))
                let rest = parsed[parsed.range(of: "://")!.upperBound...]
                let authEnd = rest.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? rest.endIndex
                let auth = rest[..<authEnd]
                #expect(!auth.isEmpty)
                #expect(!auth.contains("@"))
                #expect(!auth.contains("\\"))
                #expect(!parsed.unicodeScalars.contains { scalar in
                    let v = scalar.value
                    return v < 0x20 || v == 0x7f || (v >= 0x80 && v <= 0x9f)
                        || v == 0x2028 || v == 0x2029 || (v >= 0x202A && v <= 0x202E)
                })
            }
        }
    }
}

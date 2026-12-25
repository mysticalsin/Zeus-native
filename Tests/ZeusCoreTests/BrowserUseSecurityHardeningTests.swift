import Foundation
import Testing
@testable import ZeusCore

@Suite("browser-use allowlist, environment isolation, and MCP codec hardening")
struct BrowserUseSecurityHardeningTests {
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

    @Test func allowlistAndEnvironmentCloseAuthorityDifferentialsAndSecretLeaks() {
        // Parse strips ports/queries/fragments/trailing dots and drops wildcards, credentials, and backslashes.
        let parsed = BrowserUseAllowlist.parse("https://example.com:8443/path?x=1#h, *, *., ., user:pass@evil.com, good.org\\@bad.com, sub.test.")
        #expect(parsed == ["example.com", "sub.test"])

        // Allowlist blocks authority differentials, empty userinfo, C1/bidi controls, and misconfigured wildcard patterns.
        #expect(!BrowserUseAllowlist.allows(url: "https://example.com\\@evil.com/", domains: ["example.com"]))
        #expect(!BrowserUseAllowlist.allows(url: "https://@example.com/", domains: ["example.com"]))
        #expect(!BrowserUseAllowlist.allows(url: "https://example.com/\u{202E}doc", domains: ["example.com"]))
        #expect(!BrowserUseAllowlist.allows(url: "https://example.com/\u{0085}line", domains: ["example.com"]))
        #expect(!BrowserUseAllowlist.allows(url: "https://evil.com/", domains: ["*", "*.", ".", ""]))
        #expect(BrowserUseAllowlist.allows(url: "https://example.com./ok", domains: ["example.com"]))
        #expect(BrowserUseAllowlist.allows(url: "https://youtube.com/@zeus", domains: ["youtube.com"]))

        // Subprocess environment strips host cloud, VCS, database, and bare secret keys while keeping safe basics.
        let base: [String: String] = [
            "HOME": "/Users/test",
            "USER": "test",
            "LANG": "en_US.UTF-8",
            "TMPDIR": "/tmp",
            "AWS_SECRET_ACCESS_KEY": "aws-secret",
            "AWS_ACCESS_KEY_ID": "AKIAEXAMPLE",
            "AWS_SESSION_TOKEN": "sess-tok",
            "GITHUB_TOKEN": "ghp_secret",
            "GH_TOKEN": "gho_secret",
            "API_KEY": "bare-key",
            "OPENAI_KEY": "sk-key",
            "GEMINI_KEY": "AIza-key",
            "DATABASE_URL": "postgres://user:pw@host/db",
            "REDIS_URL": "redis://:pw@host/0",
            "GOOGLE_APPLICATION_CREDENTIALS": "/path/to/sa.json",
            "DB_PASSWORD": "pw",
            "STRIPE_SECRET": "sk_live_x",
        ]
        let env = BrowserUseConfig.environment(
            base: base,
            searchPath: ["/usr/bin"],
            configPath: "/tmp/cfg.json",
            configDirectory: "/tmp/cfg",
            allowedDomains: ["example.com"]
        )
        #expect(env["HOME"] == "/Users/test")
        #expect(env["USER"] == "test")
        #expect(env["LANG"] == "en_US.UTF-8")
        #expect(env["TMPDIR"] == "/tmp")
        for leaked in [
            "AWS_SECRET_ACCESS_KEY", "AWS_ACCESS_KEY_ID", "AWS_SESSION_TOKEN",
            "GITHUB_TOKEN", "GH_TOKEN", "API_KEY", "OPENAI_KEY", "GEMINI_KEY",
            "DATABASE_URL", "REDIS_URL", "GOOGLE_APPLICATION_CREDENTIALS",
            "DB_PASSWORD", "STRIPE_SECRET",
        ] {
            #expect(env[leaked] == nil, "environment must strip \(leaked)")
        }
    }

    @Test func stateParserTabIDAndMCPCodecRejectFractionalIndicesUnderflowAndBlankMethods() throws {
        // Fractional interactive_elements indices must be skipped instead of silently truncated.
        let stateJSON = #"{"url":"https://example.com","title":"Example","interactive_elements":[{"index":2.5,"tag":"button","text":"Bad"},{"index":3,"tag":"button","text":"Good"}]}"#
        let state = try #require(BrowserUseState.parse(stateJSON))
        #expect(state.elements.count == 1)
        #expect(state.elements[0].index == 3)
        #expect(state.elements[0].text == "Good")

        // tabID guards against Int.min - 1 underflow crash and blank title matching.
        let listing = #"[{"tab_id":"t001","title":"","url":"https://example.com"}]"#
        #expect(BrowserUseMapping.tabID(matching: .id(Int.min), in: listing) == nil)
        #expect(BrowserUseMapping.tabID(matching: .id(0), in: listing) == nil)
        #expect(BrowserUseMapping.tabID(matching: .id(2), in: listing) == nil)
        #expect(BrowserUseMapping.tabID(matching: .id(1), in: listing) == "t001")
        #expect(BrowserUseMapping.tabID(matching: .title("   "), in: listing) == nil)

        // MCPCodec rejects blank method names; MCPToolInfo ignores blank tool names.
        #expect(throws: MCPCodecError.notAMessage) {
            _ = try MCPCodec.decode(Data(#"{"jsonrpc":"2.0","method":""}"#.utf8))
        }
        #expect(throws: MCPCodecError.notAMessage) {
            _ = try MCPCodec.decode(Data(#"{"jsonrpc":"2.0","id":1,"method":"   "}"#.utf8))
        }
        let toolsPayload: JSONValue = .object([
            "tools": .array([
                .object(["name": .string("   "), "description": .string("blank")]),
                .object(["name": .string("browser_click"), "description": .string("click")]),
            ])
        ])
        let tools = MCPToolInfo.parse(toolsPayload)
        #expect(tools.map(\.name) == ["browser_click"])
    }

    @Test func browserUseSecurityFuzzAcross500SeedsPreservesAllowlistAndEnvIsolation() {
        var rng = SplitMix64(state: 0xB005_E001_5EED_9999)
        let allowed = BrowserUseAllowlist.parse("example.com, *.docs.test, *, *., user@bad.com")
        #expect(allowed == ["example.com", "*.docs.test"])

        let hostileSuffixes = ["\\@evil.com", "@example.com", "/\u{202E}spoof", "/\u{0085}x", "/\u{2028}y"]
        let hosts = ["example.com", "a.docs.test", "evil.com", "example.com.evil.com", "example.com."]
        for seed in 0..<500 {
            let host = hosts[Int(rng.next() % UInt64(hosts.count))]
            let addHostile = (rng.next() % 3) == 0
            let url: String
            if addHostile {
                let suffix = hostileSuffixes[Int(rng.next() % UInt64(hostileSuffixes.count))]
                url = suffix.hasPrefix("@") ? "https://\(suffix)/" : "https://\(host)\(suffix)"
            } else {
                url = "https://\(host)/p/\(seed)"
            }
            let permitted = BrowserUseAllowlist.allows(url: url, domains: allowed)
            if addHostile {
                #expect(!permitted, "hostile URL must be rejected: \(url.debugDescription)")
            } else if host == "evil.com" || host == "example.com.evil.com" {
                #expect(!permitted)
            } else {
                #expect(permitted)
            }
        }
    }
}

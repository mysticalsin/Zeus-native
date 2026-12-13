import Foundation
import Testing
@testable import ZeusCore

@Suite("Adversarial swarm invariants for Browser Agent, HTML parser, Bridge, and Telemetry")
struct BrowserAgentAdversarialTests {
    @Test func zeroWidthObfuscationCannotBypassSafetyChecks() {
        let obfuscatedPassword = PageElement(index: 1, role: "textbox", text: "p\u{200B}a\u{200B}s\u{200B}s\u{200B}w\u{200B}o\u{200B}r\u{200B}d")
        #expect(BrowserAgentSafety.isSensitive(obfuscatedPassword))

        let obfuscatedOTP = PageElement(index: 2, role: "textbox", text: "o\u{00AD}t\u{FEFF}p")
        #expect(BrowserAgentSafety.isSensitive(obfuscatedOTP))

        let obfuscatedBuy = PageElement(index: 3, role: "button", text: "b\u{200B}u\u{200B}y now")
        #expect(BrowserAgentSafety.approvalReason(for: .click(index: 3), element: obfuscatedBuy, alwaysAsk: []) != nil)

        let obfuscatedSubmit = PageElement(index: 4, role: "button", text: "s\u{200B}u\u{200C}b\u{200D}m\u{FEFF}i\u{00AD}t")
        #expect(BrowserAgentSafety.approvalReason(for: .click(index: 4), element: obfuscatedSubmit, alwaysAsk: []) != nil)
    }

    @Test func allowlistAndWebAddressRejectUnsafeSchemesAndCredentials() {
        let forbidden = [
            "file:///etc/passwd",
            "javascript://example.com/%0aalert(1)",
            "javascript:alert(1)",
            "data:text/html,<script>alert(1)</script>",
            "https://user:pass@example.com/login",
            "http://admin@example.com/",
            "https://example.com/\r\nX-Injected: 1",
        ]
        for url in forbidden {
            #expect(BrowserAgentOp.webURL(url) == nil, "BrowserAgentOp.webURL must reject \(url)")
            #expect(!BrowserUseAllowlist.allows(url: url, domains: []), "empty allowlist must reject \(url)")
            #expect(!BrowserUseAllowlist.allows(url: url, domains: ["example.com"]), "allowlist must reject \(url)")
        }
        #expect(BrowserAgentOp.webURL("user:pass@example.com") == nil)
        #expect(WebAddress.page("file:///etc/passwd") == nil)
        #expect(WebAddress.page("javascript:alert(1)") == nil)
        #expect(WebAddress.page("https://example.com/\r\nX-Injected: 1") == nil)
        #expect(BrowserUseAllowlist.allows(url: "https://sub.example.com/ok", domains: ["example.com"]))
    }

    @Test func askModeBlocksSwitchTabAndKeepsPolicyQuestionsReadOnly() {
        #expect(!BrowserAgentMode.ask.allows(.switchTab(title: "Gmail")))
        #expect(BrowserAgentMode.ask.refusal(for: .switchTab(title: "Gmail")) != nil)
        #expect(BrowserAgentModeSetting.auto.resolve(goal: "What is the cancel policy?") == .ask)
        #expect(BrowserAgentModeSetting.auto.resolve(goal: "What is the order status?") == .ask)
        #expect(BrowserAgentModeSetting.auto.resolve(goal: "Click Buy now and checkout") == .act)
        #expect(BrowserAgentModeSetting.auto.resolve(goal: "Inspect forms on this page") == .dev)
    }

    @Test func workflowValidationRejectsCaseWhitespaceBypassesAndLoadFiltersTamperedFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-wf-adv-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = BrowserAgentWorkflowStore(fileURL: dir.appendingPathComponent("workflows.json"))

        let badCaseType = BrowserAgentWorkflow(
            name: "BadCase",
            goalTemplate: "Search",
            mode: .act,
            steps: [BrowserAgentWorkflowStep(op: "  TYPE(1,\"raw_literal\",submit)", urlHost: "example.com")]
        )
        #expect(BrowserAgentWorkflow.validateSafe(badCaseType) != nil)

        let badOpenQuery = BrowserAgentWorkflow(
            name: "BadOpen",
            goalTemplate: "Open",
            mode: .act,
            steps: [BrowserAgentWorkflowStep(op: " OPEN(https://example.com/?token=secret)", urlHost: "example.com")]
        )
        #expect(BrowserAgentWorkflow.validateSafe(badOpenQuery) != nil)

        let good = BrowserAgentWorkflow(
            name: "SafeSearch",
            goalTemplate: "Search catalog",
            mode: .ask,
            steps: [BrowserAgentWorkflowStep(op: "type(1,\"{{input_1}}\",submit)", urlHost: "example.com", placeholder: "input_1")]
        )
        #expect(BrowserAgentWorkflow.validateSafe(good) == nil)

        // Simulate a tampered file written directly to disk containing both a tampered and a safe workflow.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let raw = try encoder.encode([badCaseType, badOpenQuery, good])
        try raw.write(to: store.fileURL)

        let loaded = store.load()
        #expect(loaded.count == 1)
        #expect(loaded.first?.name == "SafeSearch")
    }

    @Test func pageWatchRejectsNonStandardPorts() {
        #expect(BrowserPageWatch.validatedURL("https://example.com/status") == "https://example.com/status")
        #expect(BrowserPageWatch.validatedURL("https://example.com:443/status") == "https://example.com:443/status")
        #expect(BrowserPageWatch.validatedURL("https://example.com:8443/status") == nil)
        #expect(BrowserPageWatch.validatedURL("https://example.com:6379/status") == nil)
    }

    @Test func sensitiveTypedLiteralsAreRedactedFromPlainWordsAndCompactHistory() {
        let normal = BrowserAgentOp.type(index: 1, text: "cable", submit: true)
        #expect(normal.plainWords(label: "Search") == "Typing “cable” into “Search” and submitting")
        #expect(normal.compact.contains("cable"))

        let secretKey = "sk-proj-1234567890abcdefghijklmnop"
        let secretOp = BrowserAgentOp.type(index: 1, text: secretKey, submit: false)
        #expect(!secretOp.plainWords(label: "Token").contains(secretKey))
        #expect(!secretOp.compact.contains(secretKey))
        #expect(secretOp.plainWords(label: "Token").contains("[redacted]"))
        #expect(secretOp.compact.contains("[redacted]"))
    }

    @Test func htmlStrippersRunInLinearTimeOnAdversarialUnclosedTags() {
        let hostile1 = String(repeating: "<script><", count: 10_000) + "<p>Hello</p>"
        let hostile2 = String(repeating: "<", count: 40_000) + "tail"
        let hostileShort = String(repeating: "<", count: 500) + "tail"

        let start = Date()
        let p1 = PageText.plain(hostile1)
        let p2 = PageText.plain(hostile2)
        let m1 = BrowserUseMapping.plainText(fromHTML: hostile1, limit: 1_000)
        let m2 = BrowserUseMapping.plainText(fromHTML: hostile2, limit: 1_000)
        let mShort = BrowserUseMapping.plainText(fromHTML: hostileShort, limit: 1_000)
        let elapsed = Date().timeIntervalSince(start)

        #expect(elapsed < 2.0, "HTML stripping must remain linear, took \(elapsed)s")
        #expect(p2.hasSuffix("tail"))
        #expect(m2.count <= 1_001)
        #expect(mShort.hasSuffix("tail"))
        _ = (p1, m1)

        // <script/src=x> must still strip script body; <br/> must preserve newline; &amp;lt; must not double-decode.
        let slashScript = "Before<script/src=x>alert(1)</script>After"
        #expect(PageText.plain(slashScript) == "Before After")
        #expect(!BrowserUseMapping.plainText(fromHTML: slashScript, limit: 200).contains("alert"))
        #expect(BrowserUseMapping.plainText(fromHTML: "Line1<br/>Line2", limit: 200) == "Line1\nLine2")
        #expect(PageText.plain("&amp;lt;script&amp;gt;") == "&lt;script&gt;")
    }

    @Test func bridgePendingRepliesCancelReleasesSlotImmediately() {
        let pending = BridgePendingReplies()
        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var replies: [Data?] = []
            func append(_ d: Data?) { lock.withLock { replies.append(d) } }
            var count: Int { lock.withLock { replies.count } }
        }
        let box = Box()
        guard let token = pending.reserve(id: "req-1", reply: { box.append($0) }) else {
            Issue.record("expected reservation token")
            return
        }
        #expect(pending.armTimeout(id: "req-1", token: token, after: 60))
        #expect(pending.cancel(id: "req-1", token: token))
        #expect(box.count == 1)
        // Late response after peer cancel must be ignored.
        #expect(!pending.complete(.success("req-1", .bool(true))))
        #expect(box.count == 1)
    }

    @Test func systemTelemetryAlertsFiresAtZeroFreeBytesAndHandlesBackwardClockJump() {
        var evaluator = SystemTelemetryAlerts.Evaluator(thresholds: SystemTelemetryAlerts.Thresholds(
            cpuPercent: 95,
            gpuPercent: 95,
            fanRPM: 6000,
            temperatureCelsius: 95,
            memoryPercent: 95,
            diskLowBytes: 5_000_000_000,
            cooldownSeconds: 60,
            sustainedSamples: 1
        ))
        let fullDisk = SystemTelemetryAlerts.Sample(
            networkOnline: true,
            diskFreeBytes: 0,
            diskTotalBytes: 500_000_000_000
        )
        let t1 = Date(timeIntervalSince1970: 1_750_000_100)
        let first = evaluator.evaluate(fullDisk, enabled: true, at: t1)
        let firedFirst = first.contains(where: { $0.kind == .lowDiskSpace })
        #expect(firedFirst)

        // Backward wall-clock jump (NTP correction) must not permanently lock out alerts.
        let tBack = Date(timeIntervalSince1970: 1_750_000_010)
        let afterBack = evaluator.evaluate(fullDisk, enabled: true, at: tBack)
        let firedAfterBack = afterBack.contains(where: { $0.kind == .lowDiskSpace })
        #expect(firedAfterBack)
    }

    @Test func deterministic1000SeedPropertyFuzzHoldsAllBrowserInvariants() {
        var state: UInt64 = 0x5EED_2E05_0005_0000
        func nextU64() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        let fragments = [
            "https://", "http://", "file://", "javascript:", "data:", "user:pass@",
            "example.com", "127.0.0.1", "[::1]", "localhost:3000", "example.com:8443",
            "/path", "?token=abc", "\r\n", "\u{200B}", "<script>", "</script>", "<div>", "<!--x-->",
            "{", "}", "\"op\":\"click\"", "\"index\":1e300", "\"ms\":1e300",
        ]
        for _ in 0..<1_000 {
            let parts = 1 + Int(nextU64() % 6)
            var raw = ""
            for _ in 0..<parts {
                raw += fragments[Int(nextU64() % UInt64(fragments.count))]
            }
            if let page = BrowserAgentOp.webURL(raw) {
                let lower = page.lowercased()
                #expect(lower.hasPrefix("http://") || lower.hasPrefix("https://"))
                #expect(URL(string: page)?.user == nil)
                #expect(URL(string: page)?.password == nil)
            }
            if BrowserUseAllowlist.allows(url: raw, domains: []) {
                let lower = raw.lowercased()
                #expect(lower.hasPrefix("http://") || lower.hasPrefix("https://"))
            }
            if let watchURL = BrowserPageWatch.validatedURL(raw) {
                let comps = URLComponents(string: watchURL)
                #expect(comps?.scheme?.lowercased() == "https")
                #expect(comps?.port == nil || comps?.port == 443)
                #expect(comps?.user == nil && comps?.password == nil)
            }
            _ = BrowserAgentOp.parse(raw, mode: .dev)
            _ = PageText.plain(raw)
            _ = BrowserUseMapping.plainText(fromHTML: raw, limit: 256)
        }
    }
}

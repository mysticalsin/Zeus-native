import Foundation
import Testing
@testable import ZeusCore

@Suite("Browser agent v2 capabilities")
struct BrowserAgentCapabilitiesTests {
    private let shop = BrowserAgentPage(
        url: "https://shop.example/s",
        title: "Shop",
        state: "s1",
        elements: [
            PageElement(index: 1, role: "textbox", text: "Search"),
            PageElement(index: 2, role: "link", text: "USB-C cable", href: "/p/usb-c"),
            PageElement(index: 3, role: "button", text: "Buy now"),
        ]
    )

    private actor FakeBrain {
        private var replies: [String]
        private(set) var prompts: [BrowserAgentPrompt] = []

        init(_ replies: [String]) { self.replies = replies }

        func think(_ prompt: BrowserAgentPrompt) -> String {
            prompts.append(prompt)
            return replies.isEmpty ? #"{"op":"done","answer":"ok"}"# : replies.removeFirst()
        }
    }

    private actor FakeBrowser {
        var page: BrowserAgentPage
        var inspectReply: String
        var extractReply: String
        var approveResult: Bool
        private(set) var executed: [BrowserAgentAction] = []
        private(set) var approvals: [BrowserAgentApproval] = []
        private var stepCount = 0
        var growElementsEachStep = false

        init(page: BrowserAgentPage, extractReply: String = "USB-C cable costs 4.99 EUR.",
             inspectReply: String = "Form #1 (POST /checkout): email:Email, password:Password [sensitive]*",
             approve: Bool = true, growElementsEachStep: Bool = false) {
            self.page = page
            self.extractReply = extractReply
            self.inspectReply = inspectReply
            self.approveResult = approve
            self.growElementsEachStep = growElementsEachStep
        }

        func observe() -> BrowserAgentPage {
            guard growElementsEachStep else { return page }
            stepCount += 1
            return BrowserAgentPage(
                url: "https://shop.example/page/\(stepCount)",
                title: "Page \(stepCount)",
                state: "s\(stepCount)",
                elements: (1...stepCount).map { PageElement(index: $0, role: "link", text: "Item \($0)") }
            )
        }

        func execute(_ action: BrowserAgentAction) -> String? {
            executed.append(action)
            switch action {
            case .command(.extract): return extractReply
            case .inspect: return inspectReply
            default: return nil
            }
        }

        func approve(_ approval: BrowserAgentApproval) -> Bool {
            approvals.append(approval)
            return approveResult
        }
    }

    private func makePorts(_ brain: FakeBrain, _ browser: FakeBrowser) -> BrowserAgentPorts {
        BrowserAgentPorts(
            think: { await brain.think($0) },
            observe: { await browser.observe() },
            execute: { await browser.execute($0) },
            approve: { await browser.approve($0) }
        )
    }

    // MARK: Modes & Directives

    @Test func modeParsingAndAutoInference() {
        #expect(BrowserAgentMode.parse("ask") == .ask)
        #expect(BrowserAgentMode.parse("Ask (read-only)") == .ask)
        #expect(BrowserAgentMode.parse("ACT") == .act)
        #expect(BrowserAgentMode.parse("dev") == .dev)
        #expect(BrowserAgentMode.parse("bogus") == nil)

        #expect(BrowserAgentModeSetting.auto.resolve(goal: "What is the price of the cable?") == .ask)
        #expect(BrowserAgentModeSetting.auto.resolve(goal: "Summarize this article") == .ask)
        #expect(BrowserAgentModeSetting.auto.resolve(goal: "Click Buy now and checkout") == .act)
        #expect(BrowserAgentModeSetting.auto.resolve(goal: "Inspect forms on this page") == .dev)
        #expect(BrowserAgentModeSetting.ask.resolve(goal: "Click everything") == .ask)
        #expect(BrowserAgentModeSetting.dev.resolve(goal: "What is the price?") == .dev)
    }

    @Test func directiveParsingCombinesModeAndPlan() {
        let single = BrowserAgentDirective.parse("/ask What is the refund policy?")
        #expect(single.modeOverride == .ask)
        #expect(single.forcePlan == false)
        #expect(single.goal == "What is the refund policy?")

        let combined = BrowserAgentDirective.parse("  /PLAN /dev   audit the checkout form ")
        #expect(combined.modeOverride == .dev)
        #expect(combined.forcePlan == true)
        #expect(combined.goal == "audit the checkout form")

        let untouched = BrowserAgentDirective.parse("/unknown/path stay intact")
        #expect(untouched.modeOverride == nil)
        #expect(untouched.forcePlan == false)
        #expect(untouched.goal == "/unknown/path stay intact")
    }

    @Test func askModeEnforcesReadOnlyInCode() async {
        // Model tries to click and open in Ask mode; Swift code refuses both without executing them,
        // then accepts read-only extract + done.
        let brain = FakeBrain([
            #"{"op":"click","index":2}"#,
            #"{"op":"open","url":"https://other.example"}"#,
            #"{"op":"extract","question":"price"}"#,
            #"{"op":"done","answer":"4.99 EUR"}"#,
        ])
        let browser = FakeBrowser(page: shop)
        var loop = BrowserAgentLoop(goal: "What is the price?", mode: .ask)
        let outcome = await loop.run(makePorts(brain, browser))
        #expect(outcome == .done("4.99 EUR"))
        #expect(await browser.executed == [.command(.extract(limit: PageText.defaultExtractLimit))])
        let prompts = await brain.prompts
        #expect(prompts[0].system.contains("MODE: ASK (READ-ONLY)"))
        #expect(prompts[1].user.contains("Ask mode is read-only"))
    }

    @Test func devModeAllowsInspectWhileActRejectsIt() async {
        if case .failure(let err) = BrowserAgentOp.parse(#"{"op":"inspect","topic":"forms"}"#, mode: .act) {
            #expect(err == .unknownOp("inspect"))
        } else {
            Issue.record("inspect must not parse in Act mode")
        }

        let parsed = try? BrowserAgentOp.parse(#"{"op":"inspect","topic":"forms"}"#, mode: .dev).get()
        #expect(parsed?.op == .inspect(topic: "forms"))

        // BrowserUseMapping handles .inspect gracefully with read-only extract fallback.
        let mapped = try? BrowserUseMapping.call(for: .inspect(topic: "forms"), snapshot: .empty)
        #expect(mapped == .extract(limit: PageText.defaultExtractLimit))

        let brain = FakeBrain([
            #"{"op":"inspect","topic":"forms"}"#,
            #"{"op":"done","answer":"Found 1 checkout form with a sensitive password field."}"#,
        ])
        let browser = FakeBrowser(page: shop)
        var loop = BrowserAgentLoop(goal: "Inspect checkout form", mode: .dev)
        let outcome = await loop.run(makePorts(brain, browser))
        #expect(outcome == .done("Found 1 checkout form with a sensitive password field."))
        #expect(await browser.executed == [.inspect(topic: "forms")])
        let prompts = await brain.prompts
        #expect(prompts[0].system.contains("MODE: DEV"))
        #expect(prompts[1].user.contains("Page inspection (forms): Form #1"))
    }

    // MARK: Plan Before Act

    @Test func planBeforeActApprovesPinsAndDeclinesSafely() async {
        let planJSON = #"{"summary":"Open cable and check price","steps":["Click USB-C cable","Extract price"]}"#
        let approveBrain = FakeBrain([
            planJSON,
            #"{"op":"click","index":2}"#,
            #"{"op":"done","answer":"4.99 EUR"}"#,
        ])
        let approveBrowser = FakeBrowser(page: shop, approve: true)
        var approvedLoop = BrowserAgentLoop(goal: "find cable price", mode: .act, planBeforeAct: true)
        let okOutcome = await approvedLoop.run(makePorts(approveBrain, approveBrowser))
        #expect(okOutcome == .done("4.99 EUR"))
        #expect(approvedLoop.approvedPlan?.steps == ["Click USB-C cable", "Extract price"])
        let approvals = await approveBrowser.approvals
        #expect(approvals.count == 1)
        #expect(approvals[0].reason == "plan approval before acting")
        let prompts = await approveBrain.prompts
        #expect(prompts.count == 3)
        #expect(prompts[1].user.contains("Approved plan"))
        #expect(prompts[1].user.contains("1. Click USB-C cable"))

        // Declining the plan stops immediately with zero actions executed.
        let declineBrain = FakeBrain([planJSON, #"{"op":"click","index":2}"#])
        let declineBrowser = FakeBrowser(page: shop, approve: false)
        var declinedLoop = BrowserAgentLoop(goal: "find cable price", mode: .act, planBeforeAct: true)
        let declined = await declinedLoop.run(makePorts(declineBrain, declineBrowser))
        #expect(declined == .declined("start the plan"))
        #expect(await declineBrowser.executed.isEmpty)
    }

    // MARK: Context Compaction & Continuation

    @Test func contextCompactorBoundsEarlierStepsAndLoopIncludesSummary() async {
        let records = (1...10).map {
            BrowserAgentRecord(step: $0, op: "scroll(down)", result: "ok", url: "https://shop.example/p/\($0)", key: "k\($0)")
        }
        let summary = BrowserAgentContextCompactor.summarize(earlier: records, maxChars: 180)
        #expect(summary != nil)
        #expect((summary?.count ?? 999) <= 180)
        #expect(summary?.contains("Steps 1–10") == true)

        // Run a 5-step loop: step 5 sees 4 history items -> 1 compacted + 3 verbatim.
        let brain = FakeBrain([
            #"{"op":"scroll","direction":"down"}"#,
            #"{"op":"scroll","direction":"down"}"#,
            #"{"op":"scroll","direction":"down"}"#,
            #"{"op":"scroll","direction":"down"}"#,
            #"{"op":"done","answer":"Reached end"}"#,
        ])
        let browser = FakeBrowser(page: shop, growElementsEachStep: true)
        var loop = BrowserAgentLoop(goal: "scroll to bottom", maxSteps: 6)
        let outcome = await loop.run(makePorts(brain, browser))
        #expect(outcome == .done("Reached end"))
        let prompts = await brain.prompts
        #expect(prompts.count == 5)
        #expect(!prompts[3].user.contains("Earlier steps summary:"))
        #expect(prompts[4].user.contains("Earlier steps summary:"))
    }

    @Test func continuationResumesAfterStepLimitUpToHardCeiling() async throws {
        let brain1 = FakeBrain([
            #"{"op":"scroll","direction":"down"}"#,
            #"{"op":"scroll","direction":"down"}"#,
        ])
        let browser = FakeBrowser(page: shop, growElementsEachStep: true)
        let pinned = BrowserAgentPlan(summary: "Find item", steps: ["Scroll", "Read"])
        var loop1 = BrowserAgentLoop(goal: "find item", maxSteps: 2, mode: .dev, approvedPlan: pinned)
        let hit = await loop1.run(makePorts(brain1, browser))
        #expect(hit == .stepLimit(2))

        let cont = loop1.continuation()
        #expect(cont.canContinue)
        #expect(cont.stepsTaken == 2)
        #expect(cont.mode == .dev)
        #expect(cont.approvedPlan == pinned)

        let brain2 = FakeBrain([#"{"op":"done","answer":"Found it on step 3"}"#])
        var loop2 = try #require(BrowserAgentLoop.resume(from: cont, additionalSteps: 5))
        #expect(loop2.step == 2)
        #expect(loop2.maxSteps == 7)
        let done = await loop2.run(makePorts(brain2, browser))
        #expect(done == .done("Found it on step 3"))
        #expect(loop2.step == 3)

        // Hard 150-step ceiling blocks further continuation.
        let maxed = BrowserAgentContinuation(goal: "g", mode: .act, approvedPlan: nil, history: [], stepsTaken: 150)
        #expect(!maxed.canContinue)
        #expect(BrowserAgentLoop.resume(from: maxed) == nil)
    }

    // MARK: Value-Free Workflows

    @Test func workflowScrubberRemovesTypedValuesAndBlocksSecrets() throws {
        let history = [
            BrowserAgentRecord(step: 1, op: #"open(https://shop.example/search?token=secret123&q=cable)"#, result: "ok", url: "https://shop.example/search?token=secret123", key: "1"),
            BrowserAgentRecord(step: 2, op: #"type(1,"super private query",submit)"#, result: "ok", url: "https://shop.example/search", key: "2"),
            BrowserAgentRecord(step: 3, op: "click(2)", result: "ok", url: "https://shop.example/results", key: "3"),
            BrowserAgentRecord(step: 4, op: "click(99)", result: "failed: missing", url: "https://shop.example/results", key: "4"),
        ]
        let wf = try BrowserAgentWorkflow.scrub(name: "Find USB cable", goal: "Search for {{input_1}} and open first result", mode: .act, history: history).get()
        #expect(wf.placeholders == ["input_1"])
        #expect(wf.steps.count == 3) // failed step excluded
        #expect(wf.steps[0].op == "open(https://shop.example/search)")
        #expect(wf.steps[1].op == #"type(1,"{{input_1}}",submit)"#)
        #expect(!wf.steps[1].op.contains("super private query"))
        #expect(wf.startURL == "https://shop.example/search")

        let rendered = wf.renderGoal(values: ["input_1": "thunderbolt dock"])
        #expect(rendered.contains("Search for thunderbolt dock and open first result"))
        #expect(rendered.contains("Saved workflow outline"))

        // Reject sensitive data in workflow name or goal.
        let cardGoal = BrowserAgentWorkflow.scrub(name: "Pay", goal: "Pay with 4111 1111 1111 1111", mode: .act, history: [])
        if case .failure(.containsSensitiveData) = cardGoal { } else { Issue.record("expected card rejection") }

        let emailGoal = BrowserAgentWorkflow.scrub(name: "Contact", goal: "Email alice@example.com", mode: .act, history: [])
        if case .failure(.containsSensitiveData) = emailGoal { } else { Issue.record("expected email rejection") }

        let pwdName = BrowserAgentWorkflow.scrub(name: "My password login", goal: "Open dashboard", mode: .act, history: [])
        if case .failure(.containsSensitiveData) = pwdName { } else { Issue.record("expected password name rejection") }
    }

    @Test func workflowStorePersistsAtomicallyWith0600AndValidatesImport() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-wf-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("workflows.json")
        let store = BrowserAgentWorkflowStore(fileURL: file)

        let wf = try BrowserAgentWorkflow.scrub(name: "Daily Status", goal: "Read status page", mode: .ask, history: []).get()
        try store.save(wf)
        #expect(store.find(named: "daily status")?.goalTemplate == "Read status page")

        #if !os(Windows)
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.uint16Value
        #expect(perms == 0o600)
        #endif

        let exported = try store.exportData()
        try store.clear()
        #expect(store.load().isEmpty)
        let imported = try store.importData(exported)
        #expect(imported.count == 1)

        // Reject secret-bearing JSON, raw literal type steps, and unsanitized open URLs on import.
        let isoEncoder = JSONEncoder()
        isoEncoder.dateEncodingStrategy = .iso8601

        let badEmailWF = BrowserAgentWorkflow(name: "Leaky", goalTemplate: "Send to bob@example.com")
        let badEmailData = try isoEncoder.encode([badEmailWF])
        do {
            _ = try store.importData(badEmailData)
            Issue.record("expected containsSensitiveData for email in imported workflow")
        } catch let error as BrowserAgentWorkflowError {
            if case .containsSensitiveData = error { } else { Issue.record("unexpected error: \(error)") }
        }

        let rawTypeWF = BrowserAgentWorkflow(
            name: "RawLiteral",
            goalTemplate: "Fill form",
            steps: [BrowserAgentWorkflowStep(op: #"type(1,"MyRawPassword123",submit)"#, urlHost: "shop.example")]
        )
        let rawTypeData = try isoEncoder.encode([rawTypeWF])
        do {
            _ = try store.importData(rawTypeData)
            Issue.record("expected containsSensitiveData for raw literal type step in imported workflow")
        } catch let error as BrowserAgentWorkflowError {
            if case .containsSensitiveData = error { } else { Issue.record("unexpected error: \(error)") }
        }

        let queryOpenWF = BrowserAgentWorkflow(
            name: "QueryLeak",
            goalTemplate: "Open page",
            steps: [BrowserAgentWorkflowStep(op: "open(https://shop.example/reset?token=abc)", urlHost: "shop.example")]
        )
        let queryOpenData = try isoEncoder.encode([queryOpenWF])
        do {
            _ = try store.importData(queryOpenData)
            Issue.record("expected containsSensitiveData for query-bearing open step in imported workflow")
        } catch let error as BrowserAgentWorkflowError {
            if case .containsSensitiveData = error { } else { Issue.record("unexpected error: \(error)") }
        }
    }

    // MARK: Scheduled HTTPS Page Watches

    @Test func pageWatchEnforcesStrictHTTPSAndEvaluatesDeterministically() throws {
        #expect(BrowserPageWatch.validatedURL("https://example.com/status") == "https://example.com/status")
        #expect(BrowserPageWatch.validatedURL("https://fdic.gov/news") == "https://fdic.gov/news")
        for blocked in [
            "http://example.com/status",
            "file:///etc/passwd",
            "javascript:alert(1)",
            "https://user:pass@example.com/status",
            "https://localhost/admin",
            "https://localhost./admin",
            "https://foo.local/status",
            "https://foo.local./status",
            "https://metadata.google.internal./computeMetadata",
            "https://metadata.goog/computeMetadata",
            "https://printer.lan/status",
            "https://router.home.arpa/status",
            "https://foo..bar/status",
            "https://127.0.0.1/status",
            "https://127.1/admin",
            "https://127.0.1/admin",
            "https://10.0.0.5/status",
            "https://10.1/internal",
            "https://0x7f.0.0.1/admin",
            "https://0177.0.0.1/admin",
            "https://192.168.1.1/status",
            "https://169.254.169.254/latest/meta-data",
            "https://169.254.43518/latest",
            "https://172.16.0.1/internal",
            "https://100.100.100.200/latest",
            "https://224.0.0.1/multicast",
            "https://[::1]/status",
            "https://[::ffff:127.0.0.1]/status",
        ] {
            #expect(BrowserPageWatch.validatedURL(blocked) == nil, "Expected \(blocked) to be rejected")
        }

        let containsWatch = try #require(BrowserPageWatch.make(name: "Stock", url: "https://shop.example/item", matchMode: .contains, needle: "In Stock", intervalMinutes: 2))
        #expect(containsWatch.intervalMinutes == BrowserPageWatch.minIntervalMinutes) // clamped from 2 -> 5
        #expect(containsWatch.enabled == false) // default off!
        #expect(containsWatch.evaluate(pageText: "Currently in   stock today").matched)
        #expect(!containsWatch.evaluate(pageText: "Sold out").matched)

        let missingWatch = try #require(BrowserPageWatch.make(name: "Outage", url: "https://status.example.com", matchMode: .missing, needle: "All Systems Operational"))
        #expect(!missingWatch.evaluate(pageText: "All Systems Operational").matched)
        #expect(missingWatch.evaluate(pageText: "Degraded Performance").matched)

        var changedWatch = try #require(BrowserPageWatch.make(name: "Releases", url: "https://releases.example.com", matchMode: .changed, enabled: true))
        let baseline = changedWatch.evaluate(pageText: "v1.0.0")
        #expect(!baseline.matched) // first baseline check never false-triggers
        changedWatch.lastDigest = baseline.digest
        #expect(!changedWatch.evaluate(pageText: "v1.0.0").matched)
        #expect(changedWatch.evaluate(pageText: "v1.1.0").matched)
    }

    // MARK: CLI & MCP Wiring

    @Test func cliAndMCPParseBrowseV2Options() throws {
        let parsed = try ZeusCLI.parse(["browse", "--mode", "dev", "--plan", "--save-workflow", "Audit Forms", "inspect", "checkout"], id: "b1")
        #expect(parsed.command?.op == .browse)
        #expect(parsed.command?.browseMode == "dev")
        #expect(parsed.command?.browsePlan == true)
        #expect(parsed.command?.browseSaveWorkflow == "Audit Forms")
        #expect(parsed.command?.text == "inspect checkout")

        let cont = try ZeusCLI.parse(["browse", "--continue"], id: "b2")
        #expect(cont.command?.op == .browse)
        #expect(cont.command?.browseContinue == true)
        #expect(cont.command?.text == nil)

        let wf = try ZeusCLI.parse(["browse", "--workflow", "Daily Status"], id: "b3")
        #expect(wf.command?.browseWorkflow == "Daily Status")

        #expect(throws: ZeusCLIError.self) { try ZeusCLI.parse(["browse", "--mode", "root", "go"]) }
        #expect(throws: ZeusCLIError.self) { try ZeusCLI.parse(["ask", "--continue", "hello"]) }

        // MCP zeus_browse mapping
        let mcpDev = try #require(ZeusControlMCPServer.buildCommand(tool: "zeus_browse", args: [
            "goal": .string("inspect forms"),
            "mode": .string("dev"),
            "plan": .bool(true),
            "save_workflow": .string("Checkout Audit"),
        ]))
        #expect(mcpDev.command.browseMode == "dev")
        #expect(mcpDev.command.browsePlan == true)
        #expect(mcpDev.command.browseSaveWorkflow == "Checkout Audit")

        let mcpContinue = try #require(ZeusControlMCPServer.buildCommand(tool: "zeus_browse", args: [
            "continue_run": .bool(true),
        ]))
        #expect(mcpContinue.command.browseContinue == true)

        #expect(ZeusControlMCPServer.buildCommand(tool: "zeus_browse", args: ["mode": .string("invalid"), "goal": .string("x")]) == nil)
        #expect(ZeusControlMCPServer.buildCommand(tool: "zeus_browse", args: [:]) == nil)
    }
}

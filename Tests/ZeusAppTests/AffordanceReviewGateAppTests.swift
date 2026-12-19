import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Decision 4 (binding): model-written script or command text runs only behind a review card that shows the
/// full text, and a token bound to the exact text hash. These tests cover the path that mints the tokens.
@MainActor
final class RecordingReviewPresenter: AffordanceReviewPresenting {
    private(set) var shown: [(title: String, fullText: String, cannotUndo: Bool)] = []
    var answer = true
    func present(title: String, fullText: String, cannotUndo: Bool) async -> Bool {
        shown.append((title, fullText, cannotUndo))
        return answer
    }
}

@MainActor
@Suite("Affordance review gate")
struct AffordanceReviewGateAppTests {
    private func make() -> (gate: AffordanceReviewGate, presenter: RecordingReviewPresenter, plans: AffordanceApprovalAuthority, scripts: ScriptApprovalAuthority) {
        let presenter = RecordingReviewPresenter()
        let plans = AffordanceApprovalAuthority()
        let scripts = ScriptApprovalAuthority()
        return (AffordanceReviewGate(approvals: plans, scripts: scripts, presenter: presenter), presenter, plans, scripts)
    }

    private func typingPlan(_ text: String) -> AffordancePlan {
        AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Type", typedText: text), target: AffordanceTarget(bundleID: "com.example.notes", pid: 4242), graph: nil
        )
    }

    @Test func allowingTheCardMintsATokenForExactlyThatPlanAndNothingElse() async throws {
        let (gate, presenter, plans, _) = make()
        let plan = typingPlan("hello")
        let token = try #require(await gate.requestApproval(for: plan))
        #expect(presenter.shown.count == 1)
        try plans.redeem(token, for: plan)
        #expect(throws: AffordanceApprovalError.self) { try plans.redeem(token, for: typingPlan("hello there")) }
    }

    @Test func decliningTheCardMintsNothing() async {
        let (gate, presenter, _, _) = make()
        presenter.answer = false
        #expect(await gate.requestApproval(for: typingPlan("hello")) == nil)
    }

    @Test func aPlanThatNeedsNoReviewShowsNoCardAndGetsNoToken() async {
        let (gate, presenter, _, _) = make()
        let navigation = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Down", keyChord: "pagedown"), target: AffordanceTarget(bundleID: "a", pid: 1), graph: nil
        )
        #expect(!navigation.requiresReview)
        #expect(await gate.requestApproval(for: navigation) == nil)
        #expect(presenter.shown.isEmpty)
    }

    @Test func theCardShowsEveryByteOfTheTextTheStepWillType() async {
        let (gate, presenter, _, _) = make()
        let text = "ls -la ~/Documents && echo done"
        _ = await gate.requestApproval(for: typingPlan(text))
        #expect(presenter.shown.first?.fullText.contains(text) == true)
        #expect(presenter.shown.first?.cannotUndo == false)
    }

    @Test func aScriptNeedsTheCardToShowItsFullSourceAndTheTokenIsBoundToItsHash() async throws {
        let (gate, presenter, _, scripts) = make()
        let source = "do shell script \"ls\""
        let request = ScriptReviewRequest(summary: "List files", source: source, namedCapabilities: [.shellScript])
        let token = try #require(await gate.requestApproval(for: request))
        let text = try #require(presenter.shown.first?.fullText)
        #expect(text.contains(source), "the full source is on the card")
        #expect(text.contains(ScriptCapability.shellScript.plainWords), "the card names what it can do")
        #expect(presenter.shown.first?.cannotUndo == true)
        #expect(token.scriptHash == ScriptHash.sha256Hex(source))
        _ = try scripts.redeem(token, source: source)
        #expect(throws: ScriptApprovalError.self) { try scripts.redeem(token, source: source + " ") }
    }

    @Test func aScriptWithAnUnnamedCapabilityOrANonLiteralTargetNeverReachesTheCard() async {
        let (gate, presenter, _, _) = make()
        let sneaky = ScriptReviewRequest(summary: "Tidy", source: "do shell script \"ls\"", namedCapabilities: [])
        #expect(await gate.requestApproval(for: sneaky) == nil)
        let computed = ScriptReviewRequest(summary: "Open", source: "set n to \"Notes\"\ntell application n to activate")
        #expect(await gate.requestApproval(for: computed) == nil)
        #expect(presenter.shown.isEmpty, "the user is not asked to approve something that cannot run")
    }

    @Test func declineMeansNoScriptToken() async {
        let (gate, presenter, _, _) = make()
        presenter.answer = false
        #expect(await gate.requestApproval(for: ScriptReviewRequest(summary: "Math", source: "return 1")) == nil)
    }

    // MARK: The card adapter

    @Test func theDesktopCardPresenterPassesShortTextVerbatimAndRefusesTextItCouldNotShowInFull() async {
        #if DEBUG
        let controller = DesktopActionReviewController()
        var requests: [DesktopActionReviewRequest] = []
        controller.approvalOverride = { request in requests.append(request); return true }
        let presenter = DesktopCardReviewPresenter(controller: controller)
        #expect(await presenter.present(title: "Type", fullText: "Type \"hello\" into pid 1", cannotUndo: false))
        #expect(requests.first?.step.text == "Type \"hello\" into pid 1")
        let long = String(repeating: "x", count: DesktopCardReviewPresenter.maxFullTextCharacters + 1)
        #expect(await !presenter.present(title: "Type", fullText: long, cannotUndo: false), "fail closed rather than show a truncated card")
        #expect(requests.count == 1, "the card was never raised for text it cannot show")
        #expect(await !presenter.present(title: "Type", fullText: "a\nb\nc", cannotUndo: false), "a card shows a single line in full")
        #endif
    }

    // MARK: The gate owns the authorities

    @Test func theGateOwnsTheOnlyPairOfAuthoritiesAndTokensRedeemAgainstThem() async throws {
        let presenter = RecordingReviewPresenter()
        let gate = AffordanceReviewGate(presenter: presenter)
        let plan = typingPlan("hello")
        let token = try #require(await gate.requestApproval(for: plan))
        try gate.approvals.redeem(token, for: plan)

        let script = ScriptReviewRequest(summary: "Open Notes", source: "tell application \"Notes\" to activate", targetBundleIDs: ["com.apple.Notes"])
        let scriptToken = try #require(await gate.requestApproval(for: script))
        #expect(try gate.scripts.validate(scriptToken, source: script.source).isEmpty)
    }

    // MARK: Who may mint

    /// Only the review path mints. The method has one unmistakable name, so a whole-word scan of every source
    /// file finds a bypass in any spelling (an extension, a protocol existential, a typealias, a method
    /// reference, a backticked name). The gate and the two declaration files are the only places it may appear.
    @Test func onlyTheReviewGateMintsTokensAndNoBareApprovalValueExists() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sources = root.appendingPathComponent("Sources")
        let mintAllowed: Set<String> = ["ScriptApproval.swift", "AffordanceApproval.swift", "AffordanceReviewGate.swift"]
        let gateAllowed: Set<String> = ["AffordanceReviewGate.swift", "AffordanceApproval.swift"]
        var offenders: [String] = []
        let enumerator = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        var scanned = 0
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            scanned += 1
            let text = try String(contentsOf: url, encoding: .utf8)
            let name = url.lastPathComponent
            if ApprovalMintPolicy.mintsTokens(in: text), !mintAllowed.contains(name) { offenders.append("\(name): mints a token") }
            if ApprovalMintPolicy.buildsAGateOrPresenter(in: text), !gateAllowed.contains(name) {
                offenders.append("\(name): builds a review gate or its own presenter")
            }
            if text.contains("public func mintAfterUserAllowed") { offenders.append("\(name): the mint method must not be public") }
            if text.range(of: #"enum AffordanceApproval\b"#, options: .regularExpression) != nil || (text.contains("case approved") && name.hasPrefix("Affordance")) {
                offenders.append("\(name): a bare approval value")
            }
        }
        #expect(scanned > 100, "the scan found the sources")
        #expect(offenders.isEmpty, "\(offenders)")
        let script = try String(contentsOf: sources.appendingPathComponent("ZeusCore/Affordance/ScriptApproval.swift"), encoding: .utf8)
        let plan = try String(contentsOf: sources.appendingPathComponent("ZeusCore/Affordance/AffordanceApproval.swift"), encoding: .utf8)
        #expect(script.contains("package func mintAfterUserAllowed(for"))
        #expect(plan.contains("package func mintAfterUserAllowed(for"))
    }
}

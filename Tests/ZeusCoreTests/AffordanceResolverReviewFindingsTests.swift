import Foundation
import Testing
import ZeusCore

/// Review findings 3 and 12: text typed with a chord, and web addresses the model wrote.
@Suite("Affordance resolver review findings")
struct AffordanceResolverReviewFindingsTests {
    static let target = AffordanceTarget(bundleID: "com.example.notes", pid: 4242)

    private func plan(_ intent: AffordanceIntent) -> AffordancePlan {
        AffordanceResolver.resolve(intent: intent, target: Self.target, graph: nil)
    }

    @Test func aNavigationChordWithTypedTextIsStillReviewed() {
        let plan = plan(AffordanceIntent(name: "Type", keyChord: "pagedown", typedText: "hello"))
        #expect(plan.requiresReview)
        #expect(plan.steps.first?.risk.riskClass == .edit)
    }

    @Test func aNavigationChordAloneStaysUnreviewed() {
        #expect(!plan(AffordanceIntent(name: "Down", keyChord: "pagedown")).requiresReview)
    }

    @Test func theMoreSevereOfTheChordAndTheTextWins() {
        #expect(plan(AffordanceIntent(name: "x", keyChord: "cmd+delete", typedText: "a")).steps.first?.risk.riskClass == .delete)
        #expect(plan(AffordanceIntent(name: "x", keyChord: "cmd+return", typedText: "a")).steps.first?.risk.riskClass == .send)
    }

    @Test func typedTextWithALineBreakCanSubmitSoItIsRatedAsSending() {
        for text in ["ls -la\n", "a\rb", "one\r\ntwo"] {
            let risk = plan(AffordanceIntent(name: "Type", typedText: text)).steps.first?.risk
            #expect(risk?.riskClass == .send, "\(text.debugDescription)")
            #expect(risk?.cannotUndo == true)
        }
        #expect(plan(AffordanceIntent(name: "Type", typedText: "plain")).steps.first?.risk.riskClass == .edit)
    }

    @Test func aWebAddressTheModelWroteIsReviewedBecauseItsQueryStringCanCarryDataOut() {
        let plan = plan(AffordanceIntent(name: "Open", url: "https://example.com/?q=my-private-notes"))
        #expect(plan.requiresReview)
        #expect(plan.steps.first?.risk.riskClass == .send)
        #expect(AffordanceIntent(name: "x").urlSource == .model, "a URL is model-written unless the caller says otherwise")
    }

    @Test func aLinkReadVerbatimFromTheScreenMayOpenWithoutReview() {
        let url = "https://example.com/docs"
        let graph = AffordanceGraph(
            bundleID: "com.example.notes", version: "1", menuItems: [], lazySubmenus: [], userShortcutNames: [], urlSchemes: [],
            screenLinks: [url]
        )
        let plan = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Open", url: url, urlSource: .screenLink), target: Self.target, graph: graph
        )
        #expect(!plan.requiresReview)
    }

    @Test func aScreenLinkThatIsNotAWebAddressStillGetsNoStep() {
        #expect(plan(AffordanceIntent(name: "Go", url: "javascript:alert(1)", urlSource: .screenLink)).steps.isEmpty)
    }
}

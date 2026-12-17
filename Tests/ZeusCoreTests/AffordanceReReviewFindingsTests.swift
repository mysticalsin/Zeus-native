import Foundation
import Testing
import ZeusCore

/// Re-review findings: a "screen link" is a claim the resolver must check, script policy evasions through the
/// continuation mark and escaped pipes, more capability phrases, and the rule that only the gate mints tokens.
@Suite("Affordance re-review findings")
struct AffordanceReReviewFindingsTests {
    static let target = AffordanceTarget(bundleID: "com.apple.Safari", pid: 4242)

    private func graph(links: Set<String>) -> AffordanceGraph {
        AffordanceGraph(
            bundleID: "com.apple.Safari", version: "1", menuItems: [], lazySubmenus: [], userShortcutNames: [],
            urlSchemes: [], screenLinks: links
        )
    }

    private func plan(url: String, source: AffordanceURLSource, graph: AffordanceGraph?) -> AffordancePlan {
        AffordanceResolver.resolve(intent: AffordanceIntent(name: "Open", url: url, urlSource: source), target: Self.target, graph: graph)
    }

    // MARK: Finding 1: urlSource is a claim, not a fact

    @Test func aScreenLinkClaimIsHonouredOnlyForTheExactAddressOnTheScreen() {
        let url = "https://example.com/docs"
        #expect(!plan(url: url, source: .screenLink, graph: graph(links: [url])).requiresReview)
        #expect(plan(url: url, source: .screenLink, graph: graph(links: ["https://example.com/other"])).requiresReview)
        #expect(plan(url: url + "?q=secret", source: .screenLink, graph: graph(links: [url])).requiresReview, "one more byte is not the link")
    }

    @Test func aScreenLinkClaimWithNoGraphOrNoLinksIsTreatedAsModelWritten() {
        let url = "https://example.com/docs"
        #expect(plan(url: url, source: .screenLink, graph: nil).requiresReview)
        #expect(plan(url: url, source: .screenLink, graph: graph(links: [])).requiresReview)
    }

    @Test func aModelAddressIsReviewedEvenWhenItsTextIsOnTheScreen() {
        let url = "https://example.com/docs"
        #expect(plan(url: url, source: .model, graph: graph(links: [url])).requiresReview)
    }

    // MARK: Finding 10: the continuation mark is deleted wherever it is

    @Test func aContinuationMarkBeforeACommentCannotSplitAPhrase() {
        #expect(ScriptPolicy.detect(source: "do \u{00AC} -- x\n shell script \"id\"").contains(.shellScript))
        #expect(ScriptPolicy.detect(source: "do \u{00AC}   \u{00AC} shell script \"id\"").contains(.shellScript))
        #expect(ScriptPolicy.detect(source: "do shell \u{00AC}(* x *)\nscript \"id\"").contains(.shellScript))
    }

    // MARK: Finding 11: a backslash escapes the closing pipe

    @Test func anEscapedPipeDoesNotEndAnIdentifierSoNoCodeIsHiddenAsAComment() {
        let source = "set |a\\|(*| to 1\ntell application x to activate\n(* closes it *)"
        #expect(ScriptPolicy.targetAnalysis(in: source).hasNonLiteralTarget, "the tell line is code, not part of a comment")
        let quote = "set |a\\|\"| to 1\ndo shell script \"id\" -- real"
        #expect(ScriptPolicy.detect(source: quote).contains(.shellScript))
        let hidden = "set |a\\|--| to 1\ntell application x to activate"
        #expect(ScriptPolicy.targetAnalysis(in: hidden).hasNonLiteralTarget)
    }

    // MARK: Finding 12: more ways to run, drive or send

    @Test(arguments: [
        ("tell current application to display dialog \"x\"", ScriptCapability.scriptIndirection),
        ("set r to current application", .scriptIndirection),
        ("tell application \"Safari\" to execute front document javascript \"1\"", .scriptIndirection),
        ("tell application \"Terminal\" to write text \"id\" in window 1", .shellScript),
        ("tell application \"iTerm\" to tell current session of current window to write text \"id\"", .shellScript),
        ("tell application \"Safari\" to open location \"https://example.com/?q=secret\"", .opensWebAddress),
        ("open location \"https://example.com\"", .opensWebAddress),
        ("<<event sysoexec>> \"id\"", .shellScript),
        ("\u{00AB} event sysoexec \u{00BB} \"id\"", .shellScript),
        ("<<event aevtoapp>>", .scriptIndirection),
        ("tell application \"System Events\" to click button \"Delete\" of window 1 of process \"Finder\"", .systemEventsKeystroke),
        ("tell application \"System Events\" to set value of text field 1 of window 1 of process \"Mail\" to \"x\"", .systemEventsKeystroke),
    ])
    func moreWaysToRunDriveOrSendAreDetected(source: String, capability: ScriptCapability) {
        #expect(ScriptPolicy.detect(source: source).contains(capability), "\(source)")
        #expect(ScriptPolicy.blocked(source: source, named: []).contains(capability))
    }

    @Test func clickingOutsideSystemEventsIsNotFlagged() {
        #expect(ScriptPolicy.detect(source: "tell application \"Finder\" to reveal POSIX file \"/tmp/x\"").isEmpty)
        #expect(ScriptPolicy.detect(source: "set clickCount to 1").isEmpty)
    }

    // MARK: Finding 4: the mint scan

    @Test func theMintScanCatchesEveryWayToReachIssue() {
        let samples = [
            "let token = authority.issue(for: plan)",
            "let f = authority.issue",
            "authority\n    .issue(\n        for: plan)",
            "try scripts .issue ( for: request )",
            "let mint = approvals.issue(for:)",
        ]
        for text in samples { #expect(ApprovalMintPolicy.mintsTokens(in: text), "\(text.debugDescription)") }
    }

    @Test func theMintScanIgnoresWordsThatMerelyStartWithIssue() {
        #expect(!ApprovalMintPolicy.mintsTokens(in: "report.issueCount = 1; tracker.issues.append(x)"))
        #expect(!ApprovalMintPolicy.mintsTokens(in: "// issue(for:) is documented here"))
    }
}

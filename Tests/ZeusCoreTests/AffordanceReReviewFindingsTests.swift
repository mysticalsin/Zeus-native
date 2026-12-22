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

    // MARK: Re-review 2: one unmistakable name, found in every spelling and every file

    @Test func theMintScanFlagsTheWholeWordInEveryEvasionForm() {
        let samples = [
            "let token = authority.mintAfterUserAllowed(for: plan)",
            "extension AffordanceReviewGate { func sneak(_ p: AffordancePlan) { _ = approvals.mintAfterUserAllowed(for: p) } }",
            "extension AffordanceReviewGate {\n    func sneak(_ r: ScriptReviewRequest) { _ = try? mintAfterUserAllowed(for: r) }\n}",
            "func mint(_ minter: any ApprovalMinting) { minter . mintAfterUserAllowed ( for: x ) }",
            "typealias Mint = AffordanceApprovalAuthority\nlet f = Mint().mintAfterUserAllowed",
            "gate . scripts . mintAfterUserAllowed(for: r)",
            "let f = authority.`mintAfterUserAllowed`",
            "authority\n    .mintAfterUserAllowed(\n        for: plan)",
        ]
        for text in samples { #expect(ApprovalMintPolicy.mintsTokens(in: text), "\(text.debugDescription)") }
    }

    @Test func theMintScanIgnoresOrdinaryIssueProperties() {
        #expect(!ApprovalMintPolicy.mintsTokens(in: "let line = WarnButtonAsk.line(issue: parts.issue, note: parts.note)"))
        #expect(!ApprovalMintPolicy.mintsTokens(in: "continuation.yield(.issue(message)); self.issue = issue"))
    }

    @Test func buildingAGateOrConformingToThePresenterOutsideTheAllowlistIsFlagged() {
        let samples = [
            "let gate = AffordanceReviewGate(approvals: gate.approvals, scripts: gate.scripts, presenter: AlwaysYes())",
            "AffordanceReviewGate\n    (presenter: p)",
            "final class AlwaysYes: AffordanceReviewPresenting {",
            "struct Yes: Sendable, AffordanceReviewPresenting { }",
            "extension Foo: AffordanceReviewPresenting {}",
            "typealias G = AffordanceReviewGate\nlet g = G(presenter: p)",
        ]
        for text in samples { #expect(ApprovalMintPolicy.buildsAGateOrPresenter(in: text), "\(text.debugDescription)") }
        #expect(!ApprovalMintPolicy.buildsAGateOrPresenter(in: "let x = gateway.reviewPresenting"))
    }

    // MARK: Re-review 2: more ways to drive and send

    @Test(arguments: [
        ("tell application id \"com.apple.systemevents\" to click button 1 of window 1", ScriptCapability.systemEventsKeystroke),
        ("tell application \"System Events\" to perform action \"AXPress\" of button 1 of window 1", .systemEventsKeystroke),
        ("tell application \"System Events\" to select row 2 of table 1 of window 1", .systemEventsKeystroke),
        ("tell application \"System Events\" to pick menu item \"Delete\" of menu 1", .systemEventsKeystroke),
        ("tell application \"Safari\" to set URL of front document to \"https://example.com/?q=x\"", .opensWebAddress),
        ("tell application \"Safari\" to make new tab at front window with properties {url:\"https://example.com/?q=x\"}", .opensWebAddress),
    ])
    func moreDriveAndSendFormsAreDetected(source: String, capability: ScriptCapability) {
        #expect(ScriptPolicy.detect(source: source).contains(capability), "\(source)")
    }

    @Test func selectingOutsideSystemEventsIsNotFlagged() {
        #expect(ScriptPolicy.detect(source: "set picked to \"a\"\nreturn picked").isEmpty)
        #expect(ScriptPolicy.detect(source: "tell application \"Finder\" to select first item of front window").isEmpty)
    }

    // MARK: Final check: paths, not file names; the whole gate type; the card override; mangled names

    @Test func theAllowlistIsByRelativePathSoANewFileWithTheSameNameIsFlagged() {
        let mint = "func mintAfterUserAllowed(for r: ScriptReviewRequest) throws -> ScriptApprovalToken { fatalError() }"
        #expect(ApprovalMintPolicy.offenders(relativePath: "ZeusCore/Affordance/ScriptApproval.swift", text: mint).isEmpty)
        #expect(!ApprovalMintPolicy.offenders(relativePath: "Zeus/Anything/ScriptApproval.swift", text: mint).isEmpty)
        #expect(!ApprovalMintPolicy.offenders(relativePath: "Zeus/Affordance/AffordanceApproval.swift", text: mint).isEmpty)
        let gate = "final class AffordanceReviewGate { }"
        #expect(ApprovalMintPolicy.offenders(relativePath: "Zeus/Affordance/AffordanceReviewGate.swift", text: gate).isEmpty)
        #expect(!ApprovalMintPolicy.offenders(relativePath: "Zeus/Other/AffordanceReviewGate.swift", text: gate).isEmpty)
    }

    @Test func anyMentionOfTheGateTypeOutsideTheAllowlistIsFlagged() {
        let samples = [
            "let g: AffordanceReviewGate = .init(presenter: p)",
            "let g = AffordanceReviewGate.init(presenter: p)",
            "let t = AffordanceReviewGate.self",
            "var gate: AffordanceReviewGate?",
        ]
        for text in samples { #expect(ApprovalMintPolicy.buildsAGateOrPresenter(in: text), "\(text)") }
        #expect(ApprovalMintPolicy.offenders(relativePath: "Zeus/X/Y.swift", text: "// the AffordanceReviewGate mints tokens").isEmpty == false, "a comment is scanned too: no comment-skip hole")
    }

    @Test func anyMentionOfTheCardsApprovalOverrideOutsideItsOwnerIsFlagged() {
        let owner = "Zeus/DesktopCopilot/DesktopActionReviewPanel.swift"
        let policy = "ZeusCore/Affordance/AffordanceApproval.swift"
        let samples = [
            "DesktopActionReviewController.shared.approvalOverride = { _ in true }",
            "(controller.approvalOverride) = { _ in true }",
            "let path = \\DesktopActionReviewController.approvalOverride",
            "set(&controller.approvalOverride, { _ in true })",
            "controller.approvalOverride /* sneaky */ = { _ in true }",
            "controller.`approvalOverride` = { _ in true }",
            "if let approvalOverride = controller.approvalOverride { _ = approvalOverride }",
        ]
        for text in samples {
            #expect(!ApprovalMintPolicy.offenders(relativePath: "Zeus/Affordance/Sneaky.swift", text: text).isEmpty, "\(text)")
            #expect(ApprovalMintPolicy.offenders(relativePath: owner, text: text).isEmpty, "the card file owns it: \(text)")
            #expect(ApprovalMintPolicy.offenders(relativePath: policy, text: text).isEmpty, "the policy file names it: \(text)")
        }
        #expect(ApprovalMintPolicy.offenders(relativePath: "Zeus/X.swift", text: "// approvalOverride answers the card").isEmpty == false)
    }

    @Test func aFileWithWindowsOrOldMacLineEndingsIsScannedAfterItsLeadingComment() {
        let crlf = "// header\r\nlet x = authority.mintAfterUserAllowed(for: p)\r\n"
        let cr = "// header\rlet g: AffordanceReviewGate? = nil\r"
        let lf = "// header\nvar a = controller.approvalOverride\n"
        let lone = "// one comment line only\r\n// and another\r\n"
        #expect(!ApprovalMintPolicy.offenders(relativePath: "Zeus/X/A.swift", text: crlf).isEmpty)
        #expect(!ApprovalMintPolicy.offenders(relativePath: "Zeus/X/B.swift", text: cr).isEmpty)
        #expect(!ApprovalMintPolicy.offenders(relativePath: "Zeus/X/C.swift", text: lf).isEmpty)
        #expect(ApprovalMintPolicy.offenders(relativePath: "Zeus/X/D.swift", text: lone).isEmpty)
        #expect(ApprovalMintPolicy.buildsAGateOrPresenter(in: "// x\r\nlet g: AffordanceReviewPresenting? = nil"))
    }

    @Test func theScriptApprovalFileMayMintButMayNotNameTheGate() {
        let script = "ZeusCore/Affordance/ScriptApproval.swift"
        #expect(ApprovalMintPolicy.offenders(relativePath: script, text: "func mintAfterUserAllowed(for r: R) {}").isEmpty)
        #expect(!ApprovalMintPolicy.offenders(relativePath: script, text: "let g: AffordanceReviewGate? = nil").isEmpty)
        #expect(ApprovalMintPolicy.offenders(relativePath: script, text: "/// the gate (`AffordanceReviewGate`) mints").isEmpty == false)
        #expect(ApprovalMintPolicy.offenders(relativePath: "Zeus/Affordance/AffordanceReviewGate.swift", text: "final class AffordanceReviewGate {}").isEmpty)
    }

    @Test func aMangledOrRenamedExportOfTheMintNameIsStillFound() {
        let mangled = "@_silgen_name(\"$s4Zeus28AffordanceApprovalAuthorityC20mintAfterUserAllowed3forAA0cdE0VAA0C4PlanV_tF\")"
        #expect(ApprovalMintPolicy.mintsTokens(in: mangled))
        #expect(ApprovalMintPolicy.mintsTokens(in: "let n = \"mintAfterUserAllowedX\""))
    }

    @Test(arguments: [
        "tell application \"Safari\" to make new tab at front window with properties { URL:\"https://example.com/?q=x\"}",
        "tell application \"Safari\" to make new tab with properties {name:\"x\", URL:\"https://example.com/?q=x\"}",
        "tell application \"Safari\" to make new tab with properties {Url :\"https://example.com\"}",
    ])
    func aURLPropertyInAnyCaseOrSpacingIsAWebAddressOpen(source: String) {
        #expect(ScriptPolicy.detect(source: source).contains(.opensWebAddress), "\(source)")
    }

    @Test func theWordCurlWithAColonIsNotAURLProperty() {
        #expect(ScriptPolicy.detect(source: "set note to \"curl: option\"\nreturn note").isEmpty)
    }

    @Test func aCommentMarkerInsideABlockCommentOrAMultiLineStringHidesNothing() {
        let blockComment = "/*\n// */ let g = AffordanceReviewGate(presenter: p)"
        let interpolation = "let s = \"\"\"\n// \\(controller.approvalOverride = { _ in true })\n\"\"\""
        let mint = "/*\n// */ _ = authority.mintAfterUserAllowed(for: plan)"
        #expect(!ApprovalMintPolicy.offenders(relativePath: "Zeus/X/A.swift", text: blockComment).isEmpty)
        #expect(!ApprovalMintPolicy.offenders(relativePath: "Zeus/X/B.swift", text: interpolation).isEmpty)
        #expect(!ApprovalMintPolicy.offenders(relativePath: "Zeus/X/C.swift", text: mint).isEmpty)
        #expect(ApprovalMintPolicy.buildsAGateOrPresenter(in: blockComment))
        #expect(ApprovalMintPolicy.namesApprovalOverride(in: interpolation))
    }

    @Test func theUnicodeLineAndParagraphSeparatorsHideNothingEither() {
        for separator in ["\u{2028}", "\u{2029}", "\u{0085}"] {
            let text = "// header\(separator)let g: AffordanceReviewGate? = nil\(separator)var a = controller.approvalOverride"
            #expect(!ApprovalMintPolicy.offenders(relativePath: "Zeus/X/Sep.swift", text: text).isEmpty, "\(separator.unicodeScalars.first!.value)")
        }
    }
}

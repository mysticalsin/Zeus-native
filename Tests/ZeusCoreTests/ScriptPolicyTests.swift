import Foundation
import Testing
import ZeusCore

@Suite("Script policy")
struct ScriptPolicyTests {
    static let allowedScripts: [String] = [
        "tell application \"Finder\" to reveal POSIX file \"/tmp/synthetic.txt\"",
        "tell application \"Notes\"\n  make new note with properties {name:\"Hi\", body:\"Body\"}\nend tell",
        "tell application \"Music\" to playpause",
        "display dialog \"hello\" buttons {\"OK\"}",
        "set total to 1 + 2\nreturn total",
        "return 1 -- an ordinary comment is fine\nreturn 2 # so is this",
        "set theName to \"Dana Lee\"\ntell application \"Calendar\" to activate",
    ]

    static let blockedScripts: [(source: String, capability: ScriptCapability)] = [
        ("do shell script \"ls\"", .shellScript),
        // A model-written address can carry data out in its query string, so opening one is named on the card.
        ("tell application \"Safari\" to open location \"https://example.com\"", .opensWebAddress),
        // A phrase inside a comment is flagged too: the check reads the raw and the comment-free text and takes both.
        ("-- do shell script \"x\"\nreturn 1", .shellScript),
        ("# keystroke \"x\"\nreturn 1", .systemEventsKeystroke),
        ("(* run script \"x\" *)\nreturn 1", .scriptIndirection),
        ("DO   SHELL\n  SCRIPT \"ls\"", .shellScript),
        ("do shell \u{00AC}\nscript \"ls\"", .shellScript),
        ("do\tshell script \"ls\" with administrator privileges", .shellScript),
        ("\u{00AB}event sysoexec\u{00BB} \"ls\"", .shellScript),
        ("tell application \"Terminal\" to do script \"ls\"", .shellScript),
        ("tell application \"System Events\" to keystroke \"secret\"", .systemEventsKeystroke),
        ("tell application \"System Events\"\n  key code 36\nend tell", .systemEventsKeystroke),
        ("tell application \"System Events\" to KEYSTROKE \"x\" using {command down}", .systemEventsKeystroke),
        ("tell application \"Keychain Access\" to activate", .credentialAccess),
        ("set x to \"security find-generic-password -s foo\"", .credentialAccess),
        ("tell application \"1Password\" to activate", .credentialAccess),
        ("read POSIX file \"~/.ssh/id_rsa\"", .credentialAccess),
        ("run script \"return 1\"", .scriptIndirection),
        ("run script file \"/tmp/a.scpt\"", .scriptIndirection),
        ("set s to load script file \"/tmp/a.scpt\"", .scriptIndirection),
        ("use framework \"Foundation\"\nreturn 1", .scriptIndirection),
        ("tell application \"Safari\" to do JavaScript \"1\" in tab 1 of window 1", .scriptIndirection),
        ("\u{00AB}event aevtoapp\u{00BB}", .scriptIndirection),
    ]

    @Test func everyAllowedScriptDetectsNothing() {
        for source in Self.allowedScripts {
            #expect(ScriptPolicy.detect(source: source).isEmpty, "\(source)")
        }
    }

    @Test func everyBlockedScriptIsDetectedWithItsCapability() {
        for entry in Self.blockedScripts {
            #expect(ScriptPolicy.detect(source: entry.source).contains(entry.capability), "\(entry.source)")
            #expect(ScriptPolicy.blocked(source: entry.source, named: []).contains(entry.capability))
        }
    }

    @Test func namingACapabilityUnblocksOnlyThatCapability() {
        let source = "do shell script \"ls\"\ntell application \"System Events\" to keystroke \"x\""
        #expect(ScriptPolicy.blocked(source: source, named: []) == [.shellScript, .systemEventsKeystroke])
        #expect(ScriptPolicy.blocked(source: source, named: [.shellScript]) == [.systemEventsKeystroke])
        #expect(ScriptPolicy.blocked(source: source, named: [.shellScript, .systemEventsKeystroke]).isEmpty)
    }

    @Test func targetApplicationsAreReadFromTellBlocksByNameAndByBundleID() {
        let source = "tell application \"Notes\" to activate\ntell application id \"com.apple.Music\" to playpause\ntell application \"Notes\" to activate"
        #expect(ScriptPolicy.targetApplications(in: source) == [.named("Notes"), .bundleID("com.apple.Music")])
    }

    @Test func theHashIsSHA256OfTheExactSourceAndChangesWithAnyByte() {
        #expect(ScriptHash.sha256Hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(ScriptHash.sha256Hex("return 1") != ScriptHash.sha256Hex("return 1 "))
    }

    // MARK: Review request

    @Test func aReviewRequestCarriesSummarySourceHashFlagsAndTheCannotUndoTag() {
        let source = "do shell script \"ls\""
        let request = ScriptReviewRequest(summary: "Lists files", source: source, namedCapabilities: [.shellScript])
        #expect(request.source == source)
        #expect(request.scriptHash == ScriptHash.sha256Hex(source))
        #expect(request.detectedCapabilities == [.shellScript])
        #expect(request.blockedCapabilities.isEmpty)
        #expect(request.cannotUndo)
        #expect(request.plainWordsSummary.contains("Lists files"))
        #expect(request.plainWordsSummary.contains(ScriptCapability.shellScript.plainWords), "the card names what the script can do")
    }

    @Test func anUnnamedCapabilityIsFlaggedBlockedOnTheRequest() {
        let request = ScriptReviewRequest(summary: "Tidy", source: "run script \"x\"", namedCapabilities: [])
        #expect(request.blockedCapabilities == [.scriptIndirection])
    }

    // MARK: Approval token

    private func authority(now: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 1_000) }) -> ScriptApprovalAuthority {
        ScriptApprovalAuthority(timeToLive: 120, now: now)
    }

    @Test func aTokenIssuedForTheExactScriptRedeemsOnce() throws {
        let source = "tell application \"Notes\" to activate"
        let authority = authority()
        let token = try authority.mintAfterUserAllowed(for: ScriptReviewRequest(summary: "Open Notes", source: source, targetBundleIDs: ["com.apple.Notes"]))
        #expect(token.scriptHash == ScriptHash.sha256Hex(source))
        #expect(try authority.redeem(token, source: source).isEmpty)
        #expect(throws: ScriptApprovalError.alreadyUsed) { try authority.redeem(token, source: source) }
    }

    @Test func noTokenRefuses() {
        #expect(throws: ScriptApprovalError.missingToken) { try authority().redeem(nil, source: "return 1") }
    }

    @Test func aTokenForADifferentHashRefuses() throws {
        let authority = authority()
        let token = try authority.mintAfterUserAllowed(for: ScriptReviewRequest(summary: "A", source: "return 1"))
        #expect(throws: ScriptApprovalError.notIssuedForThisScript) { try authority.redeem(token, source: "return 2") }
    }

    @Test func aTamperedTokenRefusesEvenWithTheRightHash() throws {
        let authority = authority()
        let source = "do shell script \"ls\""
        let unnamed = try authority.mintAfterUserAllowed(for: ScriptReviewRequest(summary: "B", source: "return 1"))
        // Forge: keep the signature of a harmless token but claim the shell capability was named.
        let forged = ScriptApprovalToken(
            scriptHash: ScriptHash.sha256Hex(source), namedCapabilities: [.shellScript],
            nonce: unnamed.nonce, expiresAt: unnamed.expiresAt, signature: unnamed.signature
        )
        #expect(throws: ScriptApprovalError.badSignature) { try authority.redeem(forged, source: source) }
    }

    @Test func aTokenFromAnotherAuthorityRefuses() throws {
        let token = try authority().mintAfterUserAllowed(for: ScriptReviewRequest(summary: "A", source: "return 1"))
        #expect(throws: ScriptApprovalError.badSignature) { try authority().redeem(token, source: "return 1") }
    }

    @Test func anExpiredTokenRefuses() throws {
        let box = LockedDate(Date(timeIntervalSince1970: 1_000))
        let authority = ScriptApprovalAuthority(timeToLive: 120, now: { box.value })
        let token = try authority.mintAfterUserAllowed(for: ScriptReviewRequest(summary: "A", source: "return 1"))
        box.value = Date(timeIntervalSince1970: 1_000 + 121)
        #expect(throws: ScriptApprovalError.expired) { try authority.redeem(token, source: "return 1") }
    }

    @Test func theAuthorityWillNotIssueATokenWhileACapabilityIsBlocked() {
        let request = ScriptReviewRequest(summary: "Sneaky", source: "do shell script \"ls\"", namedCapabilities: [])
        #expect(throws: ScriptApprovalError.blockedCapabilities([.shellScript])) { try authority().mintAfterUserAllowed(for: request) }
    }

    @Test func aNamedCapabilityTravelsInTheTokenSoTheRunnerCanRecheck() throws {
        let source = "do shell script \"ls\""
        let authority = authority()
        let token = try authority.mintAfterUserAllowed(for: ScriptReviewRequest(summary: "List", source: source, namedCapabilities: [.shellScript]))
        #expect(try authority.redeem(token, source: source) == [.shellScript])
    }
}

private final class LockedDate: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Date
    init(_ date: Date) { stored = date }
    var value: Date {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

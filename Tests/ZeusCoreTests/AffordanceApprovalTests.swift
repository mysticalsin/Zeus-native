#if canImport(CryptoKit)
import CryptoKit
import Foundation
import Testing
import ZeusCore

/// Review finding 5: a plan that needs review runs only with a token over its digest and target process,
/// that expires after 120 seconds and works once.
@Suite("Affordance approval token")
struct AffordanceApprovalTests {
    static let risk = AffordanceRisk(riskClass: .edit, reasons: ["types text"], cannotUndo: false)

    static func plan(text: String = "hello", pid: Int32? = 77) -> AffordancePlan {
        AffordancePlan(
            target: AffordanceTarget(bundleID: "com.example.notes", pid: pid), intentName: "Type",
            steps: [AffordanceStep(tier: .postToPid, action: .postToPid(pid: 77, chord: nil, text: text), risk: risk)]
        )
    }

    final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var date = Date(timeIntervalSince1970: 5_000)
        var value: Date { lock.lock(); defer { lock.unlock() }; return date }
        func advance(_ seconds: TimeInterval) { lock.lock(); date = date.addingTimeInterval(seconds); lock.unlock() }
    }

    @Test func aTokenForTheExactPlanAndProcessRedeemsOnce() throws {
        let authority = AffordanceApprovalAuthority()
        let plan = Self.plan()
        let token = authority.mintAfterUserAllowed(for: plan)
        #expect(token.planDigest == plan.digest)
        #expect(!token.planDigest.isEmpty)
        #expect(token.targetPID == 77)
        try authority.redeem(token, for: plan)
        #expect(throws: AffordanceApprovalError.alreadyUsed) { try authority.redeem(token, for: plan) }
    }

    @Test func noTokenIsRefused() {
        #expect(throws: AffordanceApprovalError.missingToken) { try AffordanceApprovalAuthority().redeem(nil, for: Self.plan()) }
    }

    @Test func aTokenForADifferentPlanIsRefused() {
        let authority = AffordanceApprovalAuthority()
        let token = authority.mintAfterUserAllowed(for: Self.plan(text: "hello"))
        #expect(throws: AffordanceApprovalError.notIssuedForThisPlan) { try authority.redeem(token, for: Self.plan(text: "hello!")) }
    }

    @Test func aTokenForTheSameStepsOnAnotherProcessIsRefused() {
        let authority = AffordanceApprovalAuthority()
        let token = authority.mintAfterUserAllowed(for: Self.plan(pid: 77))
        #expect(throws: AffordanceApprovalError.wrongTarget) { try authority.redeem(token, for: Self.plan(pid: 78)) }
        #expect(throws: AffordanceApprovalError.wrongTarget) { try authority.redeem(token, for: Self.plan(pid: nil)) }
    }

    @Test func anExpiredTokenIsRefusedAfterOneHundredTwentySeconds() throws {
        let clock = Clock()
        let authority = AffordanceApprovalAuthority(now: { clock.value })
        let plan = Self.plan()
        let token = authority.mintAfterUserAllowed(for: plan)
        clock.advance(119)
        let fresh = authority.mintAfterUserAllowed(for: plan)
        try authority.redeem(fresh, for: plan)
        clock.advance(2)
        #expect(throws: AffordanceApprovalError.expired) { try authority.redeem(token, for: plan) }
    }

    @Test func aTamperedTokenAndATokenFromAnotherAuthorityAreRefused() {
        let authority = AffordanceApprovalAuthority()
        let plan = Self.plan()
        let token = authority.mintAfterUserAllowed(for: plan)
        let moved = AffordanceApprovalToken(planDigest: token.planDigest, targetPID: 99, nonce: token.nonce, expiresAt: token.expiresAt, signature: token.signature)
        #expect(throws: AffordanceApprovalError.badSignature) { try authority.redeem(moved, for: plan) }
        let longer = AffordanceApprovalToken(planDigest: token.planDigest, targetPID: 77, nonce: token.nonce, expiresAt: token.expiresAt.addingTimeInterval(3_600), signature: token.signature)
        #expect(throws: AffordanceApprovalError.badSignature) { try authority.redeem(longer, for: plan) }
        #expect(throws: AffordanceApprovalError.badSignature) { try AffordanceApprovalAuthority().redeem(token, for: plan) }
    }

    @Test func theDigestChangesWithEveryPartOfEveryKindOfStep() {
        let target = AffordanceTarget(bundleID: "a", pid: 1)
        func digest(_ action: AffordanceAction, tier: AffordanceTier = .postToPid) -> String {
            AffordancePlan(target: target, intentName: "x", steps: [AffordanceStep(tier: tier, action: action, risk: Self.risk)]).digest
        }
        let variants: [AffordanceAction] = [
            .postToPid(pid: 1, chord: nil, text: "a"), .postToPid(pid: 1, chord: nil, text: "b"), .postToPid(pid: 1, chord: "cmd+a", text: "a"),
            .postToPid(pid: 2, chord: nil, text: "a"),
            .openURL("https://example.com/a"), .openURL("https://example.com/a?x=1"),
            .runShortcut(name: "A"), .runShortcut(name: "B"),
            .appleEvent(AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "a", "body": "b"])),
            .appleEvent(AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "a", "body": "c"])),
            .menuCommand(path: ["File", "Save"], itemID: "x", lazyUnindexed: false, indexedEnabled: true),
            .menuCommand(path: ["File", "Save As"], itemID: "x", lazyUnindexed: false, indexedEnabled: true),
            .axAction(elementID: "e", action: "AXPress", value: nil), .axAction(elementID: "e", action: "AXSetValue", value: "v"),
            .keyShortcut(chord: "cmd+s", pathHint: []), .keyShortcut(chord: "cmd+w", pathHint: []),
            .fileOperation(.trash(path: "/tmp/a")), .fileOperation(.trash(path: "/tmp/b")), .fileOperation(.move(from: "/a", to: "/b")),
            .hid(description: "click (1,1)"), .hid(description: "click (2,2)"),
        ]
        let digests = variants.map { digest($0) }
        #expect(Set(digests).count == variants.count, "every variant must hash differently")
        #expect(digest(variants[0]) == digest(variants[0]), "the digest is stable")
        let joined = AffordancePlan(target: target, intentName: "x", steps: [
            AffordanceStep(tier: .postToPid, action: .postToPid(pid: 1, chord: nil, text: "ab"), risk: Self.risk),
        ])
        let split = AffordancePlan(target: target, intentName: "x", steps: [
            AffordanceStep(tier: .postToPid, action: .postToPid(pid: 1, chord: nil, text: "a"), risk: Self.risk),
            AffordanceStep(tier: .postToPid, action: .postToPid(pid: 1, chord: nil, text: "b"), risk: Self.risk),
        ])
        #expect(joined.digest != split.digest)
    }

    @Test func theReviewLinesCarryEveryByteOfTheTextWithNoTruncation() {
        let long = String(repeating: "remove everything in the home folder; ", count: 60)
        let lines = Self.plan(text: long).reviewLines.joined(separator: "\n")
        #expect(lines.contains(long))
        let url = AffordancePlan(
            target: AffordanceTarget(bundleID: "a", pid: 1), intentName: "x",
            steps: [AffordanceStep(tier: .urlScheme, action: .openURL("https://example.com/?q=secret-data"), risk: Self.risk)]
        )
        #expect(url.reviewLines.joined(separator: "\n").contains("https://example.com/?q=secret-data"))
    }
}
#endif

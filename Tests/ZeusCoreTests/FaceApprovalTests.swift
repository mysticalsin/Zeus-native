import Foundation
import Testing
@testable import ZeusCore

@Suite struct FaceApprovalTests {
    private struct StubError: Error {}

    @Test func lowLightFarNearOccludedNoCameraDeniedAndTimeoutEachHaveASentenceAndATouchIDFallback() {
        let conditions = ApprovalBiometricGate.Condition.allCases
        #expect(conditions.count == 8)
        let spoken = conditions.map { ApprovalBiometricGate.sentence($0) }
        #expect(Set(spoken.map(\.message)).count == 8)
        #expect(spoken.allSatisfy { $0.offersTouchID })
        #expect(ApprovalBiometricGate.sentence(.noFaceID).message == "This Mac has no Face ID.")
    }

    @Test func lockoutAfterNFailuresCannotApprove() {
        var gate = ApprovalBiometricGate(enabled: true, failures: 0, killSwitch: true)
        for _ in 0..<ApprovalBiometricGate.lockAfterFailures {
            let decision = gate.receive(reply: .failed, cardID: "card", at: 10)
            #expect(!decision.approves)
        }
        #expect(gate.locked)
        let matched = gate.receive(reply: .matched, cardID: "card", at: 11)
        let face = gate.receiveFace(condition: .lowLight, cardID: "card", at: 12)
        let fallback = gate.receive(reply: .matched, cardID: "card", at: 13)
        #expect(matched.result == .locked)
        #expect(face.result == .locked)
        #expect(fallback.result == .locked)
        #expect(!matched.approves && !face.approves && !fallback.approves)
        #expect(!matched.offersTouchID && !face.offersTouchID)
    }

    @Test func theAuditLineHasNoEmbeddingAndTheKillSwitchStopsTheCamera() {
        var gate = ApprovalBiometricGate(enabled: true, failures: 0, killSwitch: true)
        let failed = gate.receive(reply: .failed, cardID: "card", at: 10)
        #expect(failed.audit == "10 card refused")
        #expect(ApprovalBiometricGate.auditIsQuiet(failed.audit))
        #expect(!failed.audit.contains("."))
        #expect(!ApprovalBiometricGate.auditIsQuiet(failed.audit + " 0.25 1.5"))
        #expect(!ApprovalBiometricGate.auditIsQuiet("password"))
        #expect(!ApprovalBiometricGate.auditIsQuiet("embedding 1 2 3"))
        let stopped = gate.receiveFace(condition: .noCamera, cardID: "card", at: 10)
        #expect(!stopped.opensCamera)
        #expect(!stopped.approves)
        #expect(stopped.sentence?.contains("Face approval is off.") == true)
        var open = ApprovalBiometricGate(enabled: true, failures: 0, killSwitch: false)
        let unsigned = open.receiveFace(condition: .lowLight, cardID: "card", at: 10)
        #expect(!unsigned.opensCamera)
        #expect(!unsigned.approves)
        #expect(unsigned.offersTouchID)
    }

    @Test func enrolmentStoresNoImage() throws {
        let record = ApprovalEnrolmentRecord(poses: 4)
        let data = try JSONEncoder().encode(record)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object.keys.sorted() == ["poses"])
        let text = String(decoding: data, as: UTF8.self).lowercased()
        for word in ["image", "crop", "thumbnail", "png", "jpeg", "embedding", "password", "template"] {
            #expect(!text.contains(word))
        }
        #expect(ApprovalEnrolment.store(record) == .refused)
    }

    @Test func faceUnlockWithNetworkAndLLMStubbedToThrowDoesNotCallEither() {
        final class Flag: @unchecked Sendable { var entered = false }
        let networkFlag = Flag()
        let modelFlag = Flag()
        let run = ApprovalBiometricGate.runLocal {
            networkFlag.entered = true
            throw StubError()
        } model: {
            modelFlag.entered = true
            throw StubError()
        }
        #expect(!networkFlag.entered)
        #expect(!modelFlag.entered)
        #expect(!run.usedNetwork && !run.usedModel)
        #expect(run.enrolmentRefused)
        #expect(!run.faceApproved)
        #expect(run.touchIDApproved)
        #expect(!run.presenceUnlocksMac)
    }

    @Test func aLoginPasswordIsNeverStoredForAnApproval() {
        #expect(ApprovalBiometricGate.macOSHasFaceID == false)
        #expect(ApprovalBiometricGate.faceWeightsSignedOff == false)
        #expect(!ApprovalBiometricGate.acceptsLoginPassword("secret-value"))
        #expect(ApprovalBiometricGate.localAuthenticationPolicy == "deviceOwnerAuthenticationWithBiometricsOrWatch")
        #expect(ApprovalBiometricGate.localAuthenticationPolicy != ApprovalBiometricGate.devicePasswordPolicy)
        #expect(ApprovalBiometricGate.onboardingCopy.contains("no Face ID"))
        #expect(ApprovalBiometricGate.onboardingCopy.contains("login password"))
        for kind in ApprovalSecret.Kind.allCases {
            for home in ApprovalSecret.Home.allCases {
                #expect(!ApprovalSecret.mayStore(kind, in: home, plaintext: true))
                #expect(!ApprovalSecret.mayStore(kind, in: home, plaintext: false))
            }
        }
        #expect(!ApprovalBiometricGate.faceVectorApproves(distance: 0.01))
        #expect(!ApprovalBiometricGate.faceVectorApproves(distance: 0.99))
    }

    @Test func aLocalMatchClearsBothSurfacesAndAMissClearsNeither() {
        var matched = ApprovalBiometricGate(enabled: true, failures: 0, killSwitch: true)
        let allow = matched.receive(reply: .matched, cardID: "card", at: 4)
        #expect(allow.approves && allow.clearsCard && allow.clearsTerminal)
        #expect(allow.result == .allowed)
        #expect(allow.audit == "4 card allowed")
        var missed = ApprovalBiometricGate(enabled: true, failures: 0, killSwitch: true)
        let deny = missed.receive(reply: .failed, cardID: "card", at: 4)
        #expect(!deny.approves && !deny.clearsCard && !deny.clearsTerminal)
        let cancelled = missed.receive(reply: .cancelled, cardID: "card", at: 4)
        #expect(!cancelled.approves && !cancelled.clearsCard && !cancelled.clearsTerminal)
        #expect(missed.failures == 1)
    }

    @Test func theSettingOffApprovesWithoutStoringASecret() {
        var gate = ApprovalBiometricGate(enabled: false, failures: 4, killSwitch: true)
        let step = gate.beginAllow(cardID: "card", at: 1)
        #expect(step?.result == .notRequired)
        #expect(step?.approves == true)
        #expect(step?.opensCamera == false)
        #expect(gate.failures == 4)
        let audit = ApprovalBiometricAudit()
        audit.record("1 card allowed")
        audit.record("0.5 embedding")
        audit.record("")
        #expect(audit.snapshot() == ["1 card allowed"])
    }
}

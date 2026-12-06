import Foundation
import Testing
@testable import ZeusCore

@Suite("Face ID and Touch ID approval")
struct FaceTouchApprovalTests {
    private func machine(on kind: FaceTouchKind, at uptime: Double = 0) -> FaceTouchApprovalMachine {
        var machine = FaceTouchApprovalMachine()
        _ = machine.handle(.launch(enabled: true, reading: reading(kind), uptime: uptime))
        return machine
    }

    private func reading(_ kind: FaceTouchKind) -> FaceTouchReading {
        FaceTouchReading(availability: .available(kind))
    }

    private func ask(_ machine: inout FaceTouchApprovalMachine, _ id: String, kind: FaceTouchKind, at uptime: Double) -> Int {
        let effects = machine.handle(.ask(approvalID: id, reading: reading(kind), uptime: uptime))
        guard case .evaluate(let promptID, let reason) = effects.first else {
            Issue.record("Expected one evaluate effect")
            return -1
        }
        #expect(effects.count == 1)
        #expect(reason == FaceTouchApprovalMachine.promptReason)
        return promptID
    }

    @Test func faceIDAndTouchIDUseTheBiometricPolicy() {
        #expect(FaceTouchApprovalMachine.policy == "deviceOwnerAuthenticationWithBiometrics")
        #expect(FaceTouchApprovalMachine.settingID == "approval.faceTouch")
        #expect(FaceTouchApprovalMachine.importMayEnable == false)
        #expect(FaceTouchApprovalMachine().state == .off)
        let copy = [
            FaceTouchApprovalMachine.cardTitle,
            FaceTouchApprovalMachine.cardText,
            FaceTouchApprovalMachine.cardDetail,
            FaceTouchApprovalMachine.promptReason,
            FaceTouchApprovalMachine.confirms(nil),
            FaceTouchApprovalMachine.confirms(.faceID),
            FaceTouchApprovalMachine.confirms(.touchID),
        ].joined(separator: "\n")
        #expect(copy.contains("Face ID"))
        #expect(copy.contains("Touch ID"))
        #expect(copy.contains("login screen"))
        for banned in ["password", "secret", "keychain", "template", "embedding", "stored"] {
            #expect(!copy.lowercased().contains(banned))
        }
    }

    @Test func aFaceIDMatchApprovesOnlyThatApproval() {
        var gate = machine(on: .faceID)
        let prompt = ask(&gate, "approval-1", kind: .faceID, at: 2)
        #expect(gate.readout.word == "Asking")
        #expect(gate.readout.symbol == "faceid")
        _ = gate.handle(.answered(promptID: prompt, attempt: .success, uptime: 3))
        #expect(gate.readout.word == "Allowed")
        let outcome = gate.outcome(for: "approval-1")
        #expect(outcome.approves)
        #expect(outcome.clearsCard && outcome.clearsTerminal)
        #expect(FaceTouchClearance.after(taken: true) == FaceTouchClearance(card: true, terminal: true))
        #expect(gate.outcome(for: "approval-1").approves == false)
        #expect(gate.outcome(for: "approval-2").approves == false)
        #expect(gate.audits.last?.text == "3.0 allowed faceID")
    }

    @Test func aTouchIDMatchApprovesTheSameWay() {
        var gate = machine(on: .touchID)
        #expect(gate.readout.word == "Touch ID")
        #expect(gate.readout.accessibilityLabel == "Approval check: Touch ID")
        let prompt = ask(&gate, "approval-touch", kind: .touchID, at: 4)
        _ = gate.handle(.answered(promptID: prompt, attempt: .success, uptime: 5))
        let outcome = gate.outcome(for: "approval-touch")
        #expect(outcome.approves)
        #expect(outcome.clearsCard && outcome.clearsTerminal)
        #expect(outcome.sentence == "Touch ID confirms Allow.")
    }

    @Test func opticIDAndAMissingSensorDoNotApprove() {
        for availability: FaceTouchAvailability in [.notAvailable, .notEnrolled, .passcodeNotSet, .notInteractive] {
            var gate = FaceTouchApprovalMachine()
            let reading = FaceTouchReading(availability: availability)
            _ = gate.handle(.launch(enabled: true, reading: reading, uptime: 1))
            let effects = gate.handle(.ask(approvalID: "approval-1", reading: reading, uptime: 2))
            #expect(effects.isEmpty)
            let outcome = gate.outcome(for: "approval-1")
            #expect(outcome.approves == false)
            #expect(outcome.clearsCard == false && outcome.clearsTerminal == false)
            #expect(gate.readout.word == "Unavailable")
        }
        #expect(FaceTouchAttemptMap.availability(canEvaluate: true, sensor: .other, code: nil) == .notAvailable)
        #expect(FaceTouchAttemptMap.availability(canEvaluate: true, sensor: .none, code: nil) == .notAvailable)
        #expect(FaceTouchAttemptMap.availability(canEvaluate: true, sensor: .faceID, code: nil) == .available(.faceID))
        #expect(FaceTouchAttemptMap.availability(canEvaluate: true, sensor: .touchID, code: nil) == .available(.touchID))
    }

    @Test func aMissLeavesBothSidesWaiting() {
        var gate = machine(on: .faceID)
        let prompt = ask(&gate, "approval-1", kind: .faceID, at: 1)
        _ = gate.handle(.answered(promptID: prompt, attempt: .failed, uptime: 2))
        let outcome = gate.outcome(for: "approval-1")
        #expect(outcome.approves == false)
        #expect(outcome.clearsCard == false && outcome.clearsTerminal == false)
        #expect(outcome.sentence == "That did not match.")
        #expect(gate.failureCount == 1)
        #expect(FaceTouchClearance.after(taken: false) == FaceTouchClearance(card: false, terminal: false))
    }

    @Test func fiveFailuresLockAndALaterMatchCannotApprove() {
        var gate = machine(on: .touchID)
        for index in 1...FaceTouchApprovalMachine.lockoutAfter {
            let prompt = ask(&gate, "approval-\(index)", kind: .touchID, at: Double(index))
            _ = gate.handle(.answered(promptID: prompt, attempt: .failed, uptime: Double(index) + 0.5))
        }
        guard case .locked(let until, _) = gate.state else {
            Issue.record("Expected a lock")
            return
        }
        #expect(until == Double(FaceTouchApprovalMachine.lockoutAfter) + 0.5 + FaceTouchApprovalMachine.lockoutSeconds)
        let blocked = gate.handle(.ask(approvalID: "later", reading: reading(.touchID), uptime: until - 1))
        #expect(blocked.isEmpty)
        _ = gate.handle(.answered(promptID: 99, attempt: .success, uptime: until - 1))
        #expect(gate.outcome(for: "later").approves == false)
        _ = gate.handle(.switchOff)
        #expect(gate.state == .off)
        _ = gate.handle(.switchOn(reading: reading(.touchID), uptime: until - 1))
        guard case .locked = gate.state else {
            Issue.record("Turning the switch off does not clear the lock")
            return
        }
        _ = gate.handle(.switchOn(reading: reading(.faceID), uptime: until))
        #expect(gate.readout.word == "Face ID")
        let prompt = ask(&gate, "after-lock", kind: .faceID, at: until + 1)
        _ = gate.handle(.answered(promptID: prompt, attempt: .success, uptime: until + 2))
        #expect(gate.outcome(for: "after-lock").approves)
    }

    @Test func aCancelIsNotAMatch() {
        var gate = machine(on: .faceID)
        let cancel = ask(&gate, "approval-1", kind: .faceID, at: 1)
        _ = gate.handle(.answered(promptID: cancel, attempt: .userCancel, uptime: 2))
        #expect(gate.outcome(for: "approval-1").approves == false)
        #expect(gate.failureCount == 0)
        #expect(gate.notice == "Cancelled.")

        let fallback = ask(&gate, "approval-1", kind: .faceID, at: 3)
        _ = gate.handle(.answered(promptID: fallback, attempt: .userFallback, uptime: 4))
        #expect(gate.outcome(for: "approval-1").approves == false)
        #expect(gate.failureCount == 0)
        #expect(gate.notice == "Use Face ID or Touch ID for this approval.")

        let system = ask(&gate, "approval-1", kind: .faceID, at: 5)
        _ = gate.handle(.answered(promptID: system, attempt: .systemCancel, uptime: 6))
        #expect(gate.outcome(for: "approval-1").approves == false)
        #expect(gate.readout.word == "Face ID")
    }

    @Test func aLateAnswerCannotApproveANewerAsk() {
        var gate = machine(on: .touchID)
        let first = ask(&gate, "older", kind: .touchID, at: 1)
        _ = gate.handle(.answered(promptID: first, attempt: .systemCancel, uptime: 2))
        let second = ask(&gate, "newer", kind: .touchID, at: 3)
        _ = gate.handle(.answered(promptID: first, attempt: .success, uptime: 4))
        #expect(gate.outcome(for: "older").approves == false)
        #expect(gate.outcome(for: "newer").approves == false)
        _ = gate.handle(.answered(promptID: second, attempt: .success, uptime: 5))
        #expect(gate.outcome(for: "older").approves == false)
        #expect(gate.outcome(for: "newer").approves)
    }

    @Test func timeoutCannotAllowWhileTheCheckIsOn() {
        #expect(FaceTouchTimeout.resolved(checkOn: true, requested: "allow") == "deny")
        #expect(FaceTouchTimeout.resolved(checkOn: false, requested: "allow") == "allow")
        #expect(FaceTouchTimeout.resolved(checkOn: true, requested: "deny") == "deny")
        #expect(FaceTouchTimeout.resolved(checkOn: true, requested: "ask") == "ask")
        #expect(FaceTouchTimeout.resolved(checkOn: true, requested: "approve") == "deny")
    }

    @Test func faceUnlockWithNetworkAndLLMStubbedToThrowDoesNotCallEither() {
        struct Stub: Error {}
        var network = false
        var model = false
        let run = FaceTouchLocalSession.run(
            network: { network = true; throw Stub() },
            model: { model = true; throw Stub() })
        #expect(network == false)
        #expect(model == false)
        #expect(run.faceApproved)
        #expect(run.touchApproved)
        #expect(run.opticApproved == false)
    }

    @Test func reduceMotionKeepsTheStatusInPlace() {
        let still = FaceTouchMotion(reduceMotion: true)
        let moving = FaceTouchMotion(reduceMotion: false)
        #expect(still.statusScale == 1)
        #expect(moving.statusScale == 1)
        #expect(still.pressScale == 1)
        #expect(still.pressMilliseconds == 0)
        #expect(moving.pressScale == 0.98)
        #expect(moving.pressMilliseconds == 120)
    }

    @Test func theAuditLineIsTimeResultAndKind() {
        let line = FaceTouchAuditLine(uptime: 3, result: .allowed, kind: .faceID)
        #expect(line.text == "3.0 allowed faceID")
        #expect(line.text.split(separator: " ").count == 3)
        var gate = machine(on: .faceID)
        let prompt = ask(&gate, "approval-1", kind: .faceID, at: 8)
        _ = gate.handle(.answered(promptID: prompt, attempt: .success, uptime: 9))
        #expect(gate.audits.last?.text == "9.0 allowed faceID")
    }

    @Test func anEmptyApprovalIDDoesNotPrompt() {
        var gate = machine(on: .faceID)
        #expect(gate.handle(.ask(approvalID: "", reading: reading(.faceID), uptime: 1)).isEmpty)
        #expect(gate.readout.word == "Face ID")
    }

    @Test func aSecondAskWhilePromptingDoesNotStartAnotherPrompt() {
        var gate = machine(on: .touchID)
        let first = ask(&gate, "approval-1", kind: .touchID, at: 1)
        #expect(gate.handle(.ask(approvalID: "approval-2", reading: reading(.touchID), uptime: 2)).isEmpty)
        _ = gate.handle(.answered(promptID: first, attempt: .success, uptime: 3))
        #expect(gate.outcome(for: "approval-2").approves == false)
        #expect(gate.outcome(for: "approval-1").approves)
    }

    @Test func localAuthenticationCodesRefuseUnlessTheMatchIsClean() {
        #expect(FaceTouchAttemptMap.from(success: true, code: nil) == .success)
        #expect(FaceTouchAttemptMap.from(success: true, code: -1) == .failed)
        #expect(FaceTouchAttemptMap.from(success: false, code: nil) == .failed)
        #expect(FaceTouchAttemptMap.from(success: false, code: -2) == .userCancel)
        #expect(FaceTouchAttemptMap.from(success: false, code: -3) == .userFallback)
        #expect(FaceTouchAttemptMap.from(success: false, code: -4) == .systemCancel)
        #expect(FaceTouchAttemptMap.from(success: false, code: -9) == .systemCancel)
        #expect(FaceTouchAttemptMap.from(success: false, code: -8) == .lockout)
        #expect(FaceTouchAttemptMap.from(success: false, code: -7) == .notEnrolled)
        #expect(FaceTouchAttemptMap.from(success: false, code: -5) == .passcodeNotSet)
        #expect(FaceTouchAttemptMap.from(success: false, code: -1004) == .notInteractive)
        #expect(FaceTouchAttemptMap.from(success: false, code: -42) == .notAvailable)
        #expect(FaceTouchAttemptMap.availability(canEvaluate: false, sensor: .touchID, code: -7) == .notEnrolled)
        #expect(FaceTouchAttemptMap.availability(canEvaluate: false, sensor: .faceID, code: -8) == .systemLockout)
        #expect(FaceTouchAttemptMap.availability(canEvaluate: false, sensor: .none, code: -5) == .passcodeNotSet)
        #expect(FaceTouchAttemptMap.availability(canEvaluate: false, sensor: .none, code: -1004) == .notInteractive)
    }

    @Test func aSystemLockoutBlocksTheNextAsk() {
        var gate = machine(on: .faceID)
        let prompt = ask(&gate, "approval-1", kind: .faceID, at: 10)
        _ = gate.handle(.answered(promptID: prompt, attempt: .lockout, uptime: 11))
        #expect(gate.readout.word == "Locked")
        #expect(gate.handle(.ask(approvalID: "approval-2", reading: reading(.faceID), uptime: 12)).isEmpty)
        #expect(gate.outcome(for: "approval-2").approves == false)
        #expect(gate.notice == FaceTouchSentences.locked)
    }
}

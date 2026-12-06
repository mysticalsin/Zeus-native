import Foundation
import Testing
@testable import ZeusCore

@Suite("Biometric unlock")
struct BiometricUnlockTests {
    private func face() -> BiometricReading { BiometricReading(availability: .available(.faceID)) }
    private func touch() -> BiometricReading { BiometricReading(availability: .available(.touchID)) }

    private func turnedOn(_ reading: BiometricReading = BiometricReading(availability: .available(.faceID)),
                          at uptime: Double = 10) -> BiometricUnlockMachine {
        var machine = BiometricUnlockMachine()
        _ = machine.handle(.launch(storedOn: true, reading: reading, uptime: uptime))
        return machine
    }

    @Test func aMacLoginScreenIsNeverUnlocked() {
        #expect(BiometricUnlockMachine.unlocksMacLogin == false)
        #expect(BiometricUnlockMachine.keepsALoginSecret == false)
        #expect(BiometricUnlockMachine.opensCamera == false)
        #expect(BiometricUnlockMachine.importMayEnable == false)
        var machine = turnedOn()
        let effects = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 11))
        #expect(effects == [.evaluate(promptID: 1, reason: BiometricUnlockMachine.localizedReason)])
        _ = machine.handle(.answered(promptID: 1, attempt: .success, uptime: 12))
        if case .proved = machine.state {} else { Issue.record("expected a Zeus proof, not a login unlock") }
        #expect(machine.audits.allSatisfy { $0.result == .allowed || $0.result == .refused || $0.result == .locked })
    }

    @Test func thePolicyIsBiometricsOnly() {
        #expect(BiometricUnlockMachine.policy == "deviceOwnerAuthenticationWithBiometrics")
        #expect(BiometricUnlockMachine.policy != "deviceOwnerAuthentication")
        #expect(BiometricAttemptMap.from(success: true, code: nil) == .success)
        #expect(BiometricAttemptMap.from(success: true, code: -1) == .failed)
        #expect(BiometricAttemptMap.from(success: false, code: nil) == .failed)
        #expect(BiometricAttemptMap.from(success: false, code: 999) == .failed)
        #expect(BiometricAttemptMap.availability(canEvaluate: true, kind: .none, code: nil) == .notAvailable)
        #expect(BiometricAttemptMap.availability(canEvaluate: true, kind: .faceID, code: nil) == .available(.faceID))
        #expect(BiometricAttemptMap.availability(canEvaluate: false, kind: .touchID, code: -7) == .notEnrolled(.touchID))
    }

    @Test func offDoesNotPromptAndDoesNotApprove() {
        var machine = BiometricUnlockMachine()
        _ = machine.handle(.launch(storedOn: false, reading: face(), uptime: 1))
        let asked = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 2))
        let taken = machine.take("a")
        #expect(asked.isEmpty)
        #expect(machine.state == .off)
        #expect(taken == false)
        #expect(machine.audits.isEmpty)
        #expect(machine.readout.word == "Off")
    }

    @Test func faceIDSuccessAllowsOnlyThatApproval() {
        var machine = turnedOn()
        _ = machine.handle(.ask(approvalID: "approval-1", reading: face(), uptime: 11))
        _ = machine.handle(.answered(promptID: 1, attempt: .success, uptime: 12))
        let first = machine.take("approval-1")
        let second = machine.take("approval-1")
        let other = machine.take("approval-2")
        #expect(first)
        #expect(second == false)
        #expect(other == false)
        #expect(machine.readout.word == "Face ID")
    }

    @Test func touchIDAndOpticIDUseTheSameGate() {
        for kind in [BiometricKind.touchID, .opticID] {
            let reading = BiometricReading(availability: .available(kind))
            var machine = turnedOn(reading)
            let effects = machine.handle(.ask(approvalID: "a", reading: reading, uptime: 11))
            #expect(effects == [.evaluate(promptID: 1, reason: "Unlock Zeus")])
            _ = machine.handle(.answered(promptID: 1, attempt: .success, uptime: 12))
            let taken = machine.take("a")
            #expect(taken)
            #expect(machine.readout.word == kind.title)
        }
    }

    @Test func aCancelIsNotASuccess() {
        var machine = turnedOn()
        _ = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 11))
        _ = machine.handle(.answered(promptID: 1, attempt: .userCancel, uptime: 12))
        let taken = machine.take("a")
        #expect(taken == false)
        #expect(machine.failureCount == 0)
        #expect(machine.audits.last?.result == .refused)
    }

    @Test func eachRefusalHasItsOwnSentence() {
        let attempts: [BiometricAttempt] = [
            .failed, .userCancel, .userFallback, .systemCancel, .lockout,
            .notEnrolled, .notAvailable, .passcodeNotSet, .notInteractive,
        ]
        var sentences: [String] = []
        for attempt in attempts {
            let refusal = BiometricSentences.refusal(attempt)
            #expect(refusal.sentence.isEmpty == false)
            sentences.append(refusal.sentence)
            let again = attempt == .failed || attempt == .userCancel || attempt == .userFallback || attempt == .systemCancel
            #expect(refusal.offersAgain == again)
        }
        #expect(Set(sentences).count == attempts.count)
        #expect(BiometricSentences.refusal(.userFallback).sentence == "Zeus does not take the Mac password.")
        #expect(BiometricSentences.refusal(.notAvailable).sentence.contains("login screen stays with the system"))
    }

    @Test func lockoutAfterNFailuresCannotApprove() {
        var machine = turnedOn()
        for index in 1...BiometricUnlockMachine.lockoutAfter {
            let effects = machine.handle(.ask(approvalID: "a", reading: face(), uptime: Double(index)))
            #expect(effects.count == 1)
            if case .evaluate(let promptID, _) = effects[0] {
                _ = machine.handle(.answered(promptID: promptID, attempt: .failed, uptime: Double(index) + 0.5))
            }
        }
        #expect(machine.failureCount == BiometricUnlockMachine.lockoutAfter)
        if case .locked(let until, _) = machine.state {
            #expect(until == 0.5 + Double(BiometricUnlockMachine.lockoutAfter) + BiometricUnlockMachine.lockoutSeconds)
        } else {
            Issue.record("expected lockout")
        }
        let blocked = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 6))
        let taken = machine.take("a")
        #expect(blocked.isEmpty)
        #expect(taken == false)
        _ = machine.handle(.switchOff)
        _ = machine.handle(.switchOn(reading: face(), uptime: 7))
        let stillLocked = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 7))
        #expect(stillLocked.isEmpty)
        if case .locked = machine.state {} else { Issue.record("the switch does not clear a lockout") }
        _ = machine.handle(.switchOn(reading: face(), uptime: 5.5 + BiometricUnlockMachine.lockoutSeconds))
        let after = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 6 + BiometricUnlockMachine.lockoutSeconds))
        #expect(after.count == 1)
    }

    @Test func theAuditLineHasNoSecretAndTheSwitchStopsThePrompt() {
        var machine = turnedOn()
        _ = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 11))
        _ = machine.handle(.answered(promptID: 1, attempt: .success, uptime: 12))
        let line = machine.audits.last?.text ?? ""
        #expect(line == "12.0 allowed faceID")
        for secret in ["[", "png", "password", "template", "embedding", "CGEvent"] {
            #expect(!line.contains(secret))
        }
        _ = machine.handle(.switchOff)
        let asked = machine.handle(.ask(approvalID: "b", reading: face(), uptime: 13))
        let taken = machine.take("a")
        #expect(machine.state == .off)
        #expect(asked.isEmpty)
        #expect(taken == false)
    }

    @Test func faceUnlockWithNetworkAndLLMStubbedToThrowDoesNotCallEither() {
        final class Hits: @unchecked Sendable {
            var network = 0
            var llm = 0
        }
        let hits = Hits()
        let run = BiometricLocalSession.run(
            network: { hits.network += 1; throw CocoaError(.fileReadUnknown) },
            llm: { hits.llm += 1; throw CocoaError(.fileReadUnknown) })
        #expect(hits.network == 0)
        #expect(hits.llm == 0)
        #expect(run.allowedApprovalID == "approval-1")
        #expect(run.fallbackKind == .touchID)
        #expect(run.presenceKind == .faceID)
    }

    @Test func approvalSyncClearsBothSidesOnlyAfterAMatch() {
        var machine = turnedOn()
        let missed = BiometricApprovalSync.clear(cardWaiting: true, terminalWaiting: true, taken: machine.take("a"))
        #expect(missed == BiometricClearance(card: false, terminal: false))
        _ = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 11))
        _ = machine.handle(.answered(promptID: 1, attempt: .failed, uptime: 12))
        let refused = BiometricApprovalSync.clear(cardWaiting: true, terminalWaiting: true, taken: machine.take("a"))
        #expect(refused == BiometricClearance(card: false, terminal: false))
        _ = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 13))
        _ = machine.handle(.answered(promptID: 2, attempt: .success, uptime: 14))
        let taken = machine.take("a")
        let cleared = BiometricApprovalSync.clear(cardWaiting: true, terminalWaiting: true, taken: taken)
        #expect(cleared == BiometricClearance(card: true, terminal: true))
    }

    @Test func aSecondApprovalNeedsANewPrompt() {
        var machine = turnedOn()
        _ = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 11))
        _ = machine.handle(.answered(promptID: 1, attempt: .success, uptime: 12))
        let first = machine.take("a")
        #expect(first)
        let next = machine.handle(.ask(approvalID: "b", reading: face(), uptime: 13))
        #expect(next == [.evaluate(promptID: 2, reason: "Unlock Zeus")])
        _ = machine.handle(.answered(promptID: 1, attempt: .success, uptime: 14))
        let stale = machine.take("b")
        #expect(stale == false)
        _ = machine.handle(.answered(promptID: 2, attempt: .success, uptime: 15))
        let second = machine.take("b")
        #expect(second)
    }

    @Test func anEmptyApprovalIDCannotBeProved() {
        var machine = turnedOn()
        let blank = machine.handle(.ask(approvalID: "", reading: face(), uptime: 11))
        let unnamed = machine.handle(.ask(approvalID: " ", reading: BiometricReading(availability: .available(.none)), uptime: 12))
        let taken = machine.take("")
        #expect(blank.isEmpty)
        #expect(unnamed.isEmpty)
        #expect(taken == false)
    }

    @Test func theReadoutNamesTheKindAndSaysTheLoginStaysWithTheSystem() {
        #expect(BiometricUnlockReadout.detail.contains("Face ID"))
        #expect(BiometricUnlockReadout.detail.contains("Zeus cannot unlock the Mac login screen."))
        var machine = BiometricUnlockMachine()
        #expect(machine.readout.accessibilityLabel == "Biometric unlock status: Off")
        machine = turnedOn(touch())
        #expect(machine.readout.word == "Touch ID")
        #expect(machine.readout.symbol == "touchid")
        #expect(machine.readout.accessibilityLabel == "Biometric unlock status: Touch ID")
        _ = machine.handle(.ask(approvalID: "a", reading: touch(), uptime: 11))
        #expect(machine.readout.word == "Asking")
    }

    @Test func aSystemLockoutLocksWithoutAnotherPrompt() {
        var machine = turnedOn()
        _ = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 3))
        _ = machine.handle(.answered(promptID: 1, attempt: .lockout, uptime: 4))
        let blocked = machine.handle(.ask(approvalID: "a", reading: face(), uptime: 5))
        #expect(blocked.isEmpty)
        #expect(machine.audits.last?.result == .locked)
        #expect(machine.readout.word == "Locked")
    }
}

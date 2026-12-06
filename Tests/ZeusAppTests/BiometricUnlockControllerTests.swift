import Foundation
import Testing
import ZeusCore
@testable import Zeus

private final class ScriptedBiometrics: BiometricEvaluating, @unchecked Sendable {
    var readingValue: BiometricReading
    var script: [BiometricAttempt]
    private(set) var reasons: [String] = []
    private let lock = NSLock()

    init(kind: BiometricKind, script: [BiometricAttempt] = []) {
        readingValue = BiometricReading(availability: .available(kind))
        self.script = script
    }

    func reading() -> BiometricReading {
        lock.lock(); defer { lock.unlock() }
        return readingValue
    }

    func evaluate(reason: String) -> BiometricAttempt {
        lock.lock(); defer { lock.unlock() }
        reasons.append(reason)
        guard !script.isEmpty else { return .notInteractive }
        return script.removeFirst()
    }
}

@MainActor
@Suite("Biometric unlock controller")
struct BiometricUnlockControllerTests {
    @Test func aSuccessfulFaceIDAttemptAllowsThatApprovalOnce() async {
        let evaluator = ScriptedBiometrics(kind: .faceID, script: [.success])
        let controller = BiometricUnlockController(evaluator: evaluator, uptime: { 20 })
        controller.launch(storedOn: true)
        await controller.ask("approval-1")
        #expect(evaluator.reasons == ["Unlock Zeus"])
        #expect(controller.take("approval-1"))
        #expect(controller.take("approval-1") == false)
        #expect(controller.readout.word == "Face ID")
    }

    @Test func offDoesNotEvaluate() async {
        let evaluator = ScriptedBiometrics(kind: .touchID, script: [.success])
        let controller = BiometricUnlockController(evaluator: evaluator, uptime: { 4 })
        controller.launch(storedOn: false)
        await controller.ask("approval-1")
        #expect(evaluator.reasons.isEmpty)
        #expect(controller.take("approval-1") == false)
        #expect(controller.readout.word == "Off")
    }

    @Test func fiveFailuresLockAndALaterAskDoesNotPrompt() async {
        let evaluator = ScriptedBiometrics(kind: .opticID, script: Array(repeating: .failed, count: 6))
        let clock = LockedClock(20)
        let controller = BiometricUnlockController(evaluator: evaluator, uptime: { clock.now })
        controller.launch(storedOn: true)
        for _ in 0..<5 {
            clock.now += 1
            await controller.ask("approval-1")
        }
        #expect(controller.readout.word == "Locked")
        let prompts = evaluator.reasons.count
        clock.now += 1
        await controller.ask("approval-1")
        #expect(evaluator.reasons.count == prompts)
        #expect(controller.take("approval-1") == false)
    }

    @Test func aMainActorCallDoesNotPresentBiometry() {
        // A call off the main thread would reach the system prompt. Stop before that.
        guard Thread.isMainThread else {
            Issue.record("refused to call biometry off the main thread")
            return
        }
        #expect(LocalAuthenticationUnlock().evaluate(reason: BiometricUnlockMachine.localizedReason) == .notInteractive)
    }
}

private final class LockedClock: @unchecked Sendable {
    var now: Double
    init(_ now: Double) { self.now = now }
}

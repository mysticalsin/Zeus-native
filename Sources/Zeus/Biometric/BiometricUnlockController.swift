import Foundation
import Observation
import ZeusCore

/// Holds one biometric machine and asks the evaluator only when the machine says to.
/// A late answer for an older prompt cannot approve a newer one.
@MainActor
@Observable
final class BiometricUnlockController {
    private(set) var machine = BiometricUnlockMachine()
    @ObservationIgnored private let evaluator: any BiometricEvaluating
    @ObservationIgnored private let uptime: @Sendable () -> Double
    @ObservationIgnored private var launched = false

    init(evaluator: any BiometricEvaluating, uptime: @escaping @Sendable () -> Double) {
        self.evaluator = evaluator
        self.uptime = uptime
    }

    var readout: BiometricUnlockReadout { machine.readout }

    func launch(storedOn: Bool) {
        guard !launched else {
            setEnabled(storedOn)
            return
        }
        launched = true
        // Off does not ask LocalAuthentication. The first read happens when the switch is turned on.
        let reading = storedOn ? evaluator.reading() : BiometricReading(availability: .notAvailable)
        apply(.launch(storedOn: storedOn, reading: reading, uptime: uptime()))
    }

    func setEnabled(_ on: Bool) {
        if !launched {
            launch(storedOn: on)
            return
        }
        if on {
            apply(.switchOn(reading: evaluator.reading(), uptime: uptime()))
        } else {
            apply(.switchOff)
        }
    }

    func stop() { setEnabled(false) }

    func ask(_ approvalID: String) async {
        if case .off = machine.state { return }
        let effects = apply(.ask(approvalID: approvalID, reading: evaluator.reading(), uptime: uptime()))
        guard case .evaluate(let promptID, let reason) = effects.first else { return }
        let evaluator = self.evaluator
        let attempt = await Task.detached(priority: .userInitiated) {
            evaluator.evaluate(reason: reason)
        }.value
        apply(.answered(promptID: promptID, attempt: attempt, uptime: uptime()))
    }

    func take(_ approvalID: String) -> Bool {
        var copy = machine
        let taken = copy.take(approvalID)
        machine = copy
        return taken
    }

    @discardableResult
    private func apply(_ event: BiometricUnlockMachine.Event) -> [BiometricUnlockMachine.Effect] {
        var copy = machine
        let effects = copy.handle(event)
        machine = copy
        return effects
    }
}

@MainActor
enum BiometricUnlockService {
    static let shared = BiometricUnlockController(
        evaluator: LocalAuthenticationUnlock(),
        uptime: { ProcessInfo.processInfo.systemUptime })
}

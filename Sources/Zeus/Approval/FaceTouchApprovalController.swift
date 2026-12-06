import Foundation
import Observation
import ZeusCore

/// Holds one approval machine and asks LocalAuthentication only when the machine says to.
/// A late answer for an older prompt cannot approve a newer one, because the machine drops it.
@MainActor
@Observable
final class FaceTouchApprovalController {
    private(set) var machine = FaceTouchApprovalMachine()
    @ObservationIgnored private let uptime: @Sendable () -> Double
    @ObservationIgnored private var launched = false

    init(uptime: @escaping @Sendable () -> Double) {
        self.uptime = uptime
    }

    var readout: FaceTouchReadout { machine.readout }

    func launch(enabled: Bool) {
        guard !launched else {
            setEnabled(enabled)
            return
        }
        launched = true
        let reading = enabled ? FaceTouchSystemPrompt.reading() : FaceTouchReading(availability: .notAvailable)
        apply(.launch(enabled: enabled, reading: reading, uptime: uptime()))
    }

    func setEnabled(_ on: Bool) {
        if !launched {
            launch(enabled: on)
            return
        }
        if on {
            apply(.switchOn(reading: FaceTouchSystemPrompt.reading(), uptime: uptime()))
        } else {
            FaceTouchSystemPrompt.invalidate()
            apply(.switchOff)
        }
    }

    /// The line an approval card shows before Allow is pressed.
    func standbyNote() -> String {
        if case .off = machine.state { return FaceTouchApprovalMachine.confirms(nil) }
        return machine.notice.isEmpty ? FaceTouchApprovalMachine.confirms(nil) : machine.notice
    }

    func confirm(_ approvalID: String) async -> FaceTouchOutcome {
        if !launched { launch(enabled: true) }
        if case .off = machine.state { setEnabled(true) }
        let reading = FaceTouchSystemPrompt.reading()
        let effects = apply(.ask(approvalID: approvalID, reading: reading, uptime: uptime()))
        guard case .evaluate(let promptID, let reason) = effects.first else {
            return machine.outcome(for: approvalID)
        }
        let attempt = await FaceTouchSystemPrompt.evaluate(reason: reason)
        apply(.answered(promptID: promptID, attempt: attempt, uptime: uptime()))
        return machine.outcome(for: approvalID)
    }

    @discardableResult
    private func apply(_ event: FaceTouchApprovalMachine.Event) -> [FaceTouchApprovalMachine.Effect] {
        var copy = machine
        let effects = copy.handle(event)
        machine = copy
        return effects
    }
}

@MainActor
enum FaceTouchApprovalService {
    static let shared = FaceTouchApprovalController(uptime: { ProcessInfo.processInfo.systemUptime })
}

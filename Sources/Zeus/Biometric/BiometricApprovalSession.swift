import Foundation
import Observation
import ZeusCore

/// One lock for the whole session. The settings switch and the approval card share it.
/// Turning the switch off does not clear the lock.
@MainActor
@Observable
final class BiometricApprovalSession {
    static let shared = BiometricApprovalSession()
    private(set) var gate = BiometricApprovalGate()

    func userChose(_ verdict: BiometricVerdict, approvalID: String, enabled: Bool, now: Date = Date()) -> BiometricApprovalGate.Step {
        var next = gate
        let step = next.userChose(verdict, approvalID: approvalID, enabled: enabled, sensor: LocalAuthenticationApproval.sensor(), now: now)
        gate = next
        if case .clearBoth = step { LocalAuthenticationApproval.cancel() }
        return step
    }

    func deadline(_ verdict: BiometricVerdict, approvalID: String, enabled: Bool, now: Date = Date()) -> BiometricApprovalGate.Step {
        var next = gate
        let step = next.deadline(verdict, approvalID: approvalID, enabled: enabled, now: now)
        gate = next
        LocalAuthenticationApproval.cancel()
        return step
    }

    func receive(_ reading: BiometricReading, approvalID: String, now: Date = Date()) -> BiometricApprovalGate.Step {
        var next = gate
        let step = next.receive(reading, approvalID: approvalID, now: now)
        gate = next
        return step
    }

    func setEnabled(_ on: Bool) {
        var next = gate
        next.setEnabled(on)
        gate = next
        if !on { LocalAuthenticationApproval.cancel() }
    }
}

enum BiometricApprovalBridge {
    static func core(_ verdict: HookDecision.Verdict) -> BiometricVerdict {
        switch verdict {
        case .allow: .allow
        case .deny: .deny
        case .ask: .ask
        }
    }

    static func hook(_ verdict: BiometricVerdict) -> HookDecision.Verdict {
        switch verdict {
        case .allow: .allow
        case .deny: .deny
        case .ask: .ask
        }
    }
}

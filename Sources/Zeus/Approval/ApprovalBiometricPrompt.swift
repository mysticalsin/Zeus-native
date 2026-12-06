import Foundation
import LocalAuthentication
import ZeusCore

/// Asks macOS for Touch ID or Apple Watch. The policy does not accept the login password,
/// and this type writes no secret of its own.
enum ApprovalBiometricPrompt {
    private final class Current: @unchecked Sendable {
        let lock = NSLock()
        var context: LAContext?
    }

    private static let current = Current()

    static func invalidate() {
        current.lock.lock()
        let context = current.context
        current.context = nil
        current.lock.unlock()
        context?.invalidate()
    }

    static func reply() async -> ApprovalBiometricGate.Reply {
        let context = LAContext()
        current.lock.lock()
        current.context = context
        current.lock.unlock()
        let policy = LAPolicy.deviceOwnerAuthenticationWithBiometricsOrWatch
        var error: NSError?
        guard context.canEvaluatePolicy(policy, error: &error) else {
            clear(context)
            return .unavailable
        }
        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(policy, localizedReason: ApprovalBiometricGate.promptReason) { ok, evalError in
                clear(context)
                continuation.resume(returning: map(ok: ok, error: evalError))
            }
        }
    }

    private static func clear(_ context: LAContext) {
        current.lock.lock()
        if current.context === context { current.context = nil }
        current.lock.unlock()
    }

    private static func map(ok: Bool, error: Error?) -> ApprovalBiometricGate.Reply {
        if ok { return .matched }
        switch (error as? LAError)?.code {
        case .userCancel, .appCancel, .systemCancel: return .cancelled
        case .biometryLockout: return .lockedBySystem
        case .authenticationFailed: return .failed
        default: return .unavailable
        }
    }
}

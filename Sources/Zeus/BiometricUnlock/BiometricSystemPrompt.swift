import LocalAuthentication

/// The system Touch ID or Apple Watch sheet. Zeus receives yes, no, or unavailable.
/// It never receives a secret and it never unlocks the login screen.
enum BiometricSystemPrompt {
    nonisolated static func confirm() async -> BiometricUnlock.PromptOutcome {
        let context = LAContext()
        context.localizedCancelTitle = BiometricUnlock.Copy.cancel
        let policy = LAPolicy.deviceOwnerAuthenticationWithBiometricsOrWatch
        var error: NSError?
        guard context.canEvaluatePolicy(policy, error: &error) else {
            if let code = error.flatMap({ LAError.Code(rawValue: $0.code) }), code == .biometryLockout {
                return .locked
            }
            return .unavailable
        }
        do {
            let ok = try await context.evaluatePolicy(policy, localizedReason: BiometricUnlock.Copy.systemReason)
            return ok ? .approved : .refused
        } catch let failure as LAError {
            switch failure.code {
            case .userCancel, .appCancel, .systemCancel, .userFallback:
                return .cancelled
            case .biometryLockout:
                return .locked
            default:
                return .refused
            }
        } catch {
            return .refused
        }
    }
}

import Foundation
import LocalAuthentication
import ZeusCore

/// The only LocalAuthentication call site. A new `LAContext` is made for each read and each
/// prompt. The policy is `deviceOwnerAuthenticationWithBiometrics`. The Mac password button is
/// hidden. A call on the main thread returns without presenting anything, so a stuck main actor
/// cannot wait on the system dialog.
struct LocalAuthenticationUnlock: BiometricEvaluating {
    func reading() -> BiometricReading {
        let context = LAContext()
        var error: NSError?
        let can = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        let kind = BiometricKind(biometryType: context.biometryType)
        let code = (error as? LAError)?.code.rawValue ?? error?.code
        return BiometricReading(availability: BiometricAttemptMap.availability(canEvaluate: can, kind: kind, code: can ? nil : code))
    }

    func evaluate(reason: String) -> BiometricAttempt {
        guard !Thread.isMainThread else { return .notInteractive }
        let context = LAContext()
        context.localizedFallbackTitle = ""
        let box = AttemptBox()
        let wait = DispatchSemaphore(value: 0)
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, error in
            let code = (error as? LAError)?.code.rawValue
            box.attempt = BiometricAttemptMap.from(success: success, code: success ? nil : code)
            wait.signal()
        }
        wait.wait()
        return box.attempt
    }
}

private extension BiometricKind {
    init(biometryType: LABiometryType) {
        switch biometryType {
        case .faceID: self = .faceID
        case .touchID: self = .touchID
        case .opticID: self = .opticID
        case .none: self = .none
        @unknown default: self = .none
        }
    }
}

private final class AttemptBox: @unchecked Sendable {
    var attempt = BiometricAttempt.notInteractive
}

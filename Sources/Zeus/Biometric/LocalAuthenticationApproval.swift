import Foundation
import LocalAuthentication
import ZeusCore

/// The only LocalAuthentication calls in Zeus. The system sheet confirms one approval.
/// This file does not read a password, and it does not store a fingerprint, a face, or a template.
/// `evaluate` presents the sheet, including when the caller is the main actor. It does not return early for that.
@MainActor
enum LocalAuthenticationApproval {
    private static var current: LAContext?
    private static let policy: LAPolicy = .deviceOwnerAuthenticationWithBiometricsOrWatch

    static func sensor() -> BiometricSensor {
        let context = LAContext()
        var error: NSError?
        let can = context.canEvaluatePolicy(policy, error: &error)
        return sensor(of: context.biometryType, canEvaluate: can)
    }

    static func cancel() {
        current?.invalidate()
        current = nil
    }

    static func evaluate(reason: String) async -> BiometricReading {
        cancel()
        let context = LAContext()
        current = context
        context.localizedCancelTitle = "Cancel"
        context.localizedFallbackTitle = ""
        var probe: NSError?
        let can = context.canEvaluatePolicy(policy, error: &probe)
        let reported = sensor(of: context.biometryType, canEvaluate: can)
        guard can, reported.isSupported else {
            if current === context { current = nil }
            if !can, let probe, (probe as Error as? LAError)?.code == .biometryLockout {
                return .systemLockout(reported)
            }
            return .unavailable(reported)
        }
        do {
            let matched: Bool = try await withCheckedThrowingContinuation { continuation in
                context.evaluatePolicy(policy, localizedReason: reason) { ok, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: ok)
                    }
                }
            }
            if current === context { current = nil }
            return matched ? .matched(reported) : .failed(reported)
        } catch {
            if current === context { current = nil }
            return reading(for: error, sensor: reported)
        }
    }

    private static func sensor(of type: LABiometryType, canEvaluate: Bool) -> BiometricSensor {
        switch type {
        case .touchID: canEvaluate ? .touchID : .none
        case .opticID: canEvaluate ? .opticID : .none
        case .faceID: .faceIDReported
        case .none: canEvaluate ? .appleWatch : .none
        @unknown default: .none
        }
    }

    private static func reading(for error: Error, sensor: BiometricSensor) -> BiometricReading {
        guard let code = (error as? LAError)?.code else { return .failed(sensor) }
        switch code {
        case .userCancel, .appCancel, .systemCancel, .userFallback:
            return .cancelled(sensor)
        case .biometryLockout:
            return .systemLockout(sensor)
        case .biometryNotAvailable, .biometryNotEnrolled, .notInteractive, .passcodeNotSet, .invalidContext:
            return .unavailable(sensor)
        case .authenticationFailed:
            return .failed(sensor)
        default:
            return .failed(sensor)
        }
    }
}

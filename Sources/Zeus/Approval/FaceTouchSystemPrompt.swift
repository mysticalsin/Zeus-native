import Foundation
import LocalAuthentication
import ZeusCore

/// The only LocalAuthentication call site for an approval.
///
/// The policy is `deviceOwnerAuthenticationWithBiometrics`. The system sheet's fallback button is hidden.
/// Callbacks stay on a sendable box so a prompt that returns off the main thread does not trap.
enum FaceTouchSystemPrompt {
    private final class Prompt: @unchecked Sendable {
        let context: LAContext
        init() {
            context = LAContext()
            context.localizedFallbackTitle = ""
        }
    }

    private final class Holder: @unchecked Sendable {
        let lock = NSLock()
        var prompt: Prompt?
    }

    private static let holder = Holder()

    nonisolated static func invalidate() {
        holder.lock.lock()
        let prompt = holder.prompt
        holder.prompt = nil
        holder.lock.unlock()
        prompt?.context.invalidate()
    }

    nonisolated static func reading() -> FaceTouchReading {
        let context = LAContext()
        var error: NSError?
        let can = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        let sensor = FaceTouchSensor(biometryType: context.biometryType)
        let code = can ? nil : code(of: error)
        return FaceTouchReading(availability: FaceTouchAttemptMap.availability(canEvaluate: can, sensor: sensor, code: code))
    }

    nonisolated static func evaluate(reason: String) async -> FaceTouchAttempt {
        let prompt = Prompt()
        let policy = LAPolicy.deviceOwnerAuthenticationWithBiometrics
        var error: NSError?
        let can = prompt.context.canEvaluatePolicy(policy, error: &error)
        let sensor = FaceTouchSensor(biometryType: prompt.context.biometryType)
        guard can, sensor.kind != nil else {
            if sensor.kind == nil { return .notAvailable }
            return FaceTouchAttemptMap.from(success: false, code: code(of: error))
        }
        holder.lock.lock()
        holder.prompt = prompt
        holder.lock.unlock()
        return await withCheckedContinuation { continuation in
            prompt.context.evaluatePolicy(policy, localizedReason: reason) { success, evalError in
                clear(prompt)
                let attempt = FaceTouchAttemptMap.from(success: success, code: success ? nil : code(of: evalError))
                continuation.resume(returning: attempt)
            }
        }
    }

    private nonisolated static func clear(_ prompt: Prompt) {
        holder.lock.lock()
        if holder.prompt === prompt { holder.prompt = nil }
        holder.lock.unlock()
    }

    private nonisolated static func code(of error: Error?) -> Int? {
        guard let error else { return nil }
        if let local = error as? LAError { return local.code.rawValue }
        return (error as NSError).code
    }
}

private extension FaceTouchSensor {
    init(biometryType: LABiometryType) {
        switch biometryType {
        case .faceID: self = .faceID
        case .touchID: self = .touchID
        case .opticID: self = .other
        case .none: self = .none
        @unknown default: self = .other
        }
    }
}

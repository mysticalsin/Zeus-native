import Foundation

/// Zeus biometric unlock for one approval.
///
/// The Mac reports the biometry through LocalAuthentication. Face ID is used when the system
/// reports Face ID. Touch ID and Optic ID use the same policy,
/// `deviceOwnerAuthenticationWithBiometrics`. This gate never unlocks the Mac login screen,
/// never stores or types a login password, and never opens the camera. Face presence stays the
/// feature that locks the Mac when the owner is away.
public enum BiometricKind: String, Equatable, Sendable {
    case none
    case touchID
    case faceID
    case opticID

    public var title: String {
        switch self {
        case .none: return "Biometric unlock"
        case .touchID: return "Touch ID"
        case .faceID: return "Face ID"
        case .opticID: return "Optic ID"
        }
    }

    /// SF Symbol for the status row. The word is the status; the symbol is not the only cue.
    public var symbol: String {
        switch self {
        case .none: return "lock"
        case .touchID: return "touchid"
        case .faceID: return "faceid"
        case .opticID: return "opticid"
        }
    }
}

public enum BiometricAvailability: Equatable, Sendable {
    case available(BiometricKind)
    case notEnrolled(BiometricKind)
    case notAvailable
    case passcodeNotSet
    case systemLockout(BiometricKind)
    case notInteractive
}

public struct BiometricReading: Equatable, Sendable {
    public var availability: BiometricAvailability

    public init(availability: BiometricAvailability) {
        self.availability = availability
    }

    /// A kind the system can prompt for. `.available(.none)` is not usable.
    public var usableKind: BiometricKind? {
        if case .available(let kind) = availability, kind != .none { return kind }
        return nil
    }
}

public enum BiometricAttempt: Equatable, Sendable {
    case success
    case failed
    case userCancel
    case userFallback
    case systemCancel
    case lockout
    case notEnrolled
    case notAvailable
    case passcodeNotSet
    case notInteractive
}

/// Maps LocalAuthentication results. Success requires a true result and no error code.
/// An unknown code refuses. These integers are the framework's `LAError.Code` raw values.
public enum BiometricAttemptMap {
    public static func from(success: Bool, code: Int?) -> BiometricAttempt {
        guard success, code == nil else { return refusal(code) }
        return .success
    }

    public static func availability(canEvaluate: Bool, kind: BiometricKind, code: Int?) -> BiometricAvailability {
        if canEvaluate, kind != .none { return .available(kind) }
        switch code {
        case -5: return .passcodeNotSet
        case -7: return .notEnrolled(kind)
        case -8: return .systemLockout(kind)
        case -1004: return .notInteractive
        default: return .notAvailable
        }
    }

    private static func refusal(_ code: Int?) -> BiometricAttempt {
        switch code {
        case -1: return .failed
        case -2: return .userCancel
        case -3: return .userFallback
        case -4, -9: return .systemCancel
        case -5: return .passcodeNotSet
        case -6, -10, -11: return .notAvailable
        case -7: return .notEnrolled
        case -8: return .lockout
        case -1004: return .notInteractive
        default: return .failed
        }
    }
}

public struct BiometricRefusal: Equatable, Sendable {
    public var sentence: String
    /// Another ask may prompt again. A lock or a missing sensor does not.
    public var offersAgain: Bool
}

public enum BiometricSentences {
    public static func refusal(_ attempt: BiometricAttempt) -> BiometricRefusal {
        switch attempt {
        case .success:
            return BiometricRefusal(sentence: "Allowed.", offersAgain: false)
        case .failed:
            return BiometricRefusal(sentence: "That did not match.", offersAgain: true)
        case .userCancel:
            return BiometricRefusal(sentence: "Cancelled.", offersAgain: true)
        case .userFallback:
            return BiometricRefusal(sentence: "Zeus does not take the Mac password.", offersAgain: true)
        case .systemCancel:
            return BiometricRefusal(sentence: "The system cancelled the prompt.", offersAgain: true)
        case .lockout:
            return BiometricRefusal(sentence: "Biometric unlock is locked. Try again later.", offersAgain: false)
        case .notEnrolled:
            return BiometricRefusal(sentence: "No biometric is enrolled on this Mac.", offersAgain: false)
        case .notAvailable:
            return BiometricRefusal(sentence: "This Mac has no Face ID or Touch ID. The login screen stays with the system.", offersAgain: false)
        case .passcodeNotSet:
            return BiometricRefusal(sentence: "Set a Mac passcode before biometric unlock can be used.", offersAgain: false)
        case .notInteractive:
            return BiometricRefusal(sentence: "Biometric unlock needs you at the Mac.", offersAgain: false)
        }
    }
}

public struct BiometricAuditLine: Equatable, Sendable {
    public enum Result: String, Equatable, Sendable {
        case allowed, refused, locked
    }

    public var uptime: Double
    public var result: Result
    public var kind: BiometricKind

    /// Time, result, and kind. No image, template, embedding, or password.
    public var text: String {
        "\(uptime) \(result.rawValue) \(kind.rawValue)"
    }
}

public struct BiometricPrompt: Equatable, Sendable {
    public var id: Int
    public var approvalID: String
    public var kind: BiometricKind
}

public struct BiometricProof: Equatable, Sendable {
    public var approvalID: String
    public var kind: BiometricKind
    public var promptID: Int

    public func authorizes(_ approvalID: String) -> Bool {
        !approvalID.isEmpty && approvalID == self.approvalID
    }
}

public struct BiometricUnlockReadout: Equatable, Sendable {
    public var word: String
    public var symbol: String
    public var accessibilityLabel: String

    public static let detail = "Uses Face ID, Touch ID, or Optic ID when this Mac reports one. Zeus cannot unlock the Mac login screen."

    public static func make(_ machine: BiometricUnlockMachine) -> BiometricUnlockReadout {
        let word: String
        let symbol: String
        switch machine.state {
        case .off:
            word = "Off"
            symbol = "lock"
        case .ready(let kind):
            word = kind.title
            symbol = kind.symbol
        case .prompting(let prompt):
            word = "Asking"
            symbol = prompt.kind.symbol
        case .proved:
            word = "Allowed"
            symbol = "checkmark.circle"
        case .locked:
            word = "Locked"
            symbol = "lock.fill"
        case .unavailable:
            word = "Unavailable"
            symbol = "exclamationmark.triangle"
        }
        return BiometricUnlockReadout(
            word: word,
            symbol: symbol,
            accessibilityLabel: "Biometric unlock status: \(word)")
    }
}

/// What both approval places may clear. A failed or missing proof clears neither.
public struct BiometricClearance: Equatable, Sendable {
    public var card: Bool
    public var terminal: Bool
}

public enum BiometricApprovalSync {
    public static func clear(cardWaiting: Bool, terminalWaiting: Bool, taken: Bool) -> BiometricClearance {
        guard taken else { return BiometricClearance(card: false, terminal: false) }
        return BiometricClearance(card: cardWaiting, terminal: terminalWaiting)
    }
}

public struct BiometricLocalRun: Equatable, Sendable {
    public var allowedApprovalID: String?
    public var fallbackKind: BiometricKind
    public var presenceKind: BiometricKind?
}

/// The on-device path. Network and language-model stubs are accepted so a test can prove they
/// are never entered. Nothing here opens a socket or a camera.
public enum BiometricLocalSession {
    public static func run(network _: () throws -> Void, llm _: () throws -> Void) -> BiometricLocalRun {
        var machine = BiometricUnlockMachine()
        let face = BiometricReading(availability: .available(.faceID))
        _ = machine.handle(.launch(storedOn: true, reading: face, uptime: 1))
        let asked = machine.handle(.ask(approvalID: "approval-1", reading: face, uptime: 2))
        if case .evaluate(let promptID, _) = asked.first {
            _ = machine.handle(.answered(promptID: promptID, attempt: .success, uptime: 3))
        }
        let taken = machine.take("approval-1")
        let touch = BiometricReading(availability: .available(.touchID))
        _ = machine.handle(.switchOn(reading: touch, uptime: 4))
        if case .evaluate(let promptID, _) = machine.handle(.ask(approvalID: "approval-2", reading: touch, uptime: 5)).first {
            _ = machine.handle(.answered(promptID: promptID, attempt: .failed, uptime: 6))
        }
        if case .evaluate(let promptID, _) = machine.handle(.ask(approvalID: "approval-2", reading: touch, uptime: 7)).first {
            _ = machine.handle(.answered(promptID: promptID, attempt: .success, uptime: 8))
        }
        let fallback: BiometricKind
        if case .proved(let proof) = machine.state { fallback = proof.kind } else { fallback = .none }
        let presence = BiometricReading(availability: .available(.faceID)).usableKind
        return BiometricLocalRun(
            allowedApprovalID: taken ? "approval-1" : nil,
            fallbackKind: fallback,
            presenceKind: presence)
    }
}

/// The evaluator the app fills with the system biometric prompt and tests fill with a script.
public protocol BiometricEvaluating: Sendable {
    func reading() -> BiometricReading
    func evaluate(reason: String) -> BiometricAttempt
}

public struct BiometricUnlockMachine: Equatable, Sendable {
    public static let settingID = "biometric.unlock"
    public static let lockoutAfter = 5
    public static let lockoutSeconds = 60.0
    /// The only LocalAuthentication policy this gate asks for.
    public static let policy = "deviceOwnerAuthenticationWithBiometrics"
    public static let localizedReason = "Unlock Zeus"
    public static let unlocksMacLogin = false
    public static let keepsALoginSecret = false
    public static let opensCamera = false
    /// An imported settings file cannot be what turns this on.
    public static let importMayEnable = false

    public enum State: Equatable, Sendable {
        case off
        case ready(BiometricKind)
        case prompting(BiometricPrompt)
        case proved(BiometricProof)
        case locked(until: Double, kind: BiometricKind)
        case unavailable(BiometricAvailability)
    }

    public enum Event: Equatable, Sendable {
        case launch(storedOn: Bool, reading: BiometricReading, uptime: Double)
        case switchOn(reading: BiometricReading, uptime: Double)
        case switchOff
        case ask(approvalID: String, reading: BiometricReading, uptime: Double)
        case answered(promptID: Int, attempt: BiometricAttempt, uptime: Double)
    }

    public enum Effect: Equatable, Sendable {
        case evaluate(promptID: Int, reason: String)
    }

    public private(set) var state: State
    public private(set) var failureCount: Int
    public private(set) var audits: [BiometricAuditLine]
    private var nextPromptID: Int
    private var lockoutUntil: Double?

    public init() {
        state = .off
        failureCount = 0
        audits = []
        nextPromptID = 0
        lockoutUntil = nil
    }

    public var readout: BiometricUnlockReadout { BiometricUnlockReadout.make(self) }

    @discardableResult
    public mutating func handle(_ event: Event) -> [Effect] {
        switch event {
        case .launch(let storedOn, let reading, let uptime):
            guard storedOn else {
                state = .off
                return []
            }
            return enable(reading, uptime: uptime)
        case .switchOn(let reading, let uptime):
            return enable(reading, uptime: uptime)
        case .switchOff:
            state = .off
            return []
        case .ask(let approvalID, let reading, let uptime):
            return ask(approvalID, reading: reading, uptime: uptime)
        case .answered(let promptID, let attempt, let uptime):
            return answered(promptID, attempt: attempt, uptime: uptime)
        }
    }

    /// Spends a proof for this approval. A second take, a different id, or no proof does not approve.
    public mutating func take(_ approvalID: String) -> Bool {
        guard case .proved(let proof) = state, proof.authorizes(approvalID) else { return false }
        state = .ready(proof.kind)
        return true
    }

    private mutating func enable(_ reading: BiometricReading, uptime: Double) -> [Effect] {
        if let until = lockoutUntil, uptime < until {
            state = .locked(until: until, kind: reading.usableKind ?? .none)
            return []
        }
        if lockoutUntil != nil {
            lockoutUntil = nil
            failureCount = 0
        }
        state = resting(reading)
        return []
    }

    private mutating func ask(_ approvalID: String, reading: BiometricReading, uptime: Double) -> [Effect] {
        guard !approvalID.isEmpty else { return [] }
        if case .off = state { return [] }
        if case .prompting = state { return [] }
        if case .proved(let proof) = state, proof.approvalID == approvalID { return [] }
        if let until = lockoutUntil, uptime < until {
            let kind = reading.usableKind ?? .none
            state = .locked(until: until, kind: kind)
            record(.locked, kind: kind, uptime: uptime)
            return []
        }
        if lockoutUntil != nil {
            lockoutUntil = nil
            failureCount = 0
        }
        guard let kind = reading.usableKind else {
            state = .unavailable(reading.availability)
            record(.refused, kind: .none, uptime: uptime)
            return []
        }
        nextPromptID += 1
        let prompt = BiometricPrompt(id: nextPromptID, approvalID: approvalID, kind: kind)
        state = .prompting(prompt)
        return [.evaluate(promptID: prompt.id, reason: Self.localizedReason)]
    }

    private mutating func answered(_ promptID: Int, attempt: BiometricAttempt, uptime: Double) -> [Effect] {
        guard case .prompting(let prompt) = state, prompt.id == promptID else { return [] }
        switch attempt {
        case .success:
            failureCount = 0
            lockoutUntil = nil
            state = .proved(BiometricProof(approvalID: prompt.approvalID, kind: prompt.kind, promptID: prompt.id))
            record(.allowed, kind: prompt.kind, uptime: uptime)
        case .failed, .userFallback:
            failureCount += 1
            if failureCount >= Self.lockoutAfter {
                lock(prompt.kind, uptime: uptime)
            } else {
                state = .ready(prompt.kind)
                record(.refused, kind: prompt.kind, uptime: uptime)
            }
        case .lockout:
            failureCount = Self.lockoutAfter
            lock(prompt.kind, uptime: uptime)
        case .userCancel, .systemCancel:
            state = .ready(prompt.kind)
            record(.refused, kind: prompt.kind, uptime: uptime)
        case .notEnrolled:
            state = .unavailable(.notEnrolled(prompt.kind))
            record(.refused, kind: prompt.kind, uptime: uptime)
        case .passcodeNotSet:
            state = .unavailable(.passcodeNotSet)
            record(.refused, kind: prompt.kind, uptime: uptime)
        case .notInteractive:
            state = .unavailable(.notInteractive)
            record(.refused, kind: prompt.kind, uptime: uptime)
        case .notAvailable:
            state = .unavailable(.notAvailable)
            record(.refused, kind: prompt.kind, uptime: uptime)
        }
        return []
    }

    private mutating func lock(_ kind: BiometricKind, uptime: Double) {
        let until = uptime + Self.lockoutSeconds
        lockoutUntil = until
        state = .locked(until: until, kind: kind)
        record(.locked, kind: kind, uptime: uptime)
    }

    private func resting(_ reading: BiometricReading) -> State {
        if let kind = reading.usableKind { return .ready(kind) }
        return .unavailable(reading.availability)
    }

    private mutating func record(_ result: BiometricAuditLine.Result, kind: BiometricKind, uptime: Double) {
        audits.append(BiometricAuditLine(uptime: uptime, result: result, kind: kind))
    }
}

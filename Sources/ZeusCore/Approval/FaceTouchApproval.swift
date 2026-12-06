import Foundation

/// Face ID or Touch ID confirmation for one Zeus approval.
///
/// The Mac reports the sensor through LocalAuthentication. The only policy is
/// `deviceOwnerAuthenticationWithBiometrics`. Face ID is used when the system reports Face ID.
/// Touch ID is used when the system reports Touch ID. Optic ID and a missing sensor do not confirm.
/// This machine does not unlock the login screen and does not open the camera.
public enum FaceTouchKind: String, Equatable, Sendable {
    case faceID
    case touchID

    public var title: String {
        switch self {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        }
    }

    /// SF Symbol beside the status word. The word is the status.
    public var symbol: String {
        switch self {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        }
    }
}

/// What LocalAuthentication reported. `.other` is a sensor this approval does not use.
public enum FaceTouchSensor: Equatable, Sendable {
    case faceID
    case touchID
    case other
    case none

    public var kind: FaceTouchKind? {
        switch self {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .other, .none: return nil
        }
    }
}

public enum FaceTouchAvailability: Equatable, Sendable {
    case available(FaceTouchKind)
    case notEnrolled
    case notAvailable
    case passcodeNotSet
    case systemLockout
    case notInteractive
}

public struct FaceTouchReading: Equatable, Sendable {
    public var availability: FaceTouchAvailability

    public init(availability: FaceTouchAvailability) {
        self.availability = availability
    }

    public var usableKind: FaceTouchKind? {
        if case .available(let kind) = availability { return kind }
        return nil
    }
}

public enum FaceTouchAttempt: Equatable, Sendable {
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

/// Maps LocalAuthentication results. These integers are `LAError.Code` raw values.
/// A success that also carries an error code does not confirm.
public enum FaceTouchAttemptMap {
    public static func from(success: Bool, code: Int?) -> FaceTouchAttempt {
        guard success, code == nil else { return refusal(code) }
        return .success
    }

    public static func availability(canEvaluate: Bool, sensor: FaceTouchSensor, code: Int?) -> FaceTouchAvailability {
        if canEvaluate, let kind = sensor.kind { return .available(kind) }
        switch code {
        case -5: return .passcodeNotSet
        case -7: return .notEnrolled
        case -8: return .systemLockout
        case -1004: return .notInteractive
        default: return .notAvailable
        }
    }

    private static func refusal(_ code: Int?) -> FaceTouchAttempt {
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
        default: return code == nil ? .failed : .notAvailable
        }
    }
}

public enum FaceTouchSentences {
    public static func confirms(_ kind: FaceTouchKind?) -> String {
        switch kind {
        case .faceID: return "Face ID confirms Allow."
        case .touchID: return "Touch ID confirms Allow."
        case nil: return "Face ID or Touch ID confirms Allow."
        }
    }

    public static let locked = "Face ID and Touch ID are locked for approvals. Try again later."

    public static func refusal(_ attempt: FaceTouchAttempt) -> String {
        switch attempt {
        case .success: return confirms(nil)
        case .failed: return "That did not match."
        case .userCancel: return "Cancelled."
        case .userFallback: return "Use Face ID or Touch ID for this approval."
        case .systemCancel: return "The system cancelled the prompt."
        case .lockout: return locked
        case .notEnrolled: return "No Face ID or Touch ID is enrolled on this Mac."
        case .notAvailable: return "This Mac is not offering Face ID or Touch ID."
        case .passcodeNotSet: return "Set a device passcode before Face ID or Touch ID can confirm an approval."
        case .notInteractive: return "Face ID or Touch ID needs you at the Mac."
        }
    }

    public static func unavailable(_ availability: FaceTouchAvailability) -> String {
        switch availability {
        case .available(let kind): return confirms(kind)
        case .notEnrolled: return refusal(.notEnrolled)
        case .notAvailable: return refusal(.notAvailable)
        case .passcodeNotSet: return refusal(.passcodeNotSet)
        case .systemLockout: return locked
        case .notInteractive: return refusal(.notInteractive)
        }
    }
}

public struct FaceTouchAuditLine: Equatable, Sendable {
    public enum Result: String, Equatable, Sendable {
        case allowed, refused, locked
    }

    public var uptime: Double
    public var result: Result
    public var kind: FaceTouchKind?

    public init(uptime: Double, result: Result, kind: FaceTouchKind?) {
        self.uptime = uptime
        self.result = result
        self.kind = kind
    }

    /// Clock, result, and sensor. The line has no other field.
    public var text: String {
        let sensor = kind?.rawValue ?? "none"
        return "\(uptime) \(result.rawValue) \(sensor)"
    }
}

public struct FaceTouchPrompt: Equatable, Sendable {
    public var id: Int
    public var approvalID: String
    public var kind: FaceTouchKind

    public init(id: Int, approvalID: String, kind: FaceTouchKind) {
        self.id = id
        self.approvalID = approvalID
        self.kind = kind
    }
}

public struct FaceTouchProof: Equatable, Sendable {
    public var approvalID: String
    public var kind: FaceTouchKind
    public var promptID: Int

    public init(approvalID: String, kind: FaceTouchKind, promptID: Int) {
        self.approvalID = approvalID
        self.kind = kind
        self.promptID = promptID
    }

    public func authorizes(_ approvalID: String) -> Bool {
        !approvalID.isEmpty && approvalID == self.approvalID
    }
}

public struct FaceTouchReadout: Equatable, Sendable {
    public var word: String
    public var symbol: String
    public var accessibilityLabel: String

    public init(word: String, symbol: String, accessibilityLabel: String) {
        self.word = word
        self.symbol = symbol
        self.accessibilityLabel = accessibilityLabel
    }

    public static func make(_ machine: FaceTouchApprovalMachine) -> FaceTouchReadout {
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
        case .proved(let proof):
            word = "Allowed"
            symbol = "checkmark.circle"
        case .locked:
            word = "Locked"
            symbol = "lock.fill"
        case .unavailable:
            word = "Unavailable"
            symbol = "exclamationmark.triangle"
        }
        return FaceTouchReadout(word: word, symbol: symbol, accessibilityLabel: "Approval check: \(word)")
    }
}

/// Both approval places clear together, and only after a proof is spent.
public struct FaceTouchClearance: Equatable, Sendable {
    public var card: Bool
    public var terminal: Bool

    public init(card: Bool, terminal: Bool) {
        self.card = card
        self.terminal = terminal
    }

    public static func after(taken: Bool) -> FaceTouchClearance {
        FaceTouchClearance(card: taken, terminal: taken)
    }
}

public struct FaceTouchOutcome: Equatable, Sendable {
    public var approves: Bool
    public var sentence: String
    public var clearsCard: Bool
    public var clearsTerminal: Bool

    public init(approves: Bool, sentence: String, clearsCard: Bool, clearsTerminal: Bool) {
        self.approves = approves
        self.sentence = sentence
        self.clearsCard = clearsCard
        self.clearsTerminal = clearsTerminal
    }
}

/// A timeout is not a Face ID or Touch ID match, so it cannot allow while the check is on.
public enum FaceTouchTimeout {
    public static func resolved(checkOn: Bool, requested: String) -> String {
        switch requested {
        case "allow": return checkOn ? "deny" : "allow"
        case "ask", "deny": return requested
        default: return "deny"
        }
    }
}

/// Status motion. The word stays in place. A press scales only when Reduce Motion is off.
public struct FaceTouchMotion: Equatable, Sendable {
    public var reduceMotion: Bool

    public init(reduceMotion: Bool) {
        self.reduceMotion = reduceMotion
    }

    public var statusScale: Double { 1 }
    public var pressScale: Double { reduceMotion ? 1 : 0.98 }
    public var pressMilliseconds: Int { reduceMotion ? 0 : 120 }
}

public struct FaceTouchLocalRun: Equatable, Sendable {
    public var faceApproved: Bool
    public var touchApproved: Bool
    public var opticApproved: Bool

    public init(faceApproved: Bool, touchApproved: Bool, opticApproved: Bool) {
        self.faceApproved = faceApproved
        self.touchApproved = touchApproved
        self.opticApproved = opticApproved
    }
}

/// Enrolment is not this path. The closures are accepted so a test can see they are never entered.
public enum FaceTouchLocalSession {
    public static func run(network _: () throws -> Void, model _: () throws -> Void) -> FaceTouchLocalRun {
        let face = confirm(.faceID, approvalID: "face-approval")
        let touch = confirm(.touchID, approvalID: "touch-approval")
        let optic = confirmOther(approvalID: "optic-approval")
        return FaceTouchLocalRun(faceApproved: face, touchApproved: touch, opticApproved: optic)
    }

    private static func confirm(_ kind: FaceTouchKind, approvalID: String) -> Bool {
        var machine = FaceTouchApprovalMachine()
        _ = machine.handle(.launch(enabled: true, reading: FaceTouchReading(availability: .available(kind)), uptime: 1))
        let effects = machine.handle(.ask(approvalID: approvalID, reading: FaceTouchReading(availability: .available(kind)), uptime: 2))
        guard case .evaluate(let promptID, _) = effects.first else { return false }
        _ = machine.handle(.answered(promptID: promptID, attempt: .success, uptime: 3))
        return machine.outcome(for: approvalID).approves
    }

    private static func confirmOther(approvalID: String) -> Bool {
        var machine = FaceTouchApprovalMachine()
        let reading = FaceTouchReading(availability: .notAvailable)
        _ = machine.handle(.launch(enabled: true, reading: reading, uptime: 1))
        _ = machine.handle(.ask(approvalID: approvalID, reading: reading, uptime: 2))
        return machine.outcome(for: approvalID).approves
    }
}

public struct FaceTouchApprovalMachine: Equatable, Sendable {
    public static let settingID = "approval.faceTouch"
    public static let lockoutAfter = 5
    public static let lockoutSeconds = 60.0
    /// The only LocalAuthentication policy this gate asks for.
    public static let policy = "deviceOwnerAuthenticationWithBiometrics"
    public static let promptReason = "Confirm this Zeus approval."
    public static let cardTitle = "Face ID and Touch ID"
    public static let cardText = "Confirms Allow with Face ID or Touch ID when this Mac reports that sensor."
    public static let cardDetail = "This does not unlock the login screen."
    /// An imported settings file cannot be what turns this on.
    public static let importMayEnable = false

    public static func confirms(_ kind: FaceTouchKind?) -> String {
        FaceTouchSentences.confirms(kind)
    }

    public enum State: Equatable, Sendable {
        case off
        case ready(FaceTouchKind)
        case prompting(FaceTouchPrompt)
        case proved(FaceTouchProof)
        case locked(until: Double, kind: FaceTouchKind?)
        case unavailable(FaceTouchAvailability)
    }

    public enum Event: Equatable, Sendable {
        case launch(enabled: Bool, reading: FaceTouchReading, uptime: Double)
        case switchOn(reading: FaceTouchReading, uptime: Double)
        case switchOff
        case ask(approvalID: String, reading: FaceTouchReading, uptime: Double)
        case answered(promptID: Int, attempt: FaceTouchAttempt, uptime: Double)
    }

    public enum Effect: Equatable, Sendable {
        case evaluate(promptID: Int, reason: String)
    }

    public private(set) var state: State
    public private(set) var failureCount: Int
    public private(set) var notice: String
    public private(set) var audits: [FaceTouchAuditLine]
    private var nextPromptID: Int
    private var lockoutUntil: Double?

    public init() {
        state = .off
        failureCount = 0
        notice = ""
        audits = []
        nextPromptID = 0
        lockoutUntil = nil
    }

    public var readout: FaceTouchReadout { FaceTouchReadout.make(self) }

    @discardableResult
    public mutating func handle(_ event: Event) -> [Effect] {
        switch event {
        case .launch(let enabled, let reading, let uptime):
            guard enabled else {
                state = .off
                notice = ""
                return []
            }
            return enable(reading, uptime: uptime)
        case .switchOn(let reading, let uptime):
            return enable(reading, uptime: uptime)
        case .switchOff:
            state = .off
            notice = ""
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
        notice = FaceTouchSentences.confirms(proof.kind)
        return true
    }

    public mutating func outcome(for approvalID: String) -> FaceTouchOutcome {
        let taken = take(approvalID)
        let clearance = FaceTouchClearance.after(taken: taken)
        return FaceTouchOutcome(approves: taken, sentence: notice, clearsCard: clearance.card, clearsTerminal: clearance.terminal)
    }

    private mutating func enable(_ reading: FaceTouchReading, uptime: Double) -> [Effect] {
        if let until = lockoutUntil, uptime < until {
            state = .locked(until: until, kind: reading.usableKind)
            notice = FaceTouchSentences.locked
            return []
        }
        if lockoutUntil != nil {
            lockoutUntil = nil
            failureCount = 0
        }
        state = resting(reading)
        notice = FaceTouchSentences.unavailable(reading.availability)
        return []
    }

    private mutating func ask(_ approvalID: String, reading: FaceTouchReading, uptime: Double) -> [Effect] {
        guard !approvalID.isEmpty else { return [] }
        if case .off = state { return [] }
        if case .prompting = state { return [] }
        if case .proved(let proof) = state, proof.approvalID == approvalID { return [] }
        if let until = lockoutUntil, uptime < until {
            let kind = reading.usableKind
            state = .locked(until: until, kind: kind)
            notice = FaceTouchSentences.locked
            record(.locked, kind: kind, uptime: uptime)
            return []
        }
        if lockoutUntil != nil {
            lockoutUntil = nil
            failureCount = 0
        }
        guard let kind = reading.usableKind else {
            state = .unavailable(reading.availability)
            notice = FaceTouchSentences.unavailable(reading.availability)
            record(.refused, kind: nil, uptime: uptime)
            return []
        }
        nextPromptID += 1
        let prompt = FaceTouchPrompt(id: nextPromptID, approvalID: approvalID, kind: kind)
        state = .prompting(prompt)
        notice = FaceTouchSentences.confirms(kind)
        return [.evaluate(promptID: prompt.id, reason: Self.promptReason)]
    }

    private mutating func answered(_ promptID: Int, attempt: FaceTouchAttempt, uptime: Double) -> [Effect] {
        guard case .prompting(let prompt) = state, prompt.id == promptID else { return [] }
        switch attempt {
        case .success:
            failureCount = 0
            lockoutUntil = nil
            state = .proved(FaceTouchProof(approvalID: prompt.approvalID, kind: prompt.kind, promptID: prompt.id))
            notice = FaceTouchSentences.confirms(prompt.kind)
            record(.allowed, kind: prompt.kind, uptime: uptime)
        case .failed:
            failureCount += 1
            if failureCount >= Self.lockoutAfter {
                lock(prompt.kind, uptime: uptime)
            } else {
                state = .ready(prompt.kind)
                notice = FaceTouchSentences.refusal(attempt)
                record(.refused, kind: prompt.kind, uptime: uptime)
            }
        case .lockout:
            failureCount = Self.lockoutAfter
            lock(prompt.kind, uptime: uptime)
        case .userCancel, .userFallback, .systemCancel:
            state = .ready(prompt.kind)
            notice = FaceTouchSentences.refusal(attempt)
            record(.refused, kind: prompt.kind, uptime: uptime)
        case .notEnrolled:
            state = .unavailable(.notEnrolled)
            notice = FaceTouchSentences.refusal(attempt)
            record(.refused, kind: prompt.kind, uptime: uptime)
        case .passcodeNotSet:
            state = .unavailable(.passcodeNotSet)
            notice = FaceTouchSentences.refusal(attempt)
            record(.refused, kind: prompt.kind, uptime: uptime)
        case .notInteractive:
            state = .unavailable(.notInteractive)
            notice = FaceTouchSentences.refusal(attempt)
            record(.refused, kind: prompt.kind, uptime: uptime)
        case .notAvailable:
            state = .unavailable(.notAvailable)
            notice = FaceTouchSentences.refusal(attempt)
            record(.refused, kind: prompt.kind, uptime: uptime)
        }
        return []
    }

    private mutating func lock(_ kind: FaceTouchKind?, uptime: Double) {
        let until = uptime + Self.lockoutSeconds
        lockoutUntil = until
        state = .locked(until: until, kind: kind)
        notice = FaceTouchSentences.locked
        record(.locked, kind: kind, uptime: uptime)
    }

    private func resting(_ reading: FaceTouchReading) -> State {
        if let kind = reading.usableKind { return .ready(kind) }
        return .unavailable(reading.availability)
    }

    private mutating func record(_ result: FaceTouchAuditLine.Result, kind: FaceTouchKind?, uptime: Double) {
        audits.append(FaceTouchAuditLine(uptime: uptime, result: result, kind: kind))
        if audits.count > 40 { audits.removeFirst(audits.count - 40) }
    }
}

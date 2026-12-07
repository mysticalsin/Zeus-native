import Foundation

/// A Zeus approval confirmed with the system biometric sheet.
/// macOS has no Face ID. This type has no field for a password, a fingerprint, a face, an image, or a template.
public enum BiometricApproval {
    public static let settingID = "privacy.biometricApproval"
    /// An imported settings file must not turn the switch on. The app keeps this id in `neverEnabledByImport`.
    public static let importMayEnable = false
    public static let failureLimit = 5
}

/// What LocalAuthentication reported. A reported Face ID is not a Mac approval method.
public enum BiometricSensor: String, Equatable, Sendable {
    case touchID
    case opticID
    case appleWatch
    case none
    case faceIDReported

    public var isSupported: Bool {
        switch self {
        case .touchID, .opticID, .appleWatch: true
        case .none, .faceIDReported: false
        }
    }
}

public enum BiometricMethod: String, Equatable, Sendable {
    case localAuthentication
    case camera
    case none
}

public enum BiometricVerdict: String, Equatable, Sendable {
    case allow, deny, ask
}

public enum BiometricReading: Equatable, Sendable {
    case matched(BiometricSensor)
    case failed(BiometricSensor)
    case cancelled(BiometricSensor)
    case unavailable(BiometricSensor)
    case systemLockout(BiometricSensor)
    /// A camera frame or a saved face. It cannot approve.
    case camera
}

/// Clock, card id, result, and method. Nothing else fits.
public struct BiometricAuditLine: Equatable, Sendable {
    public var at: Date
    public var approvalID: String
    public var result: String
    public var method: BiometricMethod

    public var text: String {
        "\(Int(at.timeIntervalSince1970)) \(approvalID) \(result) \(method.rawValue)"
    }
}

public enum BiometricApprovalCopy {
    public static let explanation = "macOS has no Face ID. Zeus cannot unlock the login screen."
    public static let detail = "Touch ID or Apple Watch can confirm an approval through the system sheet. Zeus does not keep a password, a fingerprint, or a face."
    public static let locked = "Touch ID is locked for this session. A later match cannot approve. Deny this approval."
    public static let refused = "That did not match. Try again, or deny the approval."
    public static let cancelled = "Touch ID was cancelled. The approval is still waiting."
    public static let unavailable = "Touch ID is not available on this Mac. This approval stays until you deny it."
    public static let cameraRefused = "A face reading cannot approve this. Use Touch ID or Apple Watch."
    public static let alreadyUsed = "That confirmation was already used."

    public static func asking(_ sensor: BiometricSensor) -> String {
        switch sensor {
        case .opticID: "Confirm with Optic ID or Apple Watch."
        case .touchID: "Confirm with Touch ID or Apple Watch."
        case .appleWatch: "Confirm with Apple Watch."
        case .none, .faceIDReported: unavailable
        }
    }
}

/// Words on the Privacy card. The status word is replaced in place.
public struct BiometricApprovalCard: Equatable, Sendable {
    public var statusWord: String
    public var statusSymbol: String
    public var explanation: String
    public var detail: String
    /// The status stays where it is. The card does not scale it or move it.
    public var statusStaysPut: Bool

    public static func make(isOn: Bool, sensor: BiometricSensor, locked: Bool, asking: Bool) -> BiometricApprovalCard {
        let word: String
        let symbol: String
        if !isOn {
            word = "Off"
            symbol = "circle"
        } else if locked {
            word = "Locked"
            symbol = "lock"
        } else if asking {
            word = "Asking"
            symbol = "touchid"
        } else {
            switch sensor {
            case .touchID:
                word = "Touch ID"
                symbol = "touchid"
            case .opticID:
                word = "Optic ID"
                symbol = "opticid"
            case .appleWatch:
                word = "Apple Watch"
                symbol = "applewatch"
            case .none, .faceIDReported:
                word = "Unavailable"
                symbol = "exclamationmark.circle"
            }
        }
        return BiometricApprovalCard(
            statusWord: word,
            statusSymbol: symbol,
            explanation: BiometricApprovalCopy.explanation,
            detail: BiometricApprovalCopy.detail,
            statusStaysPut: true)
    }
}

/// Decides whether an approval may clear. A success clears the card and the terminal choice together.
/// A miss, a cancel, a camera reading, or a lock leaves both up.
public struct BiometricApprovalGate: Equatable, Sendable {
    public private(set) var failures = 0
    public private(set) var locked = false
    public private(set) var askingID: String?
    public private(set) var spent: Set<String> = []
    public private(set) var audit: [BiometricAuditLine] = []

    public init() {}

    public enum Step: Equatable, Sendable {
        /// Clear the approval card and the terminal choice together.
        case clearBoth(BiometricVerdict)
        /// Leave both surfaces up and show this sentence.
        case hold(String)
        /// Leave both surfaces up and present the system sheet.
        case prompt(String)
    }

    public mutating func userChose(_ verdict: BiometricVerdict, approvalID: String, enabled: Bool, sensor: BiometricSensor, now: Date) -> Step {
        switch verdict {
        case .deny:
            if askingID == approvalID { askingID = nil }
            record(now, approvalID, "refused", .none)
            return .clearBoth(.deny)
        case .ask:
            if askingID == approvalID { askingID = nil }
            record(now, approvalID, "fallback", .none)
            return .clearBoth(.ask)
        case .allow:
            return allow(approvalID: approvalID, enabled: enabled, sensor: sensor, now: now)
        }
    }

    /// The card's own deadline. An allow here is not a biometric match.
    public mutating func deadline(_ verdict: BiometricVerdict, approvalID: String, enabled: Bool, now: Date) -> Step {
        if askingID == approvalID { askingID = nil }
        if verdict == .allow, enabled {
            record(now, approvalID, "refused", .none)
            return .clearBoth(.deny)
        }
        let result = verdict == .allow ? "allowed" : (verdict == .deny ? "refused" : "fallback")
        record(now, approvalID, result, .none)
        return .clearBoth(verdict)
    }

    public mutating func receive(_ reading: BiometricReading, approvalID: String, now: Date) -> Step {
        if locked {
            record(now, approvalID, "locked", method(of: reading))
            return .hold(BiometricApprovalCopy.locked)
        }
        guard askingID == approvalID else {
            record(now, approvalID, "refused", method(of: reading))
            return .hold(BiometricApprovalCopy.refused)
        }
        switch reading {
        case .matched(let sensor):
            guard sensor.isSupported else {
                return fail(approvalID, now, .camera, BiometricApprovalCopy.cameraRefused)
            }
            askingID = nil
            spent.insert(approvalID)
            record(now, approvalID, "allowed", .localAuthentication)
            return .clearBoth(.allow)
        case .failed:
            return fail(approvalID, now, .localAuthentication, BiometricApprovalCopy.refused)
        case .cancelled:
            askingID = nil
            record(now, approvalID, "cancelled", .localAuthentication)
            return .hold(BiometricApprovalCopy.cancelled)
        case .unavailable:
            askingID = nil
            record(now, approvalID, "unavailable", .localAuthentication)
            return .hold(BiometricApprovalCopy.unavailable)
        case .systemLockout:
            locked = true
            askingID = nil
            record(now, approvalID, "locked", .localAuthentication)
            return .hold(BiometricApprovalCopy.locked)
        case .camera:
            return fail(approvalID, now, .camera, BiometricApprovalCopy.cameraRefused)
        }
    }

    /// Turning the switch off stops a prompt. It does not clear a lock.
    public mutating func setEnabled(_ on: Bool) {
        if !on { askingID = nil }
    }

    private mutating func allow(approvalID: String, enabled: Bool, sensor: BiometricSensor, now: Date) -> Step {
        guard enabled else {
            record(now, approvalID, "allowed", .none)
            return .clearBoth(.allow)
        }
        if locked {
            record(now, approvalID, "locked", .none)
            return .hold(BiometricApprovalCopy.locked)
        }
        if spent.contains(approvalID) {
            record(now, approvalID, "refused", .localAuthentication)
            return .hold(BiometricApprovalCopy.alreadyUsed)
        }
        if askingID == approvalID {
            return .hold(BiometricApprovalCopy.asking(sensor))
        }
        switch sensor {
        case .touchID, .opticID, .appleWatch:
            askingID = approvalID
            return .prompt(BiometricApprovalCopy.asking(sensor))
        case .faceIDReported:
            record(now, approvalID, "refused", .camera)
            return .hold(BiometricApprovalCopy.cameraRefused)
        case .none:
            record(now, approvalID, "unavailable", .none)
            return .hold(BiometricApprovalCopy.unavailable)
        }
    }

    private mutating func fail(_ approvalID: String, _ now: Date, _ method: BiometricMethod, _ line: String) -> Step {
        askingID = nil
        failures += 1
        if failures >= BiometricApproval.failureLimit {
            locked = true
            record(now, approvalID, "locked", method)
            return .hold(BiometricApprovalCopy.locked)
        }
        record(now, approvalID, "refused", method)
        return .hold(line)
    }

    private mutating func record(_ at: Date, _ approvalID: String, _ result: String, _ method: BiometricMethod) {
        audit.append(BiometricAuditLine(at: at, approvalID: approvalID, result: result, method: method))
    }

    private func method(of reading: BiometricReading) -> BiometricMethod {
        switch reading {
        case .camera: .camera
        case .matched, .failed, .cancelled, .unavailable, .systemLockout: .localAuthentication
        }
    }
}

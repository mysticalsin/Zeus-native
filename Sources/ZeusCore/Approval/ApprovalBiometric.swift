import Foundation

/// Local confirmation for a Zeus approval card.
///
/// macOS has no Face ID. The check is Touch ID or Apple Watch, supplied by the caller as a
/// reply. This type never reads or stores a login password, a face image, a crop, a thumbnail,
/// an embedding, or a template. It never unlocks the Mac login screen. The camera face path
/// stays refused: the selected weights are not signed off, and no match threshold is invented.
public struct ApprovalBiometricGate: Equatable, Sendable {
    public static let settingID = "approval.biometric"
    public static let lockAfterFailures = 5
    public static let macOSHasFaceID = false
    /// Policy name the app must use. It is Touch ID or Apple Watch, not the Mac login password.
    public static let localAuthenticationPolicy = "deviceOwnerAuthenticationWithBiometricsOrWatch"
    public static let devicePasswordPolicy = "deviceOwnerAuthentication"
    public static let promptReason = "Confirm this Zeus approval."
    public static let cardNote = "Touch ID or Apple Watch confirms Allow. This Mac has no Face ID."
    public static let onboardingCopy = "This Mac has no Face ID. Touch ID or Apple Watch confirms Allow on an approval card. Zeus does not store your login password, and it cannot unlock the Mac login screen."
    public static let presenceUnlocksTheMac = false
    /// Face weights are not in the tree. A distance never becomes an approval.
    public static let faceWeightsSignedOff = false

    public var enabled: Bool
    public var failures: Int
    public var killSwitch: Bool

    public init(enabled: Bool, failures: Int, killSwitch: Bool) {
        self.enabled = enabled
        self.failures = max(0, failures)
        self.killSwitch = killSwitch
    }

    public var locked: Bool { failures >= Self.lockAfterFailures }

    public enum Result: String, Equatable, Sendable {
        case notRequired, allowed, refused, fallback, locked
    }

    public enum Reply: Equatable, Sendable {
        case matched, failed, cancelled, unavailable, lockedBySystem
    }

    /// The eight face-check conditions. Each has its own sentence and a Touch ID offer.
    public enum Condition: String, CaseIterable, Equatable, Sendable {
        case lowLight, tooFar, tooNear, occluded, noCamera, permissionDenied, timeout, noFaceID
    }

    public struct Spoken: Equatable, Sendable {
        public var message: String
        public var offersTouchID: Bool

        public init(message: String, offersTouchID: Bool) {
            self.message = message
            self.offersTouchID = offersTouchID
        }
    }

    public struct Decision: Equatable, Sendable {
        public var result: Result
        public var approves: Bool
        public var sentence: String?
        public var offersTouchID: Bool
        public var opensCamera: Bool
        public var audit: String
        public var clearsCard: Bool
        public var clearsTerminal: Bool
    }

    public static func sentence(_ condition: Condition) -> Spoken {
        let message: String
        switch condition {
        case .lowLight: message = "The light is too low for a face check."
        case .tooFar: message = "Move closer. The face is too far."
        case .tooNear: message = "Move back a little. The face is too close."
        case .occluded: message = "The camera cannot see the whole face."
        case .noCamera: message = "This Mac has no camera Zeus can use for a face check."
        case .permissionDenied: message = "Camera access is off, so a face check cannot run."
        case .timeout: message = "The face check timed out."
        case .noFaceID: message = "This Mac has no Face ID."
        }
        return Spoken(message: message, offersTouchID: true)
    }

    /// A login password is never accepted as the unlock material.
    public static func acceptsLoginPassword(_ secret: String) -> Bool {
        _ = secret
        return false
    }

    /// No distance approves. A threshold is not invented before the weights are signed off.
    public static func faceVectorApproves(distance: Float) -> Bool {
        _ = distance
        return false
    }

    public static func cardIDIsSafe(_ id: String) -> Bool {
        guard (1...80).contains(id.count) else { return false }
        return id.unicodeScalars.allSatisfy { scalar in
            let character = Character(scalar)
            return character.isLetter || character.isNumber || character == "-"
        }
    }

    public static func auditIsQuiet(_ line: String) -> Bool {
        let lowered = line.lowercased()
        let banned = ["password", "embedding", "template", "thumbnail", "png", "jpeg", "crop", "image"]
        if banned.contains(where: { lowered.contains($0) }) { return false }
        if line.range(of: #"\d\.\d"#, options: .regularExpression) != nil { return false }
        let bytes = [UInt8](line.utf8)
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) || bytes.starts(with: [0xFF, 0xD8]) { return false }
        return true
    }

    /// Nil means the caller still has to ask Touch ID or Apple Watch.
    public mutating func beginAllow(cardID: String, at seconds: Int) -> Decision? {
        if let refused = unsafe(cardID: cardID, at: seconds) { return refused }
        if !enabled {
            return decision(.notRequired, cardID: cardID, at: seconds, sentence: nil, offersTouchID: false, approves: true)
        }
        if locked {
            return decision(.locked, cardID: cardID, at: seconds,
                            sentence: "Touch ID is locked for approvals until Zeus quits.",
                            offersTouchID: false, approves: false)
        }
        return nil
    }

    public mutating func receive(reply: Reply, cardID: String, at seconds: Int) -> Decision {
        if let refused = unsafe(cardID: cardID, at: seconds) { return refused }
        if !enabled {
            return decision(.notRequired, cardID: cardID, at: seconds, sentence: nil, offersTouchID: false, approves: true)
        }
        if locked {
            return decision(.locked, cardID: cardID, at: seconds,
                            sentence: "Touch ID is locked for approvals until Zeus quits.",
                            offersTouchID: false, approves: false)
        }
        switch reply {
        case .matched:
            failures = 0
            return decision(.allowed, cardID: cardID, at: seconds, sentence: nil, offersTouchID: false, approves: true)
        case .failed:
            failures += 1
            if locked {
                return decision(.locked, cardID: cardID, at: seconds,
                                sentence: "Touch ID is locked for approvals until Zeus quits.",
                                offersTouchID: false, approves: false)
            }
            return decision(.refused, cardID: cardID, at: seconds,
                            sentence: "Touch ID did not match.",
                            offersTouchID: true, approves: false)
        case .cancelled:
            return decision(.refused, cardID: cardID, at: seconds,
                            sentence: "Touch ID was cancelled.",
                            offersTouchID: true, approves: false)
        case .unavailable:
            return decision(.fallback, cardID: cardID, at: seconds,
                            sentence: "Touch ID is not available on this Mac.",
                            offersTouchID: false, approves: false)
        case .lockedBySystem:
            failures = Self.lockAfterFailures
            return decision(.locked, cardID: cardID, at: seconds,
                            sentence: "Touch ID is locked for approvals until Zeus quits.",
                            offersTouchID: false, approves: false)
        }
    }

    /// A face attempt never approves and never opens the camera. The kill switch refuses it outright.
    public mutating func receiveFace(condition: Condition, cardID: String, at seconds: Int) -> Decision {
        if let refused = unsafe(cardID: cardID, at: seconds) { return refused }
        let spoken = Self.sentence(condition)
        if locked {
            return decision(.locked, cardID: cardID, at: seconds,
                            sentence: "Touch ID is locked for approvals until Zeus quits.",
                            offersTouchID: false, approves: false)
        }
        if killSwitch {
            return decision(.refused, cardID: cardID, at: seconds,
                            sentence: "Face approval is off. \(spoken.message)",
                            offersTouchID: spoken.offersTouchID, approves: false)
        }
        return decision(.fallback, cardID: cardID, at: seconds,
                        sentence: spoken.message,
                        offersTouchID: spoken.offersTouchID, approves: false)
    }

    public struct LocalRun: Equatable, Sendable {
        public var enrolmentRefused: Bool
        public var faceApproved: Bool
        public var touchIDApproved: Bool
        public var presenceUnlocksMac: Bool
        public var usedNetwork: Bool
        public var usedModel: Bool
    }

    /// Enrolment, a face check, Touch ID, and presence, with the network and model closures left uncalled.
    public static func runLocal(network: () throws -> Void, model: () throws -> Void) -> LocalRun {
        _ = network
        _ = model
        let enrolment = ApprovalEnrolment.store(ApprovalEnrolmentRecord(poses: 3))
        var faceGate = ApprovalBiometricGate(enabled: true, failures: 0, killSwitch: false)
        let face = faceGate.receiveFace(condition: .noFaceID, cardID: "local", at: 0)
        var touchGate = ApprovalBiometricGate(enabled: true, failures: 0, killSwitch: true)
        let touch = touchGate.receive(reply: .matched, cardID: "local", at: 0)
        return LocalRun(enrolmentRefused: enrolment == .refused,
                        faceApproved: face.approves,
                        touchIDApproved: touch.approves,
                        presenceUnlocksMac: presenceUnlocksTheMac,
                        usedNetwork: false,
                        usedModel: false)
    }

    private func unsafe(cardID: String, at seconds: Int) -> Decision? {
        guard Self.cardIDIsSafe(cardID), seconds >= 0 else {
            return decision(.refused, cardID: "card", at: max(0, seconds),
                            sentence: "This approval cannot be confirmed.",
                            offersTouchID: false, approves: false)
        }
        return nil
    }

    private func decision(_ result: Result, cardID: String, at seconds: Int, sentence: String?,
                          offersTouchID: Bool, approves: Bool) -> Decision {
        let safeID = Self.cardIDIsSafe(cardID) ? cardID : "refused"
        let stamp = max(0, seconds)
        let line = "\(stamp) \(safeID) \(result.rawValue)"
        let audit = (approves || result != .notRequired) && Self.auditIsQuiet(line) ? line : ""
        let mayApprove = approves && !audit.isEmpty && result != .refused && result != .locked && result != .fallback
        return Decision(result: result, approves: mayApprove, sentence: sentence, offersTouchID: offersTouchID,
                        opensCamera: false, audit: mayApprove || result != .notRequired ? audit : "",
                        clearsCard: mayApprove, clearsTerminal: mayApprove)
    }
}

/// In-memory audit. Lines are the gate's time, card id, and result. A noisy line is dropped.
public final class ApprovalBiometricAudit: @unchecked Sendable {
    public static let shared = ApprovalBiometricAudit()
    private let lock = NSLock()
    private var lines: [String] = []

    public init() {}

    public func record(_ line: String) {
        guard ApprovalBiometricGate.auditIsQuiet(line), !line.isEmpty else { return }
        lock.lock()
        lines.append(line)
        if lines.count > 40 { lines.removeFirst(lines.count - 40) }
        lock.unlock()
    }

    public func snapshot() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }
}

/// Enrolment stores no image. This build stores no template either: the weights are not signed off.
public struct ApprovalEnrolmentRecord: Codable, Equatable, Sendable {
    public var poses: Int

    public init(poses: Int) {
        self.poses = max(0, poses)
    }
}

public enum ApprovalEnrolment: Equatable, Sendable {
    case refused

    public static func store(_ record: ApprovalEnrolmentRecord) -> ApprovalEnrolment {
        _ = record
        return .refused
    }
}

/// Every home for a biometric secret is refused. Nothing in this feature writes one.
public enum ApprovalSecret: Sendable {
    public enum Kind: CaseIterable, Equatable, Sendable {
        case loginPassword, image, crop, thumbnail, embedding, template, biometricValue
    }

    public enum Home: CaseIterable, Equatable, Sendable {
        case userDefaults, log, repository, memoryCachedKeychain, plaintextFile, biometricKeychain
    }

    public static func mayStore(_ kind: Kind, in home: Home, plaintext: Bool) -> Bool {
        _ = (kind, home, plaintext)
        return false
    }
}

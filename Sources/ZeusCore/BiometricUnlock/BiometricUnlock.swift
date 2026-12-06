import Foundation

/// Touch ID and Apple Watch approval for a Zeus action.
///
/// macOS has no Face ID, and this gate never unlocks the login screen, never stores a password,
/// and never keeps an image. A face reading cannot approve until a measured threshold is supplied.
/// The product ships that threshold as nil, so a face does not approve. Touch ID is the check that can.
public enum BiometricUnlock {
    public static let settingID = "biometric.approvals"
    /// Failed checks before the gate locks. A later face or Touch ID attempt cannot approve.
    public static let failureLimit = 5
    /// No measured false-accept figure is claimed. Nil refuses every face.
    public static let measuredFaceThreshold: Float? = nil

    public enum CameraCondition: String, CaseIterable, Equatable, Sendable {
        case lowLight
        case tooFar
        case tooNear
        case occluded
        case noCamera
        case permissionDenied
        case timeout
        case notYourFace
    }

    public enum Block: Equatable, Sendable {
        case camera(CameraCondition)
        case replay
        case virtualCamera
        case touchIDRefused
    }

    public enum Phase: Equatable, Sendable {
        case off
        case ready
        case confirming
        case approved
        case cancelled
        case unavailable
        case locked
        case failed(Block)
    }

    public enum PromptOutcome: Equatable, Sendable {
        case approved
        case refused
        case cancelled
        case unavailable
        case locked
    }

    public enum AuditResult: String, Equatable, Sendable, Codable {
        case allowed
        case refused
        case fallback
        case locked
    }

    public enum Effect: Equatable, Sendable {
        case promptTouchID
        case stopCamera
    }

    public struct Sides: Equatable, Sendable {
        public var card: Bool
        public var terminal: Bool

        public static let closed = Sides(card: false, terminal: false)
        public static let cleared = Sides(card: true, terminal: true)

        public init(card: Bool, terminal: Bool) {
            self.card = card
            self.terminal = terminal
        }
    }

    public struct Motion: Equatable, Sendable {
        public var reduceMotion: Bool
        /// 1 while Reduce Motion is on, otherwise the shared 2% press.
        public var pressScale: Double
        /// 0 while Reduce Motion is on, otherwise the shared 120 ms press.
        public var pressSeconds: Double
        /// The status word changes in place. It never travels.
        public var statusChangesInPlace: Bool

        public static func make(reduceMotion: Bool) -> Motion {
            Motion(reduceMotion: reduceMotion,
                   pressScale: reduceMotion ? 1 : 0.98,
                   pressSeconds: reduceMotion ? 0 : 0.12,
                   statusChangesInPlace: true)
        }
    }

    public enum Copy {
        public static let headline = "macOS has no Face ID."
        public static let body = "Zeus cannot unlock the login screen. Touch ID or your Apple Watch can approve a Zeus action. Your password stays with macOS."
        public static let camera = "Camera presence can lock Zeus when you step away. It does not unlock anything, and it stays off until you turn it on."
        public static let primary = "Use Touch ID"
        public static let cancel = "Cancel"
        public static let systemReason = "Approve this Zeus action"
        public static let introductionAccessibility = "\(headline) \(body) \(camera)"
    }

    public struct Presentation: Equatable, Sendable {
        public var headline: String
        public var body: String
        public var camera: String
        public var introductionAccessibility: String
        public var status: String
        public var symbol: String
        public var statusAccessibility: String
        public var primaryTitle: String
        public var primaryEnabled: Bool
        public var cancelTitle: String
        public var cancelEnabled: Bool
        public var offersLocalAuthentication: Bool
        public var motion: Motion

        public init(headline: String, body: String, camera: String, introductionAccessibility: String,
                    status: String, symbol: String, statusAccessibility: String, primaryTitle: String,
                    primaryEnabled: Bool, cancelTitle: String, cancelEnabled: Bool,
                    offersLocalAuthentication: Bool, motion: Motion) {
            self.headline = headline
            self.body = body
            self.camera = camera
            self.introductionAccessibility = introductionAccessibility
            self.status = status
            self.symbol = symbol
            self.statusAccessibility = statusAccessibility
            self.primaryTitle = primaryTitle
            self.primaryEnabled = primaryEnabled
            self.cancelTitle = cancelTitle
            self.cancelEnabled = cancelEnabled
            self.offersLocalAuthentication = offersLocalAuthentication
            self.motion = motion
        }
    }

    public struct Audit: Equatable, Sendable, Codable {
        public var at: String
        public var result: AuditResult
        public var method: String

        public var line: String { BiometricUnlock.auditLine(at: at, result: result, method: method) }

        public init(at: String, result: AuditResult, method: String) {
            let sanitized = BiometricUnlock.auditLine(at: at, result: result, method: method)
            let parts = sanitized.split(separator: " ")
            self.at = parts.count > 0 ? String(parts[0]) : "unknown"
            self.result = result
            self.method = parts.count > 2 ? String(parts[2]) : "none"
        }
    }

    /// A clock stamp such as 2026-12-06T15:09:00Z. Anything else, including a vector, becomes "unknown".
    public static func auditLine(at: String, result: AuditResult, method: String) -> String {
        let clock = isClock(at) ? at : "unknown"
        let safeMethod = (method == "touchID" || method == "face" || method == "camera") ? method : "none"
        return "\(clock) \(result.rawValue) \(safeMethod)"
    }

    public static func clock(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    public static func message(for condition: CameraCondition) -> String {
        switch condition {
        case .lowLight: "The light is too low to see a face. Use Touch ID."
        case .tooFar: "Move closer, or use Touch ID."
        case .tooNear: "Move back a little, or use Touch ID."
        case .occluded: "The camera is covered. Use Touch ID."
        case .noCamera: "This Mac has no camera Zeus can use. Use Touch ID."
        case .permissionDenied: "Camera access is off. Use Touch ID."
        case .timeout: "That took too long. Use Touch ID."
        case .notYourFace: "That face does not match. Use Touch ID."
        }
    }

    public struct State: Equatable, Sendable {
        public var enabled: Bool
        public var killSwitch: Bool
        public var locked: Bool
        public var phase: Phase
        public var failures: Int
        public var sides: Sides
        public var audits: [Audit]
        public var cameraStopped: Bool
        public var presenceOwner: Bool?

        public init() {
            enabled = false
            killSwitch = false
            locked = false
            phase = .off
            failures = 0
            sides = .closed
            audits = []
            cameraStopped = false
            presenceOwner = nil
        }

        public func presentation(reduceMotion: Bool) -> Presentation {
            let status = statusLine
            let offer = offersFallback
            let canPrompt = enabled && !locked && offer && phase != .confirming && phase != .approved && phase != .off
            let canCancel = enabled && !locked && phase != .approved && phase != .off
            return Presentation(
                headline: Copy.headline,
                body: Copy.body,
                camera: Copy.camera,
                introductionAccessibility: Copy.introductionAccessibility,
                status: status.text,
                symbol: status.symbol,
                statusAccessibility: "Unlock approvals status: \(status.text)",
                primaryTitle: Copy.primary,
                primaryEnabled: canPrompt,
                cancelTitle: Copy.cancel,
                cancelEnabled: canCancel,
                offersLocalAuthentication: offer,
                motion: Motion.make(reduceMotion: reduceMotion))
        }

        private var offersFallback: Bool {
            guard enabled, !locked else { return false }
            switch phase {
            case .off, .unavailable, .locked: return false
            case .ready, .confirming, .cancelled, .failed: return true
            case .approved: return false
            }
        }

        private var statusLine: (text: String, symbol: String) {
            switch phase {
            case .off: return ("Off", "touchid")
            case .ready: return ("Ready for Touch ID", "touchid")
            case .confirming: return ("Confirm with Touch ID or your Apple Watch.", "touchid")
            case .approved: return ("Approved. The login screen stays with macOS.", "checkmark.circle")
            case .cancelled: return ("Cancelled. Nothing was approved.", "xmark.circle")
            case .unavailable: return ("This Mac has no Touch ID or Apple Watch for Zeus. Nothing was approved.", "exclamationmark.triangle")
            case .locked: return ("Too many tries. Approvals stay locked.", "lock")
            case .failed(let block):
                switch block {
                case .camera(let condition): return (BiometricUnlock.message(for: condition), symbol(for: condition))
                case .replay: return ("A photo or a screen is not you. Use Touch ID.", "photo")
                case .virtualCamera: return ("A virtual camera cannot approve. Use Touch ID.", "rectangle.on.rectangle")
                case .touchIDRefused: return ("Touch ID did not confirm. Nothing was approved.", "touchid")
                }
            }
        }

        private func symbol(for condition: CameraCondition) -> String {
            switch condition {
            case .lowLight: "sun.min"
            case .tooFar: "arrow.down.right.and.arrow.up.left"
            case .tooNear: "arrow.up.left.and.arrow.down.right"
            case .occluded, .noCamera: "video.slash"
            case .permissionDenied: "hand.raised"
            case .timeout: "clock"
            case .notYourFace: "person.crop.circle.badge.xmark"
            }
        }
    }

    public enum Event: Equatable, Sendable {
        case setEnabled(Bool)
        case killSwitch(Bool)
        case useTouchID
        case promptFinished(PromptOutcome, at: String)
        case camera(CameraCondition, at: String)
        case faceReading(genuineDistance: Float, impostorDistance: Float, measuredThreshold: Float?, replay: Bool, virtualCamera: Bool, at: String)
        case cancel
        case presence(owner: Bool)
    }

    public static func reduce(_ state: State, _ event: Event) -> (state: State, effects: [Effect]) {
        var state = state
        let effects = state.apply(event)
        return (state, effects)
    }
}

extension BiometricUnlock.State {
    fileprivate mutating func apply(_ event: BiometricUnlock.Event) -> [BiometricUnlock.Effect] {
        switch event {
        case .setEnabled(let on):
            enabled = on
            guard on else {
                phase = .off
                sides = .closed
                return []
            }
            phase = locked ? .locked : .ready
            if locked { sides = .closed }
            return []
        case .killSwitch(let on):
            killSwitch = on
            guard on else { return [] }
            cameraStopped = true
            return [.stopCamera]
        case .useTouchID:
            guard enabled, !locked else { return [] }
            switch phase {
            case .ready, .failed, .cancelled, .unavailable:
                phase = .confirming
                return [.promptTouchID]
            case .off, .confirming, .approved, .locked:
                return []
            }
        case .promptFinished(let outcome, let at):
            guard case .confirming = phase else { return [] }
            return finishPrompt(outcome, at: at)
        case .camera(let condition, let at):
            guard enabled, !locked else { return [] }
            if killSwitch {
                cameraStopped = true
                audits.append(BiometricUnlock.Audit(at: at, result: .refused, method: "camera"))
                return [.stopCamera]
            }
            return fail(method: "camera", at: at, block: .camera(condition))
        case .faceReading(let genuine, let impostor, let threshold, let replay, let virtualCamera, let at):
            return readFace(genuine: genuine, impostor: impostor, threshold: threshold, replay: replay, virtualCamera: virtualCamera, at: at)
        case .cancel:
            guard enabled, !locked else { return [] }
            switch phase {
            case .off, .approved: return []
            default:
                phase = .cancelled
                sides = .closed
                return []
            }
        case .presence(let owner):
            presenceOwner = owner
            return []
        }
    }

    private mutating func finishPrompt(_ outcome: BiometricUnlock.PromptOutcome, at: String) -> [BiometricUnlock.Effect] {
        switch outcome {
        case .approved:
            guard enabled, !locked else {
                phase = locked ? .locked : .off
                sides = .closed
                audits.append(BiometricUnlock.Audit(at: at, result: locked ? .locked : .refused, method: "touchID"))
                return []
            }
            phase = .approved
            sides = .cleared
            audits.append(BiometricUnlock.Audit(at: at, result: .allowed, method: "touchID"))
            return []
        case .refused:
            return fail(method: "touchID", at: at, block: .touchIDRefused)
        case .cancelled:
            phase = .cancelled
            sides = .closed
            audits.append(BiometricUnlock.Audit(at: at, result: .refused, method: "touchID"))
            return []
        case .unavailable:
            phase = .unavailable
            sides = .closed
            audits.append(BiometricUnlock.Audit(at: at, result: .refused, method: "touchID"))
            return []
        case .locked:
            locked = true
            phase = .locked
            sides = .closed
            audits.append(BiometricUnlock.Audit(at: at, result: .locked, method: "touchID"))
            return []
        }
    }

    private mutating func readFace(genuine: Float, impostor: Float, threshold: Float?, replay: Bool, virtualCamera: Bool, at: String) -> [BiometricUnlock.Effect] {
        guard enabled, !locked else { return [] }
        if killSwitch {
            cameraStopped = true
            audits.append(BiometricUnlock.Audit(at: at, result: .refused, method: "face"))
            return [.stopCamera]
        }
        let decision = FaceOrder.decide(genuineDistance: genuine, impostorDistance: impostor,
                                        measuredThreshold: threshold, replay: replay, virtualCamera: virtualCamera)
        if decision == .accept {
            phase = .approved
            sides = .cleared
            audits.append(BiometricUnlock.Audit(at: at, result: .allowed, method: "face"))
            return []
        }
        if replay { return fail(method: "face", at: at, block: .replay) }
        if virtualCamera { return fail(method: "face", at: at, block: .virtualCamera) }
        return fail(method: "face", at: at, block: .camera(.notYourFace))
    }

    private mutating func fail(method: String, at: String, block: BiometricUnlock.Block) -> [BiometricUnlock.Effect] {
        failures += 1
        sides = .closed
        if failures >= BiometricUnlock.failureLimit {
            locked = true
            phase = .locked
            audits.append(BiometricUnlock.Audit(at: at, result: .locked, method: method))
            return []
        }
        phase = .failed(block)
        let result: BiometricUnlock.AuditResult = block == .touchIDRefused ? .refused : .fallback
        audits.append(BiometricUnlock.Audit(at: at, result: result, method: method))
        return []
    }
}

extension BiometricUnlock {
    private static func isClock(_ value: String) -> Bool {
        guard (20...25).contains(value.count) else { return false }
        return value.allSatisfy { character in
            character.isNumber || character == "-" || character == ":" || character == "T" || character == "Z" || character == "+"
        }
    }
}

/// Cosine distance on caller-supplied vectors. Smaller is closer. This is not a measured error rate.
public enum FaceOrder {
    public enum Decision: Equatable, Sendable {
        case accept
        case refuse
    }

    public static func cosineDistance(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty, a.allSatisfy(\.isFinite), b.allSatisfy(\.isFinite) else { return .infinity }
        var dot: Float = 0
        var left: Float = 0
        var right: Float = 0
        for index in a.indices {
            dot += a[index] * b[index]
            left += a[index] * a[index]
            right += b[index] * b[index]
        }
        let scale = left.squareRoot() * right.squareRoot()
        guard scale.isFinite, scale > 0 else { return .infinity }
        let distance = 1 - (dot / scale)
        return distance.isFinite ? distance : .infinity
    }

    /// Accepts only a strictly nearer genuine distance inside a measured threshold, with the impostor outside it.
    /// A missing threshold, a tie, a replay, or a virtual camera refuses. A false accept is the worse error.
    public static func decide(genuineDistance: Float, impostorDistance: Float, measuredThreshold: Float?,
                              replay: Bool, virtualCamera: Bool) -> Decision {
        if replay || virtualCamera { return .refuse }
        guard let measuredThreshold, measuredThreshold.isFinite, measuredThreshold >= 0 else { return .refuse }
        guard genuineDistance.isFinite, impostorDistance.isFinite else { return .refuse }
        guard genuineDistance < impostorDistance else { return .refuse }
        guard genuineDistance <= measuredThreshold, impostorDistance > measuredThreshold else { return .refuse }
        return .accept
    }
}

/// Enrolment remembers only that Touch ID is ready. An image, a thumbnail, or an embedding does not decode.
public struct BiometricEnrollment: Equatable, Sendable, Codable {
    public var touchIDReady: Bool

    public init(touchIDReady: Bool) {
        self.touchIDReady = touchIDReady
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) {
            self.stringValue = stringValue
            intValue = nil
        }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        let names = Set(container.allKeys.map(\.stringValue))
        guard names == ["touchIDReady"] else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "An enrollment record holds only whether Touch ID is ready."))
        }
        guard let key = Key(stringValue: "touchIDReady") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Missing Touch ID flag."))
        }
        touchIDReady = try container.decode(Bool.self, forKey: key)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        guard let key = Key(stringValue: "touchIDReady") else { return }
        try container.encode(touchIDReady, forKey: key)
    }
}

/// The local approval path. The network and model closures are never called.
public enum BiometricUnlockPipeline {
    public struct LocalResult: Equatable, Sendable {
        public var enrollmentKeptAnImage: Bool
        public var face: FaceOrder.Decision
        public var offeredTouchID: Bool
        public var approved: Bool
        public var sidesMatch: Bool
        public var presenceRead: Bool
        public var presenceUnlocked: Bool
        public var finishedLocally: Bool
    }

    public static func run(network _: () throws -> Void, model _: () throws -> Void) -> LocalResult {
        let enrollment = BiometricEnrollment(touchIDReady: true)
        let encoded = (try? JSONEncoder().encode(enrollment)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        let face = FaceOrder.decide(genuineDistance: 0.05, impostorDistance: 0.9,
                                    measuredThreshold: BiometricUnlock.measuredFaceThreshold,
                                    replay: false, virtualCamera: false)
        var state = BiometricUnlock.State()
        state = BiometricUnlock.reduce(state, .setEnabled(true)).state
        state = BiometricUnlock.reduce(state, .faceReading(genuineDistance: 0.05, impostorDistance: 0.9,
                                                           measuredThreshold: BiometricUnlock.measuredFaceThreshold,
                                                           replay: false, virtualCamera: false,
                                                           at: "2026-12-06T15:00:00Z")).state
        let offered = state.presentation(reduceMotion: false).offersLocalAuthentication
        state = BiometricUnlock.reduce(state, .useTouchID).state
        state = BiometricUnlock.reduce(state, .promptFinished(.approved, at: "2026-12-06T15:00:01Z")).state
        let approved = state.sides == .cleared
        let sidesBeforePresence = state.sides
        state = BiometricUnlock.reduce(state, .presence(owner: true)).state
        return LocalResult(
            enrollmentKeptAnImage: encoded.contains("image") || encoded.contains("thumbnail") || encoded.contains("embedding"),
            face: face,
            offeredTouchID: offered,
            approved: approved && enrollment.touchIDReady,
            sidesMatch: state.sides.card == state.sides.terminal,
            presenceRead: state.presenceOwner == true,
            presenceUnlocked: state.sides != sidesBeforePresence,
            finishedLocally: true)
    }
}

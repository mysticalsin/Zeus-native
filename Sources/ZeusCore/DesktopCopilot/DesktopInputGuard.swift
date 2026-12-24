import Foundation

/// Pointer takeover thresholds, gamepad drift tolerance, early pause-overlap VAD,
/// custom gateway URL validation, and floating bar positioning math
/// (adapted from saadkamal/opensky input-guard.js, speech.js, gateway-url.js, providers.js, bar-bounds.js, MIT License).
public enum DesktopPointerTolerance: String, CaseIterable, Identifiable, Codable, Sendable {
    case sensitive
    case standard
    case controller

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sensitive: "Sensitive"
        case .standard: "Standard"
        case .controller: "Controller"
        }
    }

    public var detail: String {
        switch self {
        case .sensitive: "Pauses beyond 5 px during actions or 6 px while waiting for a model."
        case .standard: "Allows up to 10 px of pointer movement before pausing."
        case .controller: "Allows up to 16 px and follows slow gamepad drift up to 25 px/s (hard stop at 64 px)."
        }
    }

    /// The three limits are intentional and differ by sensitivity. While Zeus is acting between its own events
    /// (`actionLimitPixels`) Sensitive allows 5 pt, Standard 10 pt and Controller 16 pt. While Zeus waits for a
    /// model (`waitLimitPixels`) the floor is 6 pt, so Sensitive waits at 6, Standard at 10 and Controller at 16.
    /// Sensitive is slightly looser while waiting because a resting hand and trackpad noise are common there and
    /// nothing is being clicked. The detail text above states the same numbers.
    public var actionLimitPixels: Double {
        switch self {
        case .sensitive: 5
        case .standard: 10
        case .controller: 16
        }
    }

    public var waitLimitPixels: Double {
        max(6, actionLimitPixels)
    }

    public static func movedDuringAction(mode: DesktopPointerTolerance, expected: DesktopPoint, current: DesktopPoint) -> Bool {
        expected.distance(to: current) > mode.actionLimitPixels
    }
}

/// Tracks user pointer movement while waiting for a model decision.
/// Only `.controller` follows gradual stick drift (up to 25 logical px/s, capped at 150 ms per step, hard cap 64 px).
public struct DesktopMovementWatcher: Equatable, Sendable {
    public let mode: DesktopPointerTolerance
    private var origin: DesktopPoint?
    private var anchor: DesktopPoint?
    private var previousTimeMs: Double = 0

    public init(mode: DesktopPointerTolerance = .sensitive) {
        self.mode = mode
    }

    /// Returns `true` when pointer movement indicates the user took control.
    public mutating func observe(point: DesktopPoint, nowMs: Double) -> Bool {
        guard let origin, var anchor else {
            self.origin = point
            self.anchor = point
            self.previousTimeMs = nowMs
            return false
        }
        let offset = anchor.distance(to: point)
        if offset > mode.waitLimitPixels { return true }
        if mode == .controller {
            if origin.distance(to: point) > 64.0 { return true }
            // Allow up to 25 logical pixels per second (150 ms / 40 = 3.75 px max per sample).
            let elapsed = min(150.0, max(0.0, nowMs - previousTimeMs))
            previousTimeMs = nowMs
            let allowance = elapsed / 40.0
            let fraction = offset > 0 ? min(1.0, allowance / offset) : 0.0
            anchor = DesktopPoint(
                x: anchor.x + (point.x - anchor.x) * fraction,
                y: anchor.y + (point.y - anchor.y) * fraction
            )
            self.anchor = anchor
        }
        return false
    }
}

/// 20 ms PCM16 voice-activity & speculative early pause-overlap gate (adapted from OpenSky `speech.js`).
/// Starts local transcription 7 blocks (140 ms) before end-of-speech on clips up to 3 seconds long,
/// discarding immediately if speech resumes.
public struct DesktopEarlySpeechGate: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case started
        case discardEarlyTranscript
        case prepareAndSpeculate(pcmBytes: Data)
        case submit(pcmBytes: Data, hadEarlyAttempt: Bool)
    }

    public static let rmsThreshold: Double = 380.0
    public static let maxPrefixBlocks = 14
    public static let loudStartBlocks = 4
    public static let maxSpeculativeBlocks = 150 // 3.0 s at 20 ms/block
    public static let maxSpeculativeAttempts = 2
    public static let maxUtteranceBlocks = 1500 // 30.0 s at 20 ms/block

    public let sampleRate: Int
    public let pauseBlocks: Int
    public let allowsEarlyTranscription: Bool

    public private(set) var active = false
    public private(set) var hasPendingEarly = false
    public private(set) var earlyAttempts = 0
    private var parts: [Data] = []
    private var loudCount = 0
    private var quietCount = 0

    public var expectedBlockBytes: Int { sampleRate / 25 } // 20 ms * 2 bytes/sample

    public init(sampleRate: Int = 16_000, localTranscription: Bool = true) {
        self.sampleRate = sampleRate
        self.pauseBlocks = localTranscription ? 13 : 18
        self.allowsEarlyTranscription = localTranscription
    }

    public static func isLoudPCM16(_ data: Data) -> Bool {
        let sampleCount = data.count / 2
        guard sampleCount > 0 else { return false }
        var power: Double = 0
        data.withUnsafeBytes { raw in
            for i in 0..<sampleCount {
                let lo = UInt16(raw[i * 2])
                let hi = UInt16(raw[i * 2 + 1])
                let sample = Double(Int16(bitPattern: lo | (hi << 8)))
                power += sample * sample
            }
        }
        return power > Double(sampleCount) * rmsThreshold * rmsThreshold
    }

    public mutating func reset() {
        active = false
        hasPendingEarly = false
        earlyAttempts = 0
        parts.removeAll(keepingCapacity: true)
        loudCount = 0
        quietCount = 0
    }

    public mutating func push(pcm16Block data: Data) -> [Event] {
        guard data.count == expectedBlockBytes else { return [] }
        let loud = Self.isLoudPCM16(data)
        parts.append(data)
        var events: [Event] = []

        if !active {
            if parts.count > Self.maxPrefixBlocks {
                parts.removeFirst()
            }
            loudCount = loud ? (loudCount + 1) : 0
            if loudCount >= Self.loudStartBlocks {
                active = true
                events.append(.started)
            }
            return events
        }

        if loud && hasPendingEarly {
            hasPendingEarly = false
            events.append(.discardEarlyTranscript)
        }
        quietCount = loud ? 0 : (quietCount + 1)

        if quietCount == pauseBlocks - 7 {
            if allowsEarlyTranscription,
               parts.count <= Self.maxSpeculativeBlocks,
               earlyAttempts < Self.maxSpeculativeAttempts {
                earlyAttempts += 1
                hasPendingEarly = true
                events.append(.prepareAndSpeculate(pcmBytes: joinedPCM()))
            }
        }

        if quietCount >= pauseBlocks || parts.count >= Self.maxUtteranceBlocks {
            let hadEarly = hasPendingEarly
            let fullAudio = joinedPCM()
            reset()
            events.append(.submit(pcmBytes: fullAudio, hadEarlyAttempt: hadEarly))
        }
        return events
    }

    private func joinedPCM() -> Data {
        var combined = Data()
        combined.reserveCapacity(parts.reduce(0) { $0 + $1.count })
        for part in parts { combined.append(part) }
        return combined
    }
}

/// Validates OpenAI-compatible custom gateway URLs strictly (HTTPS remote, HTTP loopback only, no creds/query/fragment).
public enum DesktopGatewayURL {
    public enum ValidationError: Error, Equatable, Sendable, LocalizedError {
        case invalidFormat
        case remoteHTTPDisallowed
        case repeatedChatCompletionsPath

        public var errorDescription: String? {
            switch self {
            case .invalidFormat:
                "Enter a base URL like https://gateway.example.com/v1 without credentials, a query or a fragment."
            case .remoteHTTPDisallowed:
                "Use HTTPS for remote gateways. HTTP is only allowed on this computer."
            case .repeatedChatCompletionsPath:
                "Enter the base URL without repeated /chat/completions paths."
            }
        }
    }

    private static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]"]

    public static func normalize(_ raw: String) throws -> String {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { throw ValidationError.invalidFormat }
        let lower = input.lowercased()
        guard (lower.hasPrefix("https://") || lower.hasPrefix("http://")),
              !input.contains(where: { $0.isWhitespace || $0 == "\\" || $0 == "?" || $0 == "#" }),
              let components = URLComponents(string: input),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else {
            throw ValidationError.invalidFormat
        }
        if scheme == "http" && !loopbackHosts.contains(host.lowercased()) {
            throw ValidationError.remoteHTTPDisallowed
        }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix("/chat/completions") {
            path = String(path.dropLast("/chat/completions".count))
            while path.hasSuffix("/") { path.removeLast() }
        }
        if path.hasSuffix("/chat/completions") {
            throw ValidationError.repeatedChatCompletionsPath
        }
        let formattedHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        let portSegment = components.port.map { ":\($0)" } ?? ""
        return "\(scheme)://\(formattedHost)\(portSegment)\(path)"
    }
}

/// Supported Desktop Copilot backend connections inside Zeus.
public enum DesktopCopilotConnection: String, CaseIterable, Identifiable, Codable, Sendable {
    case zeusBrain = "zeus_brain"
    case geminiLive = "gemini_live"
    case openAILive = "openai_live"
    case openRouter = "openrouter"
    case vercelGateway = "vercel"
    case customGateway = "custom"
    case ollamaVision = "ollama"
    case lmStudio = "studio"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .zeusBrain: "Zeus default AI"
        case .geminiLive: "Gemini Live (Streaming)"
        case .openAILive: "OpenAI Realtime (Streaming)"
        case .openRouter: "OpenRouter Vision"
        case .vercelGateway: "Vercel AI Gateway"
        case .customGateway: "OpenAI-compatible API"
        case .ollamaVision: "Ollama (Local Vision)"
        case .lmStudio: "LM Studio / Local Server"
        }
    }

    public var isLocal: Bool {
        self == .ollamaVision || self == .lmStudio
    }

    public var isLiveStreaming: Bool {
        self == .geminiLive || self == .openAILive
    }
}

/// Cross-provider API key mismatch guards & custom URL-bound secret packing.
public enum DesktopCredentialValidator {
    public static func validateKey(_ key: String, for connection: DesktopCopilotConnection) -> String? {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        switch connection {
        case .openRouter:
            if trimmed.hasPrefix("vck_") || trimmed.hasPrefix("vck-") {
                return "Choose Vercel AI Gateway for this key."
            }
            if !trimmed.hasPrefix("sk-or-") {
                return "Use an OpenRouter key beginning with sk-or-."
            }
        case .vercelGateway:
            if trimmed.hasPrefix("sk-") || trimmed.hasPrefix("AIza") || trimmed.hasPrefix("AQ.") || trimmed.hasPrefix("vcp_") {
                return "Use a Vercel AI Gateway API key."
            }
        case .openAILive:
            if trimmed.hasPrefix("sk-or-") { return "Choose OpenRouter for this key." }
            if trimmed.hasPrefix("vck_") || trimmed.hasPrefix("vck-") { return "Choose Vercel AI Gateway for this key." }
            if trimmed.hasPrefix("AIza") || trimmed.hasPrefix("AQ.") { return "Choose Gemini Live for this key." }
        case .geminiLive:
            if trimmed.hasPrefix("sk-") { return "Use a Gemini API key from Google AI Studio." }
            if trimmed.hasPrefix("vck_") || trimmed.hasPrefix("vck-") { return "Choose Vercel AI Gateway for this key." }
        case .customGateway, .zeusBrain, .ollamaVision, .lmStudio:
            break
        }
        return nil
    }

    public static func packCustomSecret(baseURL: String, key: String) -> String {
        "\(baseURL)\n\(key)"
    }

    public static func unpackCustomSecret(_ stored: String, expectedBaseURL: String) -> String? {
        let prefix = "\(expectedBaseURL)\n"
        guard stored.hasPrefix(prefix) else { return nil }
        let key = String(stored.dropFirst(prefix.count))
        return key.isEmpty ? nil : key
    }

    /// Rejects Ollama cloud-tagged models so local vision never silently leaves the computer.
    public static func isLocalOllamaModel(_ model: String) -> Bool {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 160 else { return false }
        let cloudRegex = try? NSRegularExpression(pattern: #"(?:^|[-:/.])cloud(?:$|[:/.-])"#, options: [.caseInsensitive])
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return cloudRegex?.firstMatch(in: trimmed, range: range) == nil
    }
}

/// Anchor-preserving floating Copilot bar layout (adapted from OpenSky `bar-bounds.js`).
public struct DesktopBarBounds: Equatable, Sendable {
    public static let compactWidth: Double = 380
    public static let compactHeight: Double = 60
    public static let expandedWidth: Double = 460
    public static let maxHeight: Double = 520

    public private(set) var centerX: Double?
    public private(set) var topY: Double?
    public private(set) var last: DesktopRect?

    public init() {}

    public mutating func place(workArea: DesktopRect, current: DesktopRect?, height: Double, expanded: Bool = false) -> DesktopRect {
        let width = min(workArea.width, expanded ? Self.expandedWidth : Self.compactWidth)
        let clampedHeight = min(workArea.height, Self.maxHeight, max(Self.compactHeight, ceil(height)))
        if let current {
            if last == nil || current.x != last?.x || current.y != last?.y {
                centerX = current.x + current.width / 2.0
                topY = current.y
            }
        } else {
            centerX = workArea.x + workArea.width / 2.0
            topY = workArea.y + 16.0
        }
        let targetCenter = centerX ?? (workArea.x + workArea.width / 2.0)
        let targetTop = topY ?? (workArea.y + 16.0)
        let x = max(workArea.x, min((targetCenter - width / 2.0).rounded(), workArea.x + workArea.width - width))
        let y = max(workArea.y, min(targetTop, workArea.y + workArea.height - clampedHeight))
        let rect = DesktopRect(x: x, y: y, width: width, height: clampedHeight)
        last = rect
        return rect
    }
}

// MARK: - Typing chunks, review floor, input policy, takeover and Escape (L3)

/// Splits text into pieces for `keyboardSetUnicodeString`: at most `maxUnits` UTF-16 units each, and never inside
/// an extended grapheme cluster, so an emoji family, a flag or a letter with stacked marks always arrives whole.
public enum DesktopTextChunker {
    /// The same ceiling Drive's typing uses (`TypePieceSafety.maxUnits`).
    public static let maxUnits = TypePieceSafety.maxUnits

    /// `nil` when a single grapheme cluster is longer than `maxUnits` (stacked-mark spam): it cannot be typed
    /// whole, and splitting it would change what appears on screen, so the caller refuses the text.
    public static func chunks(_ text: String, maxUnits: Int = DesktopTextChunker.maxUnits) -> [String]? {
        var out: [String] = []
        var current = ""
        var currentUnits = 0
        for character in text {
            let units = character.utf16.count
            if units > maxUnits { return nil }
            if currentUnits + units > maxUnits {
                out.append(current)
                current = ""
                currentUnits = 0
            }
            current.append(character)
            currentUnits += units
        }
        if !current.isEmpty { out.append(current) }
        return out
    }
}

/// The review floor with `drag` on it. `DesktopActionGuardPolicy` keeps deciding every other action; a drag
/// holds a button down across several events, so it is reviewed whatever its source and whatever `localOnly` says.
public enum DesktopReviewFloor {
    public static func needsReview(_ step: DesktopActionStep) -> Bool {
        step.action.isAlwaysReviewed || DesktopActionGuardPolicy.needsReview(step)
    }

    public static func runsWithoutReview(steps: [DesktopActionStep]) -> Bool {
        steps.allSatisfy { !needsReview($0) }
    }
}

/// The kill flag. One atomic bit that a stop sets from wherever it is detected (an event-tap callback, a button,
/// the agent), and that the poster reads before every post. Nothing else has to hop threads for a stop to bite.
public final class DesktopKillFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var tripped = false

    public init() {}

    public var isTripped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return tripped
    }

    public func trip() {
        lock.lock()
        tripped = true
        lock.unlock()
    }

    public func reset() {
        lock.lock()
        tripped = false
        lock.unlock()
    }
}

/// What kind of input an event is, for the poster's policy. Values only, so the policy is testable on its own.
public enum DesktopInputClass: Equatable, Sendable {
    case pointerMove, pointerDown, pointerDrag, pointerUp, click, scroll
    case key, text
    /// The Escape Zeus sends just before it lets go of a button it holds, so an aborted drag is cancelled and
    /// not dropped. Like a release it undoes something Zeus did, so a kill flag, Drive or secure input do not
    /// hold it back; it is only allowed while a button is held.
    case abortKey

    /// Events that type: the ones secure event input exists to protect.
    public var types: Bool {
        switch self {
        case .key, .text: true
        default: false
        }
    }
}

public enum DesktopInputRefusal: Error, Equatable, Sendable, LocalizedError {
    case killed
    case driveRunning
    case secureInput
    case noButtonHeld
    case oversizedText

    public var errorDescription: String? {
        switch self {
        case .killed: "Stopped."
        case .driveRunning: "Zeus is already driving your Mac. Stop that first."
        case .secureInput: "Stopped before typing: another app is reading a password."
        case .noButtonHeld: "No mouse button is held, so there is nothing to drag or release."
        case .oversizedText: "That text piece is too long to type safely."
        }
    }
}

public enum DesktopInputPolicy {
    /// Why an event must not be posted, or `nil` when it may be. Order: kill flag, Drive, secure input.
    /// A release is the exception: it undoes something Zeus did, so a kill or Drive cannot hold it back, but it is
    /// only allowed for a button that is actually held.
    public static func refusal(
        for input: DesktopInputClass,
        killed: Bool,
        secureInput: Bool,
        driveRunning: Bool,
        buttonHeld: Bool
    ) -> DesktopInputRefusal? {
        if input == .pointerUp || input == .abortKey { return buttonHeld ? nil : .noButtonHeld }
        if killed { return .killed }
        if driveRunning { return .driveRunning }
        if input.types && secureInput { return .secureInput }
        if input == .pointerDrag && !buttonHeld { return .noButtonHeld }
        return nil
    }
}

// MARK: Takeover and stop

public enum DesktopTakeoverReason: String, Equatable, Sendable {
    case pointerMoved
    case click
    case key
    case scroll
}

/// One input the listen-only tap saw. `userData` is the event's `eventSourceUserData`, so Zeus's own events can
/// be told apart from a person's.
public enum DesktopObservedInput: Equatable, Sendable {
    case mouseMoved(to: DesktopPoint, userData: Int64?)
    case mouseButton(at: DesktopPoint, userData: Int64?)
    case key(code: Int, aimedAtZeusPanel: Bool, userData: Int64?)
    /// A scroll that moves something. `isMomentum` is the coasting tail after the fingers left the trackpad.
    case scroll(userData: Int64?, isMomentum: Bool)
}

/// Decides whether an observed input means the person took control. The first real pointer move over the limit
/// (6 pt in Sensitive, 10 in Standard, 16 in Controller: `DesktopPointerTolerance.waitLimitPixels`), any click,
/// or any key that is not aimed at a Zeus panel. Events Zeus posted itself never count, and its own pointer
/// moves relocate the anchor. Controller keeps the drift-following the pointer poll had: a slow stick drift
/// (up to 25 pt/s, hard stop at 64 pt from where it started) moves the anchor along instead of tripping.
public struct DesktopTakeoverClassifier: Equatable, Sendable {
    public static let escapeKeyCode = 53

    public let mode: DesktopPointerTolerance
    private var origin: DesktopPoint?
    private var anchor: DesktopPoint?
    private var previousTimeMs: Double

    public init(mode: DesktopPointerTolerance = .sensitive, initialPointer: DesktopPoint?, atMs: Double = 0) {
        self.mode = mode
        self.origin = initialPointer
        self.anchor = initialPointer
        self.previousTimeMs = atMs
    }

    public mutating func observe(_ input: DesktopObservedInput, atMs: Double? = nil) -> DesktopTakeoverReason? {
        switch input {
        case .mouseMoved(let point, let userData):
            if DriveInputAttribution.isOwnEvent(userData: userData) {
                origin = point
                anchor = point
                if let atMs { previousTimeMs = atMs }
                return nil
            }
            guard let anchor, let origin else {
                self.origin = point
                self.anchor = point
                if let atMs { previousTimeMs = atMs }
                return nil
            }
            let offset = anchor.distance(to: point)
            if offset > mode.waitLimitPixels { return .pointerMoved }
            if mode == .controller {
                if origin.distance(to: point) > 64.0 { return .pointerMoved }
                // Up to 25 pt/s of drift (150 ms / 40 = 3.75 pt per sample at most).
                let elapsed = atMs.map { min(150.0, max(0.0, $0 - previousTimeMs)) } ?? 0
                if let atMs { previousTimeMs = atMs }
                let allowance = elapsed / 40.0
                let fraction = offset > 0 ? min(1.0, allowance / offset) : 0.0
                self.anchor = DesktopPoint(
                    x: anchor.x + (point.x - anchor.x) * fraction,
                    y: anchor.y + (point.y - anchor.y) * fraction
                )
            }
            return nil
        case .mouseButton(_, let userData):
            return DriveInputAttribution.isOwnEvent(userData: userData) ? nil : .click
        case .key(let code, let aimedAtZeusPanel, let userData):
            if DriveInputAttribution.isOwnEvent(userData: userData) || aimedAtZeusPanel { return nil }
            // Escape is the stop gesture and has its own tracker; it is not a person taking the keyboard.
            return code == Self.escapeKeyCode ? nil : .key
        case .scroll(let userData, let isMomentum):
            // Momentum never counts: a gesture begun during the run was already seen by its first event, so
            // coasting that arrives on its own belongs to a scroll begun before the run (or before a review).
            return DriveInputAttribution.isOwnEvent(userData: userData) || isMomentum ? nil : .scroll
        }
    }
}

/// Where takeover is read from while a run waits: the listen-only event tap when the system gives one, or the
/// old pointer poll when it does not. Pure, so the choice is testable without a permission prompt.
public enum DesktopTakeoverSource: Equatable, Sendable {
    case eventTap
    case pointerPoll

    /// Creating an event tap without a granted permission makes the system ask for it. Zeus only tries the tap
    /// when Input Monitoring or Accessibility is already granted, so arming a monitor can never raise a prompt.
    public static func canTryTap(listenEventAccess: Bool, accessibilityTrusted: Bool) -> Bool {
        listenEventAccess || accessibilityTrusted
    }

    public static func select(tapStarted: Bool) -> DesktopTakeoverSource {
        tapStarted ? .eventTap : .pointerPoll
    }
}

public enum DesktopStopSource: String, Equatable, Sendable {
    case user, escape, button, voice, shortcut, takeover
}

/// Where a run stands after a stop or a takeover, for the Live shell to show ("You have control", Resume, Stop).
public enum DesktopTakeoverState: Equatable, Sendable {
    case none
    case tookControl(DesktopTakeoverReason)
    case stopped
}

/// Escape while Zeus acts. A run that is active consumes Escape and stops on the second press within a second;
/// an open review card is cancelled by a single press; the Copilot bar keeps its press-twice-to-hide.
public struct DesktopEscapeTracker: Equatable, Sendable {
    public static let doublePressWindowMs = 1_000.0

    public enum Outcome: Equatable, Sendable {
        case passThrough
        case cancelReview
        case armStop
        case stop
        case showHideHint
        case hideBar
        /// An Escape right after a stop: Zeus keeps it, so it never reaches the front app.
        case swallow

        public var consumed: Bool { self != .passThrough }
    }

    private var lastPressMs: Double?
    /// Set by a stop. Outlives `reset()`: the run ends at once, the person's fingers do not.
    private var holdUntilMs: Double?

    public init() {}

    public mutating func reset() { lastPressMs = nil }

    public func isHolding(atMs: Double) -> Bool { holdUntilMs.map { atMs <= $0 } ?? false }

    public mutating func press(atMs: Double, runActive: Bool, reviewOpen: Bool, barIsKey: Bool) -> Outcome {
        if reviewOpen {
            lastPressMs = nil
            return .cancelReview
        }
        guard runActive || barIsKey else {
            lastPressMs = nil
            return isHolding(atMs: atMs) ? .swallow : .passThrough
        }
        let isSecondPress = lastPressMs.map { atMs - $0 <= Self.doublePressWindowMs && atMs >= $0 } ?? false
        if isSecondPress {
            lastPressMs = nil
            if runActive { holdUntilMs = atMs + Self.doublePressWindowMs }
            return runActive ? .stop : .hideBar
        }
        lastPressMs = atMs
        return runActive ? .armStop : .showHideHint
    }
}

/// What the Escape tap saw, handed from the tap's own thread to the main actor. `eventMs` is when the key
/// happened; `acknowledgedAtMs` is when the kill flag was set (only for a stop).
public struct DesktopEscapeReport: Equatable, Sendable {
    public let outcome: DesktopEscapeTracker.Outcome
    public let eventMs: Double
    public let acknowledgedAtMs: Double?

    public init(outcome: DesktopEscapeTracker.Outcome, eventMs: Double, acknowledgedAtMs: Double?) {
        self.outcome = outcome
        self.eventMs = eventMs
        self.acknowledgedAtMs = acknowledgedAtMs
    }
}

/// The state the active Escape tap reads from its own thread, with no main-actor hop: whether a desktop run is
/// active, whether a review card is open, and the two-presses-to-stop memory. A lock guards all of it.
public final class DesktopEscapeState: @unchecked Sendable {
    private let lock = NSLock()
    private var tracker = DesktopEscapeTracker()
    private var activeFlag = false
    private var reviewFlag = false

    public init() {}

    public var runActive: Bool {
        get { lock.withLock { activeFlag } }
        set {
            lock.withLock {
                // A run that starts or ends forgets a half-finished double press.
                if activeFlag != newValue { tracker.reset() }
                activeFlag = newValue
            }
        }
    }

    public var reviewOpen: Bool {
        get { lock.withLock { reviewFlag } }
        set { lock.withLock { reviewFlag = newValue } }
    }

    public func isHolding(atMs: Double) -> Bool { lock.withLock { tracker.isHolding(atMs: atMs) } }

    /// One Escape press. `.passThrough` means the key is not Zeus's and must reach the app.
    public func press(atMs: Double) -> DesktopEscapeTracker.Outcome {
        lock.withLock { tracker.press(atMs: atMs, runActive: activeFlag, reviewOpen: reviewFlag, barIsKey: false) }
    }
}

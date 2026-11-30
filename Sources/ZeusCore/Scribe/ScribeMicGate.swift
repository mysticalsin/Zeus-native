import Foundation

public enum ScribeMicDropReason: Hashable, Sendable {
    case muted
    case muteUnknown
}

public enum ScribeRouteDecision: Equatable, Sendable {
    case deliver
    case dropMicrophone(ScribeMicDropReason)
}

/// Pure mute policy. System audio is independent of mute; microphone audio flows only when unmuted.
public struct ScribeMicGate: Sendable, Equatable {
    public init() {}

    public func route(_ frame: ScribeAudioFrame, mute: ScribeMuteState) -> ScribeRouteDecision {
        switch frame.source {
        case .system:
            return .deliver
        case .microphone:
            switch mute {
            case .unmuted: return .deliver
            case .muted: return .dropMicrophone(.muted)
            case .unknown: return .dropMicrophone(.muteUnknown)
            }
        }
    }

    /// Words for a microphone frame. A system frame stays quiet, the same branch
    /// `route` takes without reading mute. The app name is not an argument.
    public static func routeReadout(source: ScribeAudioSource, mute: ScribeMuteState, note: String = "") -> String {
        ScribeMicGateReadout.title(source: source, mute: mute, note: note)
    }
}

public enum ScribeRouteOutcome: Equatable, Sendable {
    case delivered
    case droppedMicrophone(ScribeMicDropReason)
    case droppedStale
}

public struct ScribeRouterCounters: Equatable, Sendable {
    public var deliveredMicrophone = 0
    public var deliveredSystem = 0
    public var droppedMicrophoneMuted = 0
    public var droppedMicrophoneUnknown = 0
    public var droppedStale = 0
    public var storeFailures = 0

    public init() {}

    public var droppedMicrophone: Int { droppedMicrophoneMuted + droppedMicrophoneUnknown }
}

/// Applies the session check and the mic gate BEFORE any sink is called, so a dropped frame
/// never reaches storage or speech recognition.
public final class ScribeFrameRouter: @unchecked Sendable {
    private let muteSource: any ScribeMicMuteSource
    private let store: any ScribeFrameStore
    private let transcriber: any ScribeTranscriber
    private let gate: ScribeMicGate
    private let lock = NSLock()
    private var activeSession: ScribeSessionID?
    private var admissionClosed = false
    private var storedCounters = ScribeRouterCounters()

    public init(
        session: ScribeSessionID?,
        muteSource: any ScribeMicMuteSource,
        store: any ScribeFrameStore,
        transcriber: any ScribeTranscriber,
        gate: ScribeMicGate = ScribeMicGate()
    ) {
        self.activeSession = session
        self.muteSource = muteSource
        self.store = store
        self.transcriber = transcriber
        self.gate = gate
    }

    public var counters: ScribeRouterCounters {
        lock.withLock { storedCounters }
    }

    /// With no active session every frame is stale (fail closed). Waits for any in-flight delivery;
    /// once it returns, no frame of the previous session can reach a sink. Switching to a different
    /// session reopens admission after `finish()`. Must not be called from a sink.
    public func setActiveSession(_ session: ScribeSessionID?) {
        lock.lock()
        defer { lock.unlock() }
        if session != activeSession { admissionClosed = false }
        activeSession = session
    }

    /// Validation, mute read, delivery to both sinks and counter updates all happen under one lock,
    /// so `setActiveSession` and `finish` can never interleave with a frame already admitted.
    /// Sinks and the mute source are called while the lock is held: they must not call back into
    /// this router (that would deadlock).
    @discardableResult
    public func route(_ frame: ScribeAudioFrame) -> ScribeRouteOutcome {
        lock.lock()
        defer { lock.unlock() }

        guard !admissionClosed, let active = activeSession, active == frame.session else {
            storedCounters.droppedStale += 1
            return .droppedStale
        }

        // Mute is read per frame, and only for microphone frames.
        let mute: ScribeMuteState = frame.source == .microphone ? muteSource.currentMuteState() : .unmuted
        let decision = gate.route(frame, mute: mute)
        if case .dropMicrophone(let reason) = decision {
            switch reason {
            case .muted: storedCounters.droppedMicrophoneMuted += 1
            case .muteUnknown: storedCounters.droppedMicrophoneUnknown += 1
            }
            return .droppedMicrophone(reason)
        }

        do {
            try store.store(frame)
        } catch {
            storedCounters.storeFailures += 1
        }
        transcriber.ingest(frame)
        switch frame.source {
        case .microphone: storedCounters.deliveredMicrophone += 1
        case .system: storedCounters.deliveredSystem += 1
        }
        return .delivered
    }

    /// Closes admission for the active session, waits for any in-flight delivery (the lock), then
    /// tells the transcriber no more frames are coming. Frames after this are dropped as stale.
    /// Idempotent: the transcriber is told once. Must not be called from a sink.
    public func finish() {
        lock.lock()
        defer { lock.unlock() }
        guard !admissionClosed, let active = activeSession else { return }
        admissionClosed = true
        transcriber.finish(session: active)
    }
}

/// Words for a microphone frame the gate already classified.
///
/// A system frame stays quiet. An unmuted microphone speaks first, then a muted
/// microphone, then a mute that could not be read. The app name is not an argument.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum ScribeMicGateReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    /// Empty when the frame is not a microphone. Otherwise the mute word, then the trimmed note when it is not empty.
    public static func title(source: ScribeAudioSource, mute: ScribeMuteState, note: String) -> String {
        guard source == .microphone else { return "" }
        let head: String
        switch mute {
        case .unmuted:
            head = "Open"
        case .muted:
            head = "Muted"
        case .unknown:
            head = "Unknown"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

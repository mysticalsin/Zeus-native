import Foundation

/// Identity of one Scribe listening session. Every frame, command and transcript segment carries one,
/// so late work from a replaced or cancelled session can be recognised and dropped.
public struct ScribeSessionID: Hashable, Sendable {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

public enum ScribeAudioSource: Hashable, Sendable {
    case microphone
    case system
}

public enum ScribeMuteState: Hashable, Sendable {
    case unmuted
    case muted
    /// The mute state could not be read. Treated as muted by the gate (fail closed).
    case unknown
}

public enum ScribeCallApp: Hashable, Sendable {
    case teams
    case zoom
    case meet
    case other(String)
}

public struct ScribeAudioFrame: Sendable, Equatable {
    public var session: ScribeSessionID
    public var source: ScribeAudioSource
    public var sequence: UInt64
    public var hostTime: TimeInterval
    public var sampleCount: Int
    public var payload: Data

    public init(
        session: ScribeSessionID,
        source: ScribeAudioSource,
        sequence: UInt64,
        hostTime: TimeInterval,
        sampleCount: Int,
        payload: Data
    ) {
        self.session = session
        self.source = source
        self.sequence = sequence
        self.hostTime = hostTime
        self.sampleCount = sampleCount
        self.payload = payload
    }
}

/// The recording boundary is the capture acknowledgement, after both audio sources have started.
/// Startup/permission buffers must never be replayed as if they were part of the meeting. An unknown
/// timestamp cannot prove that a block belongs after this boundary, so it is withheld too.
public enum ScribeCaptureWindow {
    public static func admits(start: TimeInterval?, duration: TimeInterval, acknowledgedAt: TimeInterval?) -> Bool {
        guard let start, let acknowledgedAt,
              start.isFinite, acknowledgedAt.isFinite, duration.isFinite, duration > 0 else { return false }
        return start >= acknowledgedAt
    }

    /// Words for a block this window already judged. The session id is not an argument.
    public static func readout(start: TimeInterval?, duration: TimeInterval,
                               acknowledgedAt: TimeInterval?, note: String = "") -> String {
        ScribeCaptureReadout.title(start: start, duration: duration, acknowledgedAt: acknowledgedAt, note: note)
    }
}

/// Facts reported by a capture provider. The session machine only moves on these, never on timers.
public enum ScribeCaptureEvent: Sendable {
    case captureAcknowledged(ScribeSessionID)
    case captureEnded(ScribeSessionID)
    case failed(ScribeSessionID, any Error)
}

/// Reports whether the user's microphone is muted in the call app. Read once per microphone frame.
public protocol ScribeMicMuteSource: Sendable {
    func currentMuteState() -> ScribeMuteState
}

/// Durable sink for audio frames. Only frames that passed the gate are ever offered to it.
public protocol ScribeFrameStore: Sendable {
    func store(_ frame: ScribeAudioFrame) throws
}

/// Speech recognition sink. Only frames that passed the gate are ever offered to it.
public protocol ScribeTranscriber: Sendable {
    func ingest(_ frame: ScribeAudioFrame)
    func finish(session: ScribeSessionID)
}

/// Source of frames and capture lifecycle events. Real implementations live in the app target.
public protocol ScribeCaptureProvider: Sendable {
    func start(
        session: ScribeSessionID,
        frames: @escaping @Sendable (ScribeAudioFrame) -> Void,
        events: @escaping @Sendable (ScribeCaptureEvent) -> Void
    )
    func stop(session: ScribeSessionID)
}

/// Words for a block the capture window already judged.
///
/// A block that cannot be proved stays quiet. A block that starts before the
/// acknowledgement is held. A block at or after it is in the meeting. The session
/// id is not an argument. A note is trimmed to space, tab, newline, carriage return,
/// and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum ScribeCaptureReadout {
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

    /// Empty when the window cannot prove the block. Otherwise Held or In, then the trimmed note.
    public static func title(start: TimeInterval?, duration: TimeInterval, acknowledgedAt: TimeInterval?, note: String) -> String {
        guard let start, let acknowledgedAt,
              start.isFinite, acknowledgedAt.isFinite, duration.isFinite, duration > 0 else { return "" }
        let head = start >= acknowledgedAt ? "In" : "Held"
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

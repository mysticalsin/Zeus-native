import Foundation

/// A physical close or open of the Mac. Close is lid close, a power button that sleeps or locks
/// the display, or a session lock. Open is wake, unlock, or lid open.
public enum ChimeEvent: String, CaseIterable, Sendable, Equatable {
    case close
    case open
}

/// One system notice the chime watcher can see. Several notices arrive for a single physical event.
public enum ChimeSignal: String, Sendable, Equatable {
    case willSleep
    case didWake
    case screensDidSleep
    case screensDidWake
    case sessionLocked
    case sessionUnlocked
    case willPowerOff

    public var event: ChimeEvent? {
        switch self {
        case .willSleep, .screensDidSleep, .sessionLocked: .close
        case .didWake, .screensDidWake, .sessionUnlocked: .open
        case .willPowerOff: nil
        }
    }
}

/// What the watcher should do with the audio it already has loaded.
public enum ChimeCommand: Sendable, Equatable {
    /// Start this chime now. The first notice of a cluster is the one that plays.
    case play(ChimeEvent)
    /// A shutdown or restart arrived while a close chime was starting. Stop it.
    case cancel
    case none
}

/// Collapses the cluster of sleep, display, and lock notices into one chime.
///
/// The watcher stays quiet until `arm`, so launching Zeus never plays a chime for the session
/// that is already open. `willPowerOff` latches shutdown: that cluster settles to silence.
public struct ChimeDebouncer: Sendable {
    /// Notices for one lid close or wake arrive together, well inside this window.
    public static let clusterWindow: TimeInterval = 1

    private var armed = false
    private var poweringOff = false
    private var powerOffAt: TimeInterval?
    private var lastPlay: (event: ChimeEvent, at: TimeInterval)?
    private var closeStartedAt: TimeInterval?

    public init() {}

    /// Begin accepting notices. Arming itself plays nothing.
    public mutating func arm() {
        armed = true
    }

    public mutating func receive(_ signal: ChimeSignal, at time: TimeInterval) -> ChimeCommand {
        guard armed else { return .none }
        if signal == .willPowerOff {
            poweringOff = true
            powerOffAt = time
            if let started = closeStartedAt, time >= started, time - started <= Self.clusterWindow {
                closeStartedAt = nil
                lastPlay = nil
                return .cancel
            }
            return .none
        }
        if poweringOff {
            // A wake means the Mac came back. A notice after the cluster means shutdown was cancelled
            // and this process is still here. Either one clears the latch.
            let woke = signal.event == .open
            let cancelled = powerOffAt.map { time >= $0 && time - $0 > Self.clusterWindow } ?? false
            if woke || cancelled {
                poweringOff = false
                powerOffAt = nil
            } else {
                return .none
            }
        }
        guard let event = signal.event else { return .none }
        if let previous = lastPlay, previous.event == event, time >= previous.at, time - previous.at <= Self.clusterWindow {
            return .none
        }
        lastPlay = (event, time)
        closeStartedAt = event == .close ? time : nil
        return .play(event)
    }

    /// The chime that is still sounding after the notices, once a cancel has been applied.
    public static func settled(_ commands: [ChimeCommand]) -> ChimeEvent? {
        var playing: ChimeEvent?
        for command in commands {
            switch command {
            case .play(let event): playing = event
            case .cancel: playing = nil
            case .none: break
            }
        }
        return playing
    }
}

/// Whether a chime may start. Focus is a separate input so this stays free of system frameworks.
public enum ChimePlaybackGate {
    /// Sound feedback off, a meeting, or an unknown Focus state keeps the chime quiet.
    /// Focus suppresses only when it is known to be on. The caller must not ask for Focus permission.
    public static func allows(enabled: Bool, focusActive: Bool, soundFeedback: Bool = true, meeting: Bool = false, focusKnown: Bool = true) -> Bool {
        guard enabled, soundFeedback, !meeting, focusKnown else { return false }
        return !focusActive
    }

    /// Words for whether this chime may start. A device name is not an argument.
    /// A disabled chime stays quiet, the same gate `allows` uses for `enabled`.
    public static func playbackReadout(enabled: Bool, focusActive: Bool, soundFeedback: Bool = true, meeting: Bool = false, focusKnown: Bool = true, note: String = "") -> String {
        ChimePlaybackReadout.title(enabled: enabled, focusActive: focusActive, soundFeedback: soundFeedback, meeting: meeting, focusKnown: focusKnown, note: note)
    }
}

/// Words for whether a chime may start.
///
/// A disabled chime stays quiet. Sound feedback off speaks first, then a meeting,
/// then an unknown Focus state, then an active Focus. A chime that may start says Play.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum ChimePlaybackReadout {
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

    /// Empty when chimes are disabled. Otherwise the reason, then the trimmed note when it is not empty.
    public static func title(enabled: Bool, focusActive: Bool, soundFeedback: Bool, meeting: Bool, focusKnown: Bool, note: String) -> String {
        guard enabled else { return "" }
        let head: String
        if !soundFeedback {
            head = "Quiet"
        } else if meeting {
            head = "Meeting"
        } else if !focusKnown {
            head = "Unknown"
        } else if focusActive {
            head = "Focus"
        } else {
            head = "Play"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

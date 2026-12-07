import Foundation

/// Right Option press-and-hold: the bar appears at the key-down, and listening starts once that hold is still alone.
///
/// Right Option types accents, so a letter inside `listenConfirm` never opens the microphone. That window is
/// `VoiceKey.secondKeyConfirm`. The bar does not wait for it. A hold that is still alone when the window ends listens.
/// A letter that is down with the key, including one that was down on the first event, keeps the bar down
/// until Right Option itself is up.
public struct RightOptionHold: Equatable, Sendable {
    /// Carbon virtual key code for the right Option key.
    public static let rightKeyCode: UInt16 = 61
    /// The bar is requested in the same turn as the key-down. It does not wait out the typing window.
    public static let appearLatency: TimeInterval = 0
    /// How long Right Option must stay alone before the microphone opens. A letter inside this time is typing.
    public static var listenConfirm: TimeInterval { VoiceKey.secondKeyConfirm }

    public enum Phase: Equatable, Sendable {
        case idle
        case shown(since: TimeInterval)
        case listening(since: TimeInterval)
    }

    public enum Action: Equatable, Sendable {
        /// The hold HUD appears now. The microphone stays closed.
        case showBar
        /// The hold ended or a letter joined before listening. Take the HUD down.
        case hideBar
        /// The hold is still alone after the typing window. Open the microphone.
        case listen
        /// The microphone was open and the hold is over, or a letter joined it.
        case stopListening
    }

    public private(set) var phase: Phase = .idle
    /// Right Option is still down after a letter or another key joined. The bar stays down until that key is up.
    private var barred = false

    public init() {}

    /// The keyboard after one event. `ordinaryKeys` are the non-modifier keys that are down.
    /// `confirm` is the typing window. The talk monitor passes the same value the voice machine waits.
    public mutating func observe(deviceKeys: Set<UInt16>, ordinaryKeys: Set<UInt16>, at time: TimeInterval,
                                 confirm: TimeInterval = listenConfirm) -> [Action] {
        let down = deviceKeys.contains(Self.rightKeyCode)
        if barred {
            guard !down else { return [] }
            barred = false
        }
        let alone = Self.isAlone(deviceKeys: deviceKeys, ordinaryKeys: ordinaryKeys)
        switch phase {
        case .idle:
            guard down else { return [] }
            guard alone else {
                barred = true
                return []
            }
            phase = .shown(since: time)
            return [.showBar]
        case .shown(let since):
            guard down, alone else {
                phase = .idle
                if down { barred = true }
                return [.hideBar]
            }
            guard time + 0.001 >= since + confirm else { return [] }
            phase = .listening(since: since)
            return [.listen]
        case .listening:
            guard down, alone else {
                phase = .idle
                if down { barred = true }
                return [.stopListening]
            }
            return []
        }
    }

    /// Right Option is no longer the second talk key. A bar that was only shown comes down. A listen already
    /// opened belongs to the voice machine, which ends that turn when the key changes.
    public mutating func disarm() -> [Action] {
        barred = false
        switch phase {
        case .idle, .listening:
            phase = .idle
            return []
        case .shown:
            phase = .idle
            return [.hideBar]
        }
    }

    /// Right Option is the only device key down, and no letter or other ordinary key is down with it.
    public static func isAlone(deviceKeys: Set<UInt16>, ordinaryKeys: Set<UInt16>) -> Bool {
        deviceKeys == [rightKeyCode] && ordinaryKeys.isEmpty
    }

    /// Words for this hold. The key code is not an argument.
    /// Idle stays quiet. A shown bar speaks Shown. An open microphone speaks Listening.
    public static func holdReadout(_ phase: Phase, note: String = "") -> String {
        RightOptionHoldReadout.title(phase, note: note)
    }
}

/// Words for a Right Option hold.
///
/// Idle stays quiet. A shown bar speaks first, then an open microphone.
/// The key code is not an argument. A note is trimmed to space, tab, newline,
/// carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum RightOptionHoldReadout {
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

    /// Empty while the hold is idle. Otherwise the phase, then the trimmed note when it is not empty.
    public static func title(_ phase: RightOptionHold.Phase, note: String) -> String {
        let head: String
        switch phase {
        case .idle:
            return ""
        case .shown:
            head = "Shown"
        case .listening:
            head = "Listening"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

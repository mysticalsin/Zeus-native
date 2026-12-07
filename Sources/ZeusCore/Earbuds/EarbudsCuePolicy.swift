import Foundation

/// Which notch cue an earbud overlay must not cover.
///
/// These are the eight cues `show` treats as essential, plus the permission cue.
public enum EarbudsProtectedCue: Equatable, Sendable, CaseIterable {
    case hint
    case usage
    case focus
    case keepAwake
    case dictation
    case volume
    case brightness
    case keyboardLight
    case permission
}

/// What is already in the notch slot. `other` is any cue that is not protected and is not an earbud cue.
public enum EarbudsCueOccupant: Equatable, Sendable {
    case none
    case other
    case protected(EarbudsProtectedCue)
    case earbuds(id: String, name: String, connected: Bool)
}

/// A request to put an earbud cue in the notch. The printed form keeps the name and the device id out.
public struct EarbudsCueShow: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public enum Kind: Equatable, Sendable {
        case connected
        case disconnected
        case levels
    }

    public var id: String
    public var name: String
    public var kind: Kind

    public init(id: String, name: String, kind: Kind) {
        self.id = id
        self.name = name
        self.kind = kind
    }

    public var description: String { "earbuds" }

    public var debugDescription: String { "earbuds" }
}

/// Whether the Canopy earbud overlay may take the notch slot.
///
/// A connect or a disconnect may replace an ordinary cue. A levels update stays on the connected
/// cue of the same device id. A refusal is dropped. Nothing is queued. Each answer is read from
/// `EarbudsCuePolicyBox`. A device id keeps a zero-width space. A blank remembered id is an empty
/// session: it does not adopt a visible earbuds cue, and a clear notch keeps a real remembered id.
public enum EarbudsCuePolicy {
    public static let connectedDuration: TimeInterval = EarbudsCuePolicyBox.connectedDuration
    public static let disconnectedDuration: TimeInterval = EarbudsCuePolicyBox.disconnectedDuration

    public static func duration(_ kind: EarbudsCueShow.Kind) -> TimeInterval {
        EarbudsCuePolicyBox.duration(kind)
    }

    public static func mayShow(_ cue: EarbudsCueShow, over current: EarbudsCueOccupant) -> Bool {
        EarbudsCuePolicyBox.mayShow(cue, over: current)
    }

    /// See `EarbudsCuePolicyBox.sessionOccupant`. A blank remembered id is an empty session.
    public static func sessionOccupant(visible: EarbudsCueOccupant, remembered: EarbudsCueOccupant) -> EarbudsCueOccupant {
        EarbudsCuePolicyBox.sessionOccupant(visible: visible, remembered: remembered)
    }

    /// Words for a protected notch hold. A free slot stays quiet. The device name is not read.
    public static func canopyHoldReadout(over occupant: EarbudsCueOccupant, note: String = "") -> String? {
        CanopyHoldReadout.title(over: occupant, note: note)
    }

    /// Why an offer was dropped for a blank id or a levels update that cannot stay.
    /// A shown offer stays quiet. A protected hold stays quiet here; that sentence is the hold readout.
    /// The device name is not read.
    public static func canopyDropReadout(
        _ cue: EarbudsCueShow, over occupant: EarbudsCueOccupant, note: String = ""
    ) -> String {
        CanopyDropReadout.title(cue: cue, over: occupant, note: note)
    }
}

/// Words for the notch hold that keeps the Canopy earbud overlay quiet.
/// Pure: it reads no radio and draws no pixels. A free slot stays quiet.
/// The device name is not part of these words. A note keeps a zero-width space.
public enum CanopyHoldReadout {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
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

    /// Quiet unless a protected cue holds the slot.
    /// The hold word is Hint, Usage, Focus, Keep awake, Dictation, Volume, Brightness, Keyboard, or Permission.
    /// A note that remains after the five-scalar trim is spoken after that word.
    public static func title(over occupant: EarbudsCueOccupant, note: String = "") -> String? {
        guard case .protected(let cue) = occupant else { return nil }
        let word: String
        switch cue {
        case .hint: word = "Hint"
        case .usage: word = "Usage"
        case .focus: word = "Focus"
        case .keepAwake: word = "Keep awake"
        case .dictation: word = "Dictation"
        case .volume: word = "Volume"
        case .brightness: word = "Brightness"
        case .keyboardLight: word = "Keyboard"
        case .permission: word = "Permission"
        }
        let trimmed = trimmedNote(note)
        return trimmed.isEmpty ? word : "\(word) \(trimmed)"
    }
}

/// Words for a Canopy offer the slot dropped.
///
/// A blank id wins, including over a protected cue, because `mayShow` refuses the id first.
/// A protected hold with a real id stays quiet here. That sentence is `CanopyHoldReadout`.
/// A connect or a disconnect that may show stays quiet. A levels update that may show stays quiet.
/// A levels update that cannot stay says Empty, Elsewhere, Disconnected, or Other device.
/// The device name is not an argument. A note is trimmed to space, tab, newline, carriage return,
/// and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum CanopyDropReadout {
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

    /// Empty when the offer may show, and empty when a protected cue holds a real id.
    /// Otherwise the reason, then the trimmed note when it is not empty.
    public static func title(cue: EarbudsCueShow, over occupant: EarbudsCueOccupant, note: String = "") -> String {
        let id = EarbudsCuePolicyBox.trimmedID(cue.id)
        let head: String
        if id.isEmpty {
            head = "Blank"
        } else if case .protected = occupant {
            return ""
        } else {
            switch cue.kind {
            case .connected, .disconnected:
                return ""
            case .levels:
                switch occupant {
                case .none:
                    head = "Empty"
                case .other:
                    head = "Elsewhere"
                case .protected:
                    return ""
                case .earbuds(let currentID, _, let connected):
                    if !connected {
                        head = "Disconnected"
                    } else if EarbudsCuePolicyBox.trimmedID(currentID) == id {
                        return ""
                    } else {
                        head = "Other device"
                    }
                }
            }
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

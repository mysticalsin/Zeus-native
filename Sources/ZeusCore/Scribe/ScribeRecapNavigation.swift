import Foundation

/// Saved-source navigation must never replace a session that still owns capture or processing.
/// Terminal notes need to be left explicitly or the requested recap remains hidden by that stage.
public enum ScribeRecapNavigation: Equatable, Sendable {
    case unavailable
    case busy
    case open
    case closeNotesAndOpen

    public static func decision(phase: ScribePhase, recapExists: Bool, isCancelled: Bool) -> Self {
        guard recapExists, !isCancelled else { return .unavailable }
        switch phase {
        case .starting, .recording, .ending, .processing: return .busy
        case .complete, .failed: return .closeNotesAndOpen
        case .idle: return .open
        }
    }

    /// Words for this decision. A hidden recap stays quiet. The session id is not an argument.
    public static func readout(phase: ScribePhase, recapExists: Bool, isCancelled: Bool, note: String = "") -> String {
        ScribeRecapReadout.title(
            decision: decision(phase: phase, recapExists: recapExists, isCancelled: isCancelled),
            note: note)
    }
}

/// Words for a saved recap decision.
///
/// A missing or cancelled recap stays quiet. A live capture says Busy. Idle notes say Open.
/// A finished session says Close notes. The session id is not an argument. A note is trimmed
/// to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum ScribeRecapReadout {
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

    /// Empty when the recap stays hidden. Otherwise the decision, then the trimmed note when it is not empty.
    public static func title(decision: ScribeRecapNavigation, note: String) -> String {
        let head: String
        switch decision {
        case .unavailable:
            return ""
        case .busy:
            head = "Busy"
        case .open:
            head = "Open"
        case .closeNotesAndOpen:
            head = "Close notes"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

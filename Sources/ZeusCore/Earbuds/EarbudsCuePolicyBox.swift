import Foundation

/// Whether an earbud cue may take the notch, and for how long.
/// This type does not read a screen, a pointer, a clock, or a stored setting.
public enum EarbudsCuePolicyBox {
    /// Spaces and line breaks, named as scalars. U+200B is not a member. Linux
    /// `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so an id is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        "\u{0009}", "\u{000A}", "\u{000B}", "\u{000C}", "\u{000D}",
        "\u{0020}",
        "\u{0085}",
        "\u{00A0}",
        "\u{1680}",
        "\u{2000}", "\u{2001}", "\u{2002}", "\u{2003}", "\u{2004}",
        "\u{2005}", "\u{2006}", "\u{2007}", "\u{2008}", "\u{2009}", "\u{200A}",
        "\u{2028}", "\u{2029}",
        "\u{202F}",
        "\u{205F}",
        "\u{3000}",
    ]

    public static let connectedDuration: TimeInterval = 4
    public static let disconnectedDuration: TimeInterval = 3

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedID(_ id: String) -> String {
        let scalars = id.unicodeScalars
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

    public static func duration(_ kind: EarbudsCueShow.Kind) -> TimeInterval {
        switch kind {
        case .connected, .levels: connectedDuration
        case .disconnected: disconnectedDuration
        }
    }

    /// The occupant an offer decides against.
    ///
    /// A protected cue and any other visible cue stay in front of the remembered device.
    /// A remembered earbuds id that trims to blank is an empty session, and an empty
    /// session does not adopt a visible earbuds cue. A clear notch keeps a remembered
    /// device whose id still has a scalar after the trim, so a levels update can return
    /// after the cue times out. A zero-width space stays in that id.
    public static func sessionOccupant(visible: EarbudsCueOccupant, remembered: EarbudsCueOccupant) -> EarbudsCueOccupant {
        switch visible {
        case .protected, .other:
            return visible
        case .none, .earbuds:
            break
        }
        if case .earbuds(let id, _, _) = remembered, !trimmedID(id).isEmpty {
            return remembered
        }
        return .none
    }

    /// A blank id is refused. A levels update stays on the connected cue of the same id.
    /// A connect or a disconnect may replace an ordinary cue. A protected cue is never covered.
    public static func mayShow(_ cue: EarbudsCueShow, over current: EarbudsCueOccupant) -> Bool {
        let id = trimmedID(cue.id)
        guard !id.isEmpty else { return false }
        if case .protected = current { return false }
        switch cue.kind {
        case .levels:
            guard case .earbuds(let currentID, _, true) = current else { return false }
            return trimmedID(currentID) == id
        case .connected, .disconnected:
            return true
        }
    }

    /// Why this charge stayed quiet. The device name is not an argument.
    public static func canopyChargeReadout(closed: Bool, raw: Int?, age: Double, note: String) -> String {
        CanopyChargeReadout.title(closed: closed, raw: raw, age: age, note: note)
    }
}

/// Words for a charge the cue left quiet.
///
/// A closed route wins, then a number outside 1...100, then a stamp at or past
/// `lastKnownLifetime`. That lifetime is 1800 seconds, the same boundary
/// `BatteryBook.lastKnownLifetime` uses when a stamp becomes unknown. A number
/// from 1 to 100 younger than that may show, including a last-known stamp.
/// Zero is never spoken. A free reading says nothing, and the device name is
/// not an argument. A note is trimmed to space, tab, newline, carriage return,
/// and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum CanopyChargeReadout {
    /// Same boundary `BatteryBook` uses. Kept here so this file does not ask the battery type for it.
    public static let lastKnownLifetime: Double = 1800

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

    /// Empty when the charge may show. Otherwise the reason, then the trimmed note when it is not empty.
    public static func title(closed: Bool, raw: Int?, age: Double, note: String) -> String {
        let head: String
        if closed {
            head = "Closed"
        } else if readable(raw) == nil {
            head = "Quiet"
        } else if age >= lastKnownLifetime {
            head = "Unknown"
        } else {
            return ""
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }

    /// 1 to 100 passes. Nil, zero, negatives, and anything above 100 do not.
    private static func readable(_ raw: Int?) -> Int? {
        guard let raw, (1 ... 100).contains(raw) else { return nil }
        return raw
    }
}

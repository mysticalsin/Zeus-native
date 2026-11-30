import Foundation

/// The words the closed notch shows while dictation is listening.
///
/// An empty partial keeps the waveform. A long partial is cut on a word and ends with an ellipsis.
/// Any other phase keeps the waveform or the progress spinner.
public enum DictationWingText {
    public static let limit = 48

    public static func line(listening: Bool, partial: String) -> String? {
        guard listening else { return nil }
        let trimmed = DictationWingLineBox.trimmedPartial(partial)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count <= limit { return trimmed }
        let room = limit - 1
        var current = ""
        for word in trimmed.split(whereSeparator: \.isWhitespace) {
            let piece = String(word)
            let next = current.isEmpty ? piece : current + " " + piece
            if next.count > room { break }
            current = next
        }
        if current.isEmpty { return String(trimmed.prefix(room)) + "…" }
        return current + "…"
    }

    /// Words for the closed wing. The partial is not spoken.
    /// Not listening stays quiet, the same gate `line` uses.
    public static func wingReadout(listening: Bool, partial: String, note: String = "") -> String {
        DictationWingReadout.title(listening: listening, partial: partial, note: note)
    }
}

/// The blank check for the listening partial trim in `DictationWingText.line`.
/// This type does not read a vault, a file, or a clock.
public enum DictationWingLineBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a partial is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedPartial(_ raw: String) -> String {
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
}

/// Words for the closed wing while dictation is listening.
///
/// Not listening stays quiet, the same gate `DictationWingText.line` uses. An empty
/// partial speaks Wave. A partial that fits speaks Words. A partial cut on a word
/// speaks Cut. The partial is not spoken. A note is trimmed to space, tab, newline,
/// carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum DictationWingReadout {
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

    /// Empty when the wing is not listening. Otherwise the phase, then the trimmed note when it is not empty.
    public static func title(listening: Bool, partial: String, note: String) -> String {
        guard listening else { return "" }
        let shown = DictationWingText.line(listening: true, partial: partial)
        let head: String
        if let shown {
            head = shown.hasSuffix("…") ? "Cut" : "Words"
        } else {
            head = "Wave"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

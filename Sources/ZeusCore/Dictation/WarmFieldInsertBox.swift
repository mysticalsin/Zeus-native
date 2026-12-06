import Foundation

/// Which dictated words are worth writing, and whether a field then holds them.
/// This type does not read a screen, a pointer, a clock, or a stored setting,
/// and it does not write into a field.
public enum WarmFieldInsertBox {
    /// Spaces and line breaks, named as scalars. U+200B is not a member. Linux
    /// `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a field is not asked of that set.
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

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmed(_ text: String) -> String {
        let scalars = text.unicodeScalars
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

    /// Ordered attempts. Empty when the words must not be written.
    /// `current` is kept as given, including a zero-width space already in the field.
    public static func steps(text: String, current: String, valueSettable: Bool,
                             selectedTextSettable: Bool, secure: Bool) -> [WarmFieldInsert.Step] {
        let body = trimmed(text)
        guard !body.isEmpty, !secure else { return [] }
        if current.isEmpty {
            var ordered: [WarmFieldInsert.Step] = []
            if valueSettable { ordered.append(.setValue(body)) }
            if selectedTextSettable { ordered.append(.setSelectedText(body)) }
            return ordered
        }
        var ordered: [WarmFieldInsert.Step] = []
        if selectedTextSettable { ordered.append(.setSelectedText(body)) }
        if valueSettable { ordered.append(.setValue(current + body)) }
        return ordered
    }

    /// The write landed only when the field actually holds the words.
    /// A body of only named blanks is not a landing. A zero-width space is.
    /// When `before` is the field value from before the write, words that were already there
    /// are not a new landing unless this write added another copy or the selection is those words.
    public static func landed(fieldValue: String?, selectedText: String?, expected: String, before: String? = nil) -> Bool {
        let body = trimmed(expected)
        guard !body.isEmpty else { return false }
        let selectedIsBody = selectedText.map { trimmed($0) == body } ?? false
        if let before {
            if before.contains(body), !selectedIsBody {
                let beforeCount = before.components(separatedBy: body).count
                let afterCount = (fieldValue ?? "").components(separatedBy: body).count
                guard afterCount > beforeCount else { return false }
            }
            let valueChanged = fieldValue != nil && fieldValue != before
            guard valueChanged || selectedIsBody else { return false }
        }
        if let fieldValue, fieldValue.contains(body) { return true }
        if let selectedText, selectedText.contains(body) { return true }
        return false
    }

    /// Why this write stayed quiet. The dictated words are not an argument.
    public static func quietReadout(text: String, secure: Bool, note: String) -> String {
        WarmFieldQuietReadout.title(secure: secure, wordsEmpty: trimmed(text).isEmpty, note: note)
    }
}

/// Words for a warm-field write the box already refused.
///
/// A secure field speaks first. Words the box would not write speak next.
/// A write that may proceed stays quiet. The dictated text is not an argument.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum WarmFieldQuietReadout {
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

    /// Empty when the words may be written. Otherwise the reason, then the trimmed note when it is not empty.
    public static func title(secure: Bool, wordsEmpty: Bool, note: String) -> String {
        let head: String
        if secure {
            head = "Secret"
        } else if wordsEmpty {
            head = "Quiet"
        } else {
            return ""
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

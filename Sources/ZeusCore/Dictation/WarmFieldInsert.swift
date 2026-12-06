import Foundation

/// How a later dictate-file writes a field that already holds the first insert.
///
/// The first ok sets the whole value. A warm run that sets the whole value again
/// comes back as a failed focused-field write, then clipboard-only, then
/// `ERROR nothing inserted`. A field that already has text is written at the caret.
/// The steps and the landed check are read from `WarmFieldInsertBox`.
public enum WarmFieldInsert {
    public enum Step: Equatable, Sendable {
        case setValue(String)
        case setSelectedText(String)
    }

    /// Ordered attempts. Empty when the words must not be written.
    public static func steps(text: String, current: String, valueSettable: Bool,
                             selectedTextSettable: Bool, secure: Bool) -> [Step] {
        WarmFieldInsertBox.steps(text: text, current: current, valueSettable: valueSettable,
                                 selectedTextSettable: selectedTextSettable, secure: secure)
    }

    /// The write landed only when the field actually holds the words.
    public static func landed(fieldValue: String?, selectedText: String?, expected: String, before: String? = nil) -> Bool {
        WarmFieldInsertBox.landed(fieldValue: fieldValue, selectedText: selectedText, expected: expected, before: before)
    }

    /// Words for the write `steps` already chose. The dictated text is not spoken.
    public static func warmFieldReadout(text: String, current: String, valueSettable: Bool,
                                        selectedTextSettable: Bool, secure: Bool, note: String = "") -> String {
        let ordered = steps(text: text, current: current, valueSettable: valueSettable,
                            selectedTextSettable: selectedTextSettable, secure: secure)
        let atCaret: Bool
        if case .setSelectedText = ordered.first {
            atCaret = true
        } else {
            atCaret = false
        }
        return WarmFieldReadout.title(writing: !ordered.isEmpty, atCaret: atCaret, note: note)
    }
}

/// Words for a warm field write the insert already chose.
///
/// No steps stays quiet, and the dictated words are not spoken. A whole-value
/// write speaks Replace. A caret write speaks Caret. A note is trimmed to
/// space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and
/// U+3000 stay.
public enum WarmFieldReadout {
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

    /// Empty when nothing is written. Otherwise Replace or Caret, then the trimmed note.
    public static func title(writing: Bool, atCaret: Bool, note: String = "") -> String {
        guard writing else { return "" }
        let head = atCaret ? "Caret" : "Replace"
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

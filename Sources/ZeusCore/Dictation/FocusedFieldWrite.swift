import Foundation

/// Where a finished dictation goes.
///
/// A writable focused field receives the words. The clipboard is the fallback when that
/// field cannot take them, or when the turn is no longer current. A clipboard result is
/// not an insertion: `dictate-file` reports `ERROR nothing inserted`.
public enum FocusedFieldWrite {
    public enum Choice: Equatable, Sendable {
        case writeField
        case clipboard
    }

    public static func choose(turnCurrent: Bool, fieldWritable: Bool) -> Choice {
        guard turnCurrent, fieldWritable else { return .clipboard }
        return .writeField
    }

    /// History marks `inserted` only when the focused-field write landed.
    public static func inserted(choice: Choice, fieldWriteLanded: Bool) -> Bool {
        choice == .writeField && fieldWriteLanded
    }

    /// The element a fallback write may use: the field the turn started in, else the live one, and only when it
    /// belongs to the target app and is not secure. A captured field that fails the check is not replaced by live focus.
    public static func destination<Element>(captured: Element?, live: Element?, isSecure: (Element) -> Bool,
                                            belongsToTarget: (Element) -> Bool) -> Element? {
        guard let element = captured ?? live, belongsToTarget(element), !isSecure(element) else { return nil }
        return element
    }

    /// Words for where a finished dictation goes.
    /// A turn that is not current stays quiet, the first check `choose` makes.
    /// A current turn whose field cannot take text speaks `Clipboard`.
    /// A writable field speaks `Field` until the write lands, then `Inserted`,
    /// the same `choice == .writeField && fieldWriteLanded` comparison `inserted` uses.
    /// The dictated text is not an argument.
    public static func fieldReadout(turnCurrent: Bool, fieldWritable: Bool, fieldWriteLanded: Bool, note: String = "") -> String {
        FocusedFieldWriteReadout.title(
            turnCurrent: turnCurrent, fieldWritable: fieldWritable, fieldWriteLanded: fieldWriteLanded, note: note)
    }
}

/// Words for where a finished dictation goes.
///
/// A turn that is not current stays quiet. A current turn whose field cannot take text
/// speaks Clipboard. A writable field speaks Field until the write lands, then Inserted.
/// The dictated text is not an argument. A note is trimmed to space, tab, newline,
/// carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum FocusedFieldWriteReadout {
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

    /// Empty when the turn is not current. Otherwise the destination, then the trimmed note when it is not empty.
    public static func title(turnCurrent: Bool, fieldWritable: Bool, fieldWriteLanded: Bool, note: String) -> String {
        guard turnCurrent else { return "" }
        let choice = FocusedFieldWrite.choose(turnCurrent: turnCurrent, fieldWritable: fieldWritable)
        let head: String
        if choice == .clipboard {
            head = "Clipboard"
        } else if FocusedFieldWrite.inserted(choice: choice, fieldWriteLanded: fieldWriteLanded) {
            head = "Inserted"
        } else {
            head = "Field"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

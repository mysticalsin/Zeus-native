import Foundation

/// Numeric fields in model/tool payloads are untrusted. Convert only finite, exactly representable
/// integers: `Int(Double)` traps on overflow/NaN and silently truncates fractional coordinates.
enum MacActionNumbers {
    static func integer(_ value: JSONValue) -> Int? {
        guard let number = value.numberValue, number.isFinite else { return nil }
        return Int(exactly: number)
    }

    static func screen(_ value: JSONValue) -> Int? {
        guard let number = integer(value), number > 0 else { return nil }
        return number
    }

    static func scrollLines(_ value: JSONValue) -> Int? {
        guard let number = integer(value), Int32(exactly: number) != nil else { return nil }
        return number
    }

    /// Why this number stayed unused. The raw payload is not repeated.
    static func actionNumberReadout(field: MacActionNumberReadout.Field, value: JSONValue, note: String = "") -> String {
        MacActionNumberReadout.title(field: field, value: value, note: note)
    }
}

/// Words for a Mac action number the payload already offered.
///
/// A usable integer, screen, or scroll line stays quiet. A value that is not a
/// finite number speaks first, then one that is not a whole integer, then a
/// screen that is not positive, then a scroll that does not fit in Int32.
/// The raw payload is not repeated. A note is trimmed to space, tab, newline,
/// carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum MacActionNumberReadout {
    public enum Field: Equatable, Sendable {
        case integer
        case screen
        case scroll
    }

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

    /// Empty when the number may be used. Otherwise the reason, then the trimmed note when it is not empty.
    public static func title(field: Field, value: JSONValue, note: String) -> String {
        let head: String
        switch field {
        case .integer:
            if MacActionNumbers.integer(value) != nil { return "" }
            head = unfit(value)
        case .screen:
            if MacActionNumbers.screen(value) != nil { return "" }
            head = MacActionNumbers.integer(value) != nil ? "Not a screen" : unfit(value)
        case .scroll:
            if MacActionNumbers.scrollLines(value) != nil { return "" }
            head = MacActionNumbers.integer(value) != nil ? "Too wide" : unfit(value)
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }

    /// Not a finite number, or a finite number that is not an exact integer.
    private static func unfit(_ value: JSONValue) -> String {
        guard let number = value.numberValue, number.isFinite else { return "Not a number" }
        return "Not whole"
    }
}

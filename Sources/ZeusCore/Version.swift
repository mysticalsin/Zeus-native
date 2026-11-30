import Foundation

public enum ZeusCoreVersion {
    public static let string = "0.1.0"

    /// The spoken core version. A note is trimmed by `CoreVersionReadout`.
    public static func readout(note: String = "") -> String {
        CoreVersionReadout.title(version: string, note: note)
    }
}

/// Words for the core version already stored on `ZeusCoreVersion`.
///
/// A missing version stays quiet. A note is trimmed to space, tab, newline,
/// carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
/// This type does not open a file or read a path.
public enum CoreVersionReadout {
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

    /// Empty when no version was stored. Otherwise the version, then the trimmed note.
    public static func title(version: String, note: String) -> String {
        guard !version.isEmpty else { return "" }
        let extra = trimmedNote(note)
        if extra.isEmpty { return "Core \(version)" }
        return "Core \(version) \(extra)"
    }
}

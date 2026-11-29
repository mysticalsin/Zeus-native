import Foundation

/// The name the Zeus file shelf shows for one path the caller already has.
///
/// The shelf keeps a file URL. This type returns the last path piece, with only
/// five blank scalars removed from the ends. It does not open a file, a screen, or a clock.
public enum FileShelfName {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a name is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// The shelf name, or nil when the last path piece is empty after the five-scalar trim.
    public static func shown(path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard let last = parts.last else { return nil }
        let name = trimmedName(String(last))
        guard !name.isEmpty else { return nil }
        return name
    }

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedName(_ raw: String) -> String {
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

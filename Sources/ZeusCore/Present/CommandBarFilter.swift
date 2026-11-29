import Foundation

/// Which titles stay on the Zeus command bar for a query the caller already typed.
///
/// The bar already has its titles. This type does not run a command, open a screen, or read a clock.
public enum CommandBarFilter {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a title is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Trimmed titles that contain the trimmed query, in the caller's order.
    /// An empty query keeps every title that still has text. A title that is empty after the trim is left off.
    public static func shown(titles: [String], query: String) -> [String] {
        let needle = folded(trimmedText(query))
        return titles.compactMap { title in
            let trimmed = trimmedText(title)
            guard !trimmed.isEmpty else { return nil }
            guard needle.isEmpty || folded(trimmed).contains(needle) else { return nil }
            return trimmed
        }
    }

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedText(_ text: String) -> String {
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

    /// ASCII A-Z only. Every other scalar, including U+200B, U+000B, and U+3000, stays as it is.
    private static func folded(_ text: String) -> String {
        let scalars = text.unicodeScalars.map { scalar -> Unicode.Scalar in
            guard scalar.value >= 65, scalar.value <= 90 else { return scalar }
            return Unicode.Scalar(scalar.value + 32)!
        }
        return String(String.UnicodeScalarView(scalars))
    }
}

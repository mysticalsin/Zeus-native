import Foundation

/// Drops tracking parameters from an http or https link.
///
/// Space, tab, newline, carriage return, and U+00A0 come off the ends first.
/// A zero-width space, a vertical tab, and an ideographic space stay, so they are not
/// peeled away to uncover a link. A string that is not an http or https link is left
/// alone (the result is nil). The fragment and every other query item stay, in their
/// original order.
public enum LinkClean {
    /// Names removed wherever they appear. A name that starts with `utm_` is removed too.
    public static let named: Set<String> = ["fbclid", "gclid", "mc_cid", "mc_eid", "igshid"]

    public static func cleaned(_ raw: String) -> String? {
        let trimmed = LinkCleanBlankBox.trimmedLine(raw)
        guard var parts = URLComponents(string: trimmed),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              parts.host != nil else { return nil }
        let items = parts.queryItems ?? []
        let kept = items.filter { !isTracking($0.name) }
        if kept.count == items.count, !items.isEmpty { return trimmed }
        parts.queryItems = kept.isEmpty ? nil : kept
        return parts.string
    }

    private static func isTracking(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasPrefix("utm_") || named.contains(lower)
    }

    /// Words for a link `cleaned` already judged. The site name is not an argument.
    /// A string that is not an http or https link stays quiet, the same gate `cleaned` uses.
    public static func cleanReadout(_ raw: String, note: String = "") -> String {
        LinkCleanReadout.title(raw: raw, note: note)
    }
}

/// The ends of a link. Five scalars only.
///
/// Space, tab, newline, carriage return, and U+00A0. A zero-width space, a vertical tab,
/// and an ideographic space stay. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B
/// as blank, so a link is not asked of that set.
public enum LinkCleanBlankBox {
    /// Space, tab, newline, carriage return, and no-break space.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedLine(_ raw: String) -> String {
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

/// Words for a link `cleaned` already judged.
///
/// A string that is not an http or https link stays quiet. A link returned unchanged
/// speaks Kept. A rewritten link that still has a query speaks Cleaned. A rewritten
/// link with no query speaks Plain. The site name is not an argument. A note is trimmed
/// to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum LinkCleanReadout {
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

    /// Empty when `cleaned` returns nil. Otherwise the decision, then the trimmed note when it is not empty.
    public static func title(raw: String, note: String) -> String {
        guard let cleaned = LinkClean.cleaned(raw) else { return "" }
        let trimmed = LinkCleanBlankBox.trimmedLine(raw)
        let head: String
        if cleaned == trimmed {
            head = "Kept"
        } else if URLComponents(string: cleaned)?.queryItems?.isEmpty == false {
            head = "Cleaned"
        } else {
            head = "Plain"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

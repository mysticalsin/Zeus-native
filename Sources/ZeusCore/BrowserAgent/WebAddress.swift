import Foundation

/// An http or https page address. A missing scheme gets https. A mail link, a script, or a file does not.
public enum WebAddress {
    private static func hasUnsafeControlOrBidi(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return v < 0x20 || v == 0x7f
                || (v >= 0x80 && v <= 0x9f)
                || v == 0x2028 || v == 0x2029
                || v == 0x061C || v == 0x200E || v == 0x200F
                || (v >= 0x202A && v <= 0x202E)
                || (v >= 0x2066 && v <= 0x2069)
        }
    }

    private static func authority(of urlString: String) -> Substring? {
        guard let schemeRange = urlString.range(of: "://") else { return nil }
        let rest = urlString[schemeRange.upperBound...]
        if let end = rest.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
            return rest[..<end]
        }
        return rest
    }

    public static func page(_ raw: String) -> String? {
        var text = WebAddressPageBox.trimmedPage(raw)
        guard !text.isEmpty, text.count <= 2_048, !hasUnsafeControlOrBidi(text) else { return nil }
        if !text.contains("://") {
            let lowered = text.lowercased()
            guard !lowered.hasPrefix("javascript:"), !lowered.hasPrefix("data:") else { return nil }
            let head = lowered.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            let name = head.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            // A colon here is a port, as in localhost:3000. mailto: and about: are not hosts.
            if head.contains(":") {
                guard name == "localhost" || name.contains(".") else { return nil }
            }
            guard name == "localhost" || text.contains(".") else { return nil }
            text = "https://" + text
        }
        guard let auth = authority(of: text), !auth.isEmpty, !auth.contains("\\"),
              let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host?.isEmpty == false else { return nil }
        return text
    }

    /// An http(s) page address safe for automated browser navigation: rejects embedded URL credentials (`user:pass@`)
    /// and authority differentials (`@`, `\`).
    public static func navigablePage(_ raw: String) -> String? {
        guard let candidate = page(raw),
              let auth = authority(of: candidate),
              !auth.contains("@"), !auth.contains("\\"),
              let comps = URLComponents(string: candidate),
              comps.user == nil, comps.password == nil,
              comps.host?.isEmpty == false else { return nil }
        return candidate
    }

    /// Words for an address field. An unoffered field stays quiet.
    /// A page speaks Page. Anything else speaks Refused. The address is not spoken.
    public static func pageReadout(offered: Bool, raw: String, note: String = "") -> String {
        PageAddressReadout.title(offered: offered, raw: raw, note: note)
    }
}

/// The blank check for a page address.
/// This type does not open a page, a socket, or a file.
public enum WebAddressPageBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a page address is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedPage(_ raw: String) -> String {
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

/// Words for an address field.
///
/// An unoffered field stays quiet. A page speaks Page. Anything else speaks Refused.
/// The address is not spoken. A note is trimmed to space, tab, newline, carriage return,
/// and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum PageAddressReadout {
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

    /// Empty when the field is not offered. Otherwise Page or Refused, then the trimmed note.
    public static func title(offered: Bool, raw: String, note: String) -> String {
        guard offered else { return "" }
        let head = WebAddress.page(raw) == nil ? "Refused" : "Page"
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

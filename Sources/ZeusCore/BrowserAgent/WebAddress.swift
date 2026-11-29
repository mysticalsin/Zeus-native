import Foundation

/// An http or https page address. A missing scheme gets https. A mail link, a script, or a file does not.
public enum WebAddress {
    public static func page(_ raw: String) -> String? {
        var text = WebAddressPageBox.trimmedPage(raw)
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
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host?.isEmpty == false else { return nil }
        return text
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

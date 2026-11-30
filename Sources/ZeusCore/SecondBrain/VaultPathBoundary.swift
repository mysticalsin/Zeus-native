import Foundation

/// Paths beneath a vault selected by the person. The selected root may itself be a
/// symlink, but links below it must not redirect reads or writes to another note or folder.
enum VaultPathBoundary {
    static func relativePath(of url: URL, in root: URL) -> String? {
        guard url.isFileURL, root.isFileURL else { return nil }
        // Do not normalize away a symlink/.. pair and then let the caller use the original
        // spelling for I/O: the filesystem would traverse the link before interpreting .. .
        guard !url.pathComponents.contains(".."), !root.pathComponents.contains("..") else { return nil }
        let base = root.standardizedFileURL
        let target = url.standardizedFileURL
        let rootParts = base.pathComponents
        let parts = target.pathComponents
        guard parts.count > rootParts.count, parts.starts(with: rootParts) else { return nil }
        let relative = parts.dropFirst(rootParts.count)
        var componentURL = base
        for component in relative {
            componentURL.appendPathComponent(component)
            // Also rejects dangling links, which fileExists(atPath:) does not detect.
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: componentURL.path)) != nil {
                return nil
            }
        }
        return relative.joined(separator: "/")
    }

    /// Words for a path this boundary already judged. The path itself is not an argument.
    static func pathReadout(admitted: Bool, fileURL: Bool, note: String = "") -> String {
        VaultPathReadout.title(admitted: admitted, fileURL: fileURL, note: note)
    }
}

/// Words for a path the vault boundary already judged.
///
/// A link that is not a file URL stays quiet. An admitted path speaks Inside.
/// A file URL that was turned away speaks Outside. A note is trimmed to space,
/// tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
/// The vault path is not an argument.
public enum VaultPathReadout {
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

    /// Empty when the link is not a file URL. Otherwise Inside or Outside, then the trimmed note.
    public static func title(admitted: Bool, fileURL: Bool, note: String) -> String {
        guard fileURL else { return "" }
        let head = admitted ? "Inside" : "Outside"
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

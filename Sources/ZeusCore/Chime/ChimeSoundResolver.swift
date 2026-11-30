import Foundation

/// Where a chime's samples come from. A chosen file wins only when it can be read.
/// Otherwise Zeus uses the tone it synthesizes itself.
public struct ChimeResolution: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        case customFile(path: String)
        case synthesizedDefault
    }

    public var source: Source
    public var fellBack: Bool
    /// A short note for a private log. It names the event, not the file path.
    public var privateLog: String?

    public init(source: Source, fellBack: Bool, privateLog: String?) {
        self.source = source
        self.fellBack = fellBack
        self.privateLog = privateLog
    }
}

public enum ChimeSoundResolver {
    /// Custom file, then the synthesized default. An empty path is the default, not a failure.
    public static func resolve(event: ChimeEvent, path: String?, readable: Bool) -> ChimeResolution {
        let trimmed = path.map(ChimeSoundResolverBox.trimmedPath) ?? ""
        guard !trimmed.isEmpty else {
            return ChimeResolution(source: .synthesizedDefault, fellBack: false, privateLog: nil)
        }
        guard readable else {
            return ChimeResolution(
                source: .synthesizedDefault,
                fellBack: true,
                privateLog: "\(event.rawValue) chime file is missing or unreadable. Using the built-in chime.")
        }
        return ChimeResolution(source: .customFile(path: trimmed), fellBack: false, privateLog: nil)
    }

    /// Words for a resolution `resolve` already made. The path is not an argument of the words.
    public static func soundReadout(event: ChimeEvent, path: String?, readable: Bool, note: String) -> String {
        let resolution = resolve(event: event, path: path, readable: readable)
        return ChimeSoundReadout.title(source: resolution.source, fellBack: resolution.fellBack, note: note)
    }
}

/// The blank check for the path trim in `ChimeSoundResolver.resolve`.
/// This type does not play audio, read a clock, or open a file.
public enum ChimeSoundResolverBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a path is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedPath(_ raw: String) -> String {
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

/// Words for a chime the resolver already chose.
///
/// A file that can be read stays quiet, and the path is not spoken. An empty path
/// speaks the built-in tone. A path that was set and cannot be read speaks that it
/// is missing. A note is trimmed to space, tab, newline, carriage return, and
/// U+00A0. U+200B, U+000B, and U+3000 stay.
public enum ChimeSoundReadout {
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

    /// Empty when a chosen file can be read. Otherwise the reason, then the trimmed note when it is not empty.
    public static func title(source: ChimeResolution.Source, fellBack: Bool, note: String) -> String {
        let head: String
        switch source {
        case .customFile:
            return ""
        case .synthesizedDefault:
            head = fellBack ? "Missing" : "Built-in"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

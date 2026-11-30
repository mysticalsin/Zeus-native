import Foundation

/// Central colour tokens (COLOR DIRECTION). App UI reads these via `Theme` in the Zeus target.
/// Yellow/gold is for the mascot only — never the app accent.
public enum ZeusThemeTokens: Sendable {
    public static let zeusPurple: UInt32 = 0x8B5CF6
    public static let zeusPurpleGlow: UInt32 = 0xA78BFA
    public static let zeusPurpleDeep: UInt32 = 0x5B21B6
    public static let lightningGold: UInt32 = 0xF5BA32
    public static let cloudIvory: UInt32 = 0xFFF3E0
    public static let scarfCobalt: UInt32 = 0x1557E7

    /// Accents that must never equal mascot gold.
    public static var accentTokens: [UInt32] { [zeusPurple, zeusPurpleGlow, zeusPurpleDeep] }

    /// Words for the accent in use. A channel value is dropped before the words are chosen.
    public static func accentReadout(token: UInt32, note: String = "") -> String {
        AccentTokenReadout.title(token: token, note: note)
    }
}

/// Words for the accent in use.
///
/// Gold stays quiet. Ivory and cobalt stay quiet. Purple, Glow, and Deep are the
/// three spoken accents. A channel value is not spoken.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum AccentTokenReadout {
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

    /// Empty when the token is not one of the three accents.
    /// Otherwise the accent, then the trimmed note when it is not empty.
    public static func title(token: UInt32, note: String) -> String {
        let head: String
        switch token {
        case ZeusThemeTokens.zeusPurple:
            head = "Purple"
        case ZeusThemeTokens.zeusPurpleGlow:
            head = "Glow"
        case ZeusThemeTokens.zeusPurpleDeep:
            head = "Deep"
        default:
            return ""
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

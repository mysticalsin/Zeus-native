import Foundation

/// The words a Claude Code failure or prompt card can show in full.
/// Line breaks stay. A notice that fits the card is kept whole. Only a longer
/// notice keeps a prefix of that window, so the card is not handed an
/// 80-character one-line stub.
public enum AgentFailureNotice {
    /// Lines the peek reserves for the message under the title and above the action row.
    public static let lineLimit = 10
    /// Characters that fit one line of that card at its reading size.
    public static let charactersPerLine = 72
    /// The whole notice the card can draw. `lineLimit` times `charactersPerLine`.
    public static var capacity: Int { lineLimit * charactersPerLine }

    /// The failed-card notice. A missing detail uses the same fallback the card already speaks.
    public static func forCard(_ detail: String?) -> String {
        fit(detail ?? "The agent stopped with an error")
    }

    /// Trimmed notice, with internal line breaks kept. At most `capacity` characters.
    public static func fit(_ raw: String) -> String {
        let trimmed = AgentHealthBox.trimmedDetail(raw)
        if trimmed.count <= capacity { return trimmed }
        let budget = capacity - 1
        let head = trimmed.prefix(budget)
        let tail = head.suffix(48)
        var cut = head.endIndex
        if let index = tail.lastIndex(where: Self.isBreak), head.distance(from: head.startIndex, to: index) > 0 {
            cut = index
        }
        let prefix = AgentHealthBox.trimmedDetail(String(head[..<cut]))
        if prefix.isEmpty { return "…" }
        return prefix + "…"
    }

    /// A space, tab, newline, carriage return, or no-break space. A zero-width space is not a break.
    private static func isBreak(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return false }
        return AgentHealthBox.blankScalars.contains(scalar)
    }
}

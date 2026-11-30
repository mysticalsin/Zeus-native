import Foundation

/// Local Whisper prompt-echo recovery adapted from OpenWhispr's MIT-licensed
/// dictionaryEchoFilter.js and audioManager.js at e2f96ef01579f88a187a4179b357119208b50ab7.
/// See NOTICES.md. A retry decodes the same audio without vocabulary bias; it never
/// removes words merely because they appear in a dictionary and never calls a cloud engine.
public enum WhisperPromptRecovery {
    public struct Attempt: Equatable, Sendable {
        public let prompt: String
        public let skipVoiceActivityDetection: Bool
    }

    /// A whole hint-list recital or a looped hint word is suspicious. One or two ordinary
    /// dictionary terms are valid short dictation, so they do not trigger a retry.
    public static func shouldRetry(_ text: String, sentPrompt: String) -> Bool {
        let prompt = withoutNamesPrefix(sentPrompt)
        let words = normalized(withoutNamesPrefix(text)).split(separator: " ").map(String.init)
        let promptWords = Set(normalized(prompt).split(separator: " ").map(String.init))
        guard words.count >= 3, !promptWords.isEmpty else { return false }
        let unique = Set(words)
        let shared = unique.intersection(promptWords).count
        guard Double(shared) / Double(unique.count) >= 0.9 else { return false }
        let terms = prompt.components(separatedBy: CharacterSet(charactersIn: ",、，"))
            .map(normalized).filter { !$0.isEmpty }
        let wholeList = terms.count >= 3 && Double(shared) / Double(promptWords.count) >= 0.7
        var counts: [String: Int] = [:]
        for word in words { counts[word, default: 0] += 1 }
        return wholeList || counts.values.contains { $0 >= 3 }
    }

    /// At most two local decodes. A prompt-free answer is kept even when it confirms the
    /// same dictionary words: those can be what the person actually said. Errors propagate
    /// through the engine's existing error path; no suspect text is silently substituted.
    public static func transcribe(sentPrompt: String, decode: (Attempt) async throws -> String) async throws -> String {
        try Task.checkCancellation()
        let initial = try await decode(Attempt(prompt: sentPrompt, skipVoiceActivityDetection: false))
        try Task.checkCancellation()
        guard shouldRetry(initial, sentPrompt: sentPrompt) else { return initial }
        let recovered = try await decode(Attempt(prompt: "", skipVoiceActivityDetection: true))
        try Task.checkCancellation()
        return recovered
    }

    /// Words for a transcript the recovery already judged.
    ///
    /// An empty transcript stays quiet. A whole hint-list recital or a looped hint
    /// word speaks Retry. Other speech speaks Kept. The prompt is not spoken.
    /// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
    /// U+200B, U+000B, and U+3000 stay.
    public static func recoveryReadout(text: String, sentPrompt: String, note: String = "") -> String {
        PromptRecoveryReadout.title(text: text, sentPrompt: sentPrompt, note: note)
    }

    private static func withoutNamesPrefix(_ text: String) -> String {
        let trimmed = NamesPrefixBox.trimmedText(text)
        return trimmed.lowercased().hasPrefix("names:") ? String(trimmed.dropFirst(6)) : trimmed
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The blank check for the names-prefix trim.
/// This type does not read a vault, a file, or a clock.
public enum NamesPrefixBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a prompt is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedText(_ raw: String) -> String {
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

/// Words for a transcript the recovery already judged.
///
/// An empty transcript stays quiet. A recital or a looped hint word speaks first,
/// then other speech. The prompt is not spoken. A note is trimmed to space, tab,
/// newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum PromptRecoveryReadout {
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

    /// Empty when the transcript trims to nothing. Otherwise Retry or Kept, then the trimmed note.
    public static func title(text: String, sentPrompt: String, note: String) -> String {
        guard !trimmedNote(text).isEmpty else { return "" }
        let head = WhisperPromptRecovery.shouldRetry(text, sentPrompt: sentPrompt) ? "Retry" : "Kept"
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

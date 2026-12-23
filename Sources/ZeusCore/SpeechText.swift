import Foundation

/// Cuts streamed text into sentences so speech can start before the reply is complete.
public struct SentenceSplitter: Sendable {
    private var buffer = ""
    private var spokeClause = false

    public init() {}

    public mutating func feed(_ text: String) -> [String] {
        buffer += text
        var sentences: [String] = []
        var start = buffer.startIndex
        var index = buffer.startIndex
        while index < buffer.endIndex {
            let character = buffer[index]
            let next = buffer.index(after: index)
            var endsSentence = ".!?…".contains(character) && next < buffer.endIndex && buffer[next].isWhitespace
            if endsSentence, Self.endsEllipsis(buffer, at: index) {
                // "Fine... that works." is one clause. Hold until the next word shows; a capital starts a new sentence.
                let following = buffer[next...].first { !$0.isWhitespace }
                endsSentence = following.map(\.isUppercase) ?? false
                if following == nil { break }
            }
            if endsSentence || character == "\n" {
                let sentence = SplitSentenceBox.trimmedSentence(String(buffer[start...index]))
                if sentence.count > 1 { sentences.append(sentence) }
                start = next
            }
            index = next
        }
        buffer = String(buffer[start...])
        if !sentences.isEmpty { spokeClause = true }
        if !spokeClause {
            var early = takeEarlyClause()
            if early == nil { early = takeLongFirstWords() }
            if let early {
                sentences.append(early)
                spokeClause = true
            }
        }
        return sentences
    }

    private static func endsEllipsis(_ text: String, at index: String.Index) -> Bool {
        if text[index] == "\u{2026}" { return true }
        guard text[index] == ".", index > text.startIndex else { return false }
        let one = text.index(before: index)
        guard text[one] == ".", one > text.startIndex else { return false }
        return text[text.index(before: one)] == "."
    }

    /// The first comma or semicolon clause, so speech can start before the sentence ends.
    private mutating func takeEarlyClause() -> String? {
        guard let range = buffer.range(of: ", ") ?? buffer.range(of: "; ") else { return nil }
        let head = EarlyClauseBox.trimmedClause(String(buffer[..<range.lowerBound]))
        guard head.split(whereSeparator: \.isWhitespace).count >= 3 else { return nil }
        buffer = String(buffer[range.upperBound...])
        return head + ","
    }

    /// A long first sentence with no comma: speak its first `firstChunkWords` complete words so audio
    /// starts while the rest is still being written. Only a word followed by whitespace counts as complete.
    public static let firstChunkWords = 12

    private mutating func takeLongFirstWords() -> String? {
        var count = 0
        var index = buffer.startIndex
        var inWord = false
        while index < buffer.endIndex {
            let character = buffer[index]
            if character.isWhitespace {
                if inWord {
                    count += 1
                    inWord = false
                    if count == Self.firstChunkWords {
                        let head = LongFirstWordsBox.trimmedHead(String(buffer[..<index]))
                        buffer = String(buffer[index...])
                        return head
                    }
                }
            } else {
                inWord = true
            }
            index = buffer.index(after: index)
        }
        return nil
    }

    /// Whatever is left once the reply has finished.
    public mutating func flush() -> String? {
        defer { buffer = "" }
        let rest = SentenceFlushBox.trimmedRest(buffer)
        return rest.isEmpty ? nil : rest
    }
}

/// Maps a short spoken answer to an approval verdict ("ok", "no", "go ahead", "oui"…).
/// Saying no is loose: any no word anywhere denies. Saying yes is strict: the whole utterance has to be
/// approval words plus filler, so a question or a refusal that happens to contain one never approves.
public enum ApprovalPhrases {
    static let allow = ["ok", "okay", "yes", "yeah", "yep", "sure", "approve", "approved", "allow", "go ahead",
                        "do it", "go for it", "accept", "oui", "vas-y", "d'accord", "i approve", "vas y", "c'est bon", "approuve",
                        "allez-y", "allez y", "fais-le", "fais le", "bien s\u{FB}r"]
    static let deny = ["no", "nope", "deny", "denied", "stop", "don't", "do not", "cancel", "reject", "block", "non"]
    /// Words that may sit beside a yes without changing it. None of them approves on its own.
    static let filler = ["please", "thanks", "thank you", "um", "uh", "oh", "well", "then", "now", "hey", "zeus", "it", "that", "this", "and",
                         "merci", "s'il te plaît", "s'il vous plaît"]

    /// With your own keywords (Settings > Voice): `approve` replaces the built-in yes words, `deny` adds to
    /// the built-in no words (negatives always win), and `open` hands the request back to the agent's app (`.ask`).
    public static func verdict(for transcript: String, approve: [String], deny extraDeny: [String], open: [String]) -> HookDecision.Verdict? {
        let words = spokenWords(transcript)
        guard !words.isEmpty, words.count <= 6 else { return nil } // a long sentence is a question, not an answer
        let text = " " + words.joined(separator: " ") + " "
        func contains(_ phrases: [String]) -> Bool {
            phrases.contains { phrase in
                let wanted = spokenWords(phrase).joined(separator: " ")
                return !wanted.isEmpty && text.contains(" \(wanted) ")
            }
        }
        if contains(deny + extraDeny) { return .deny }
        if contains(open) { return .ask }
        return isWholeApproval(words, approve: approve.isEmpty ? allow : approve) ? .allow : nil
    }

    public static func verdict(for transcript: String) -> HookDecision.Verdict? {
        verdict(for: transcript, approve: [], deny: [], open: [])
    }

    /// Whether a spoken answer may resolve a card of this risk. A high-risk card can be denied or opened by
    /// voice, but only a click or a key approves it.
    public static func voiceMayApply(_ verdict: HookDecision.Verdict, risk: HookEvent.Risk) -> Bool {
        !(verdict == .allow && risk == .high)
    }

    /// Lowercased words. Speech engines write the apostrophe as U+2019 or U+02BC; both become "'" so
    /// "don’t" stays one word.
    private static func spokenWords(_ text: String) -> [String] {
        var plain = text.lowercased()
        for mark in ["\u{2019}", "\u{2018}", "\u{02BC}"] { plain = plain.replacingOccurrences(of: mark, with: "'") }
        return plain.components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'-")).inverted)
            .filter { !$0.isEmpty }
    }

    /// True when `words` splits completely into approval phrases and filler, with at least one approval.
    private static func isWholeApproval(_ words: [String], approve: [String]) -> Bool {
        let yes = approve.map(spokenWords).filter { !$0.isEmpty }
        let extra = filler.map(spokenWords)
        func covers(from start: Int, approved: Bool) -> Bool {
            guard start < words.count else { return approved }
            func matches(_ phrase: [String]) -> Bool {
                start + phrase.count <= words.count && Array(words[start..<(start + phrase.count)]) == phrase
            }
            return yes.contains { matches($0) && covers(from: start + $0.count, approved: true) }
                || extra.contains { matches($0) && covers(from: start + $0.count, approved: approved) }
        }
        return covers(from: 0, approved: false)
    }
}

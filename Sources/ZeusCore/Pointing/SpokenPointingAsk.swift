import Foundation

/// A spoken "point at" or "show me" that becomes one guidance proposal.
/// The allowlist runs before anything is shown. This path never builds an open, insert,
/// clipboard, or link draft, and it does not read model tool calls.
public enum SpokenPointingAsk {
    public struct Show: Equatable, Sendable {
        public var spoken: String
        public var bolt: String
        public var targetID: String

        public init(spoken: String, bolt: String, targetID: String) {
            self.spoken = spoken
            self.bolt = bolt
            self.targetID = targetID
        }
    }

    /// What to say when the point stays off the guide.
    public struct Held: Equatable, Sendable {
        public var spoken: String
        public var bolt: String

        public init(spoken: String, bolt: String) {
            self.spoken = spoken
            self.bolt = bolt
        }
    }

    public static let notFound = Held(
        spoken: "I couldn't find that on screen, so I'll keep going.",
        bolt: "Not found"
    )
    public static let secret = Held(
        spoken: "I won't point at that.",
        bolt: "Secret"
    )

    /// True when the words ask to point at something on screen.
    public static func isAsk(_ utterance: String) -> Bool {
        askedLabel(in: utterance) != nil
    }

    /// The model must not invent a point. True for a guide ask, and for a bare secret point ask.
    public static func blocksModel(_ utterance: String) -> Bool {
        isAsk(utterance) || isBareSecretAsk(utterance)
    }

    /// The line to speak when `show` did not draw a guide. Nil when these words are not a point ask.
    public static func held(_ utterance: String) -> Held? {
        if isBareSecretAsk(utterance) { return secret }
        if isAsk(utterance) { return notFound }
        return nil
    }

    /// The guide to draw, after the allowlist admits one click target. Nil when the words
    /// are not a point, the target is missing or secure, or the gate refuses.
    public static func show(in utterance: String, candidates: [PointingProposalCandidate]) -> Show? {
        guard let ask = askedLabel(in: utterance) else { return nil }
        guard let match = best(ask.phrase, in: candidates) else { return nil }
        let name = match.label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let summary = String("\(ask.verb) \(name)".prefix(160))
        let draft = PointingProposalDraft(
            id: "spoken-point",
            kind: "guidance",
            tool: "awaitClick",
            targetID: match.id,
            arguments: [:],
            summary: summary
        )
        let decisions = PointingProposalGate.decide(
            [draft], candidates: candidates, focusedFieldIsSecure: false, admittedThisTurn: 0)
        guard decisions.count == 1, case .guide(let proposal) = decisions[0],
              proposal.tool == .awaitClick, proposal.targetID == match.id else { return nil }
        let bolt = PointerGuideCaptionSplit.oneLine(summary)
            ?? PointerGuideCaptionSplit.boltText(name)
            ?? "Here"
        guard PointerGuideCaptionSplit.boltText(bolt) == bolt else { return nil }
        return Show(spoken: "\(name) is right here.", bolt: bolt, targetID: match.id)
    }

    /// One line of text read off the screen, when the accessibility tree had no matching control.
    public struct ScreenTextBox: Equatable, Sendable {
        public var id: String
        public var text: String

        public init(id: String, text: String) {
            self.id = id
            self.text = text
        }
    }

    /// The same allowlist as a control label, applied to OCR lines. A secret word is not a guide.
    /// Screen-text ids are not accessibility target ids, so this does not send them through that gate.
    public static func screenTextGuide(in utterance: String, boxes: [ScreenTextBox]) -> Show? {
        guard let ask = askedLabel(in: utterance) else { return nil }
        let candidates = boxes.map { PointingProposalCandidate(id: $0.id, isSecure: false, label: $0.text) }
        guard let match = best(ask.phrase, in: candidates) else { return nil }
        let name = match.label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !isBareSecret(name), screenTextID(match.id) else { return nil }
        let summary = String("\(ask.verb) \(name)".prefix(160))
        let bolt = PointerGuideCaptionSplit.oneLine(summary)
            ?? PointerGuideCaptionSplit.boltText(name)
            ?? "Here"
        guard PointerGuideCaptionSplit.boltText(bolt) == bolt else { return nil }
        return Show(spoken: "\(name) is right here.", bolt: bolt, targetID: match.id)
    }

    /// An OCR box id. Letters, digits, hyphen, and underscore, bounded like a proposal id.
    private static func screenTextID(_ id: String) -> Bool {
        let bytes = Array(id.utf8)
        return (1...64).contains(bytes.count) && bytes.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 95
        }
    }

    private static let leads: [(prefix: String, verb: String)] = [
        ("point at ", "Point at"),
        ("point to ", "Point at"),
        ("point out ", "Point at"),
        ("show me where ", "Point at"),
        ("show me ", "Point at"),
        ("highlight ", "Highlight"),
        ("outline ", "Outline"),
        ("where is ", "Point at"),
        ("where s ", "Point at"),
    ]

    private static func askedLabel(in utterance: String) -> (verb: String, phrase: String)? {
        guard let asked = asked(in: utterance), !isBareSecret(asked.phrase) else { return nil }
        return asked
    }

    /// The point phrase, including a bare secret. Nil for schemes, "how", and anything that is not a point.
    private static func asked(in utterance: String) -> (verb: String, phrase: String)? {
        let raw = utterance.lowercased()
        if raw.contains("://") || raw.contains("javascript:") || raw.contains("data:") || raw.contains("file:")
            || raw.contains("mailto:") || raw.contains("about:") || raw.contains("blob:") {
            return nil
        }
        let key = normalized(utterance)
        guard !key.isEmpty else { return nil }
        for lead in leads where key.hasPrefix(lead.prefix) {
            var rest = String(key.dropFirst(lead.prefix.count))
            if rest.hasPrefix("how ") || rest == "how" { return nil }
            var words = rest.split(separator: " ").map(String.init)
            while let first = words.first, ["the", "a", "an"].contains(first) { words.removeFirst() }
            rest = words.joined(separator: " ")
            guard !rest.isEmpty, rest.count <= 80 else { return nil }
            return (lead.verb, rest)
        }
        return nil
    }

    private static func isBareSecretAsk(_ utterance: String) -> Bool {
        guard let asked = asked(in: utterance) else { return false }
        return isBareSecret(asked.phrase)
    }

    private static let trailingUINouns: Set<String> = [
        "button", "icon", "menu", "tab", "field", "link", "toggle",
        "switch", "box", "bar", "control", "item", "option",
    ]

    private static func best(_ phrase: String, in candidates: [PointingProposalCandidate]) -> PointingProposalCandidate? {
        let need = tokens(phrase)
        guard !need.isEmpty else { return nil }
        if let direct = match(need, in: candidates) {
            return direct
        }
        // Only if the exact phrase missed, try stripping a trailing generic UI noun
        // (e.g. "share button" -> "share") while still blocking bare secrets like "password field".
        guard need.count >= 2, let last = need.last, trailingUINouns.contains(last) else { return nil }
        let trimmed = Array(need.dropLast())
        guard !isBareSecret(trimmed.joined(separator: " ")) else { return nil }
        return match(trimmed, in: candidates)
    }

    private static func match(_ need: [String], in candidates: [PointingProposalCandidate]) -> PointingProposalCandidate? {
        let exact = candidates.filter { candidate in
            let name = candidate.label.trimmingCharacters(in: .whitespacesAndNewlines)
            return !name.isEmpty && tokens(name) == need
        }
        if exact.contains(where: { $0.isSecure || isBareSecret($0.label) }) { return nil }
        let matches = candidates.filter { candidate in
            guard !candidate.isSecure else { return false }
            let name = candidate.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return false }
            let words = tokens(name)
            return words == need || contains(words, phrase: need)
        }
        return matches.sorted { a, b in
            let aExact = tokens(a.label) == need
            let bExact = tokens(b.label) == need
            if aExact != bExact { return aExact }
            if a.label.count != b.label.count { return a.label.count < b.label.count }
            return false
        }.first
    }

    private static let secretContainerNouns: Set<String> = trailingUINouns.union(["input"])

    /// A label that is only a secret word or a secret phrase (with optional trailing UI container
    /// words such as "field", "text field", "bar", or "box"). A longer control such as "Change
    /// password" or "Password settings" is not this, so a point at that button can still land.
    private static func isBareSecret(_ label: String) -> Bool {
        var words = tokens(label)
        guard !words.isEmpty else { return false }
        if words.count >= 2, let last = words.last, secretContainerNouns.contains(last) {
            words.removeLast()
            if words.count >= 2, words.last == "text" {
                words.removeLast()
            }
        }
        let phrase = words.joined(separator: " ")
        if DriveStep.secretPhrases.contains(phrase) { return true }
        return !words.isEmpty && words.allSatisfy { DriveStep.secretWords.contains($0) }
    }

    private static func contains(_ words: [String], phrase: [String]) -> Bool {
        guard !phrase.isEmpty, words.count >= phrase.count else { return false }
        for start in 0...(words.count - phrase.count) {
            if Array(words[start..<(start + phrase.count)]) == phrase { return true }
        }
        return false
    }

    private static func normalized(_ text: String) -> String {
        tokens(text).joined(separator: " ")
    }

    /// Words of a point ask, for callers that decide a miss still draws.
    public static func words(in utterance: String) -> [String] { tokens(utterance) }

    private static func tokens(_ text: String) -> [String] {
        let folded = text.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .lowercased()
        let spaced = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(spaced).split(whereSeparator: \.isWhitespace).map(String.init)
    }
}

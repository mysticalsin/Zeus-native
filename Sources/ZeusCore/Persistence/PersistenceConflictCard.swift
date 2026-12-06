import Foundation

/// What a person sees when a scene keeps their edits, or a save leaves the file in place.
///
/// Reading order is the outcome, then what stayed or changed, then one primary action.
/// Keep yours, or keep the saved copy, is that action. A suggestion is a second action
/// only when every offered value can be shown in full. The card is instruction text on
/// paper. It does not use the red mark, it does not move, and showing it changes nothing.
public struct PersistenceConflictCard: Equatable, Sendable {
    public enum Record: Equatable, Sendable {
        case scene
        case jobs
    }

    public var title: String
    public var detail: String
    public var primaryAction: String
    public var secondaryAction: String?
    /// Values for Use the suggestion. Empty unless that action is on the card.
    public var suggestedFields: [String: String]
    public var voiceOverLabel: String
    public var keyboardActions: [String]
    public var focusOrder: [String]
    public var ink: GuidancePrivacyLog.RGB
    public var paper: GuidancePrivacyLog.RGB
    public var textContrast: Double
    public var reduceMotion: String

    public static let keepYours = "Keep yours"
    public static let useSuggestion = "Use the suggestion"
    public static let keepSavedCopy = "Keep the saved copy"
    public static let fileTitle = "This save did not replace the file"
    public static let reduceMotionLine = "The card appears at once."

    /// A field conflict. `preserved` is what stayed. `applied` is what else changed.
    /// `kept` and `suggested` are the values already on the object and the ones that were refused.
    /// An empty `preserved` list is not a conflict, so there is no card.
    public static func scene(objectID: String, preserved: [String], applied: [String],
                             kept: [String: String], suggested: [String: String]) -> PersistenceConflictCard? {
        let preservedKeys = unique(preserved)
        guard !preservedKeys.isEmpty else { return nil }
        var keptLines: [String] = []
        var suggestionLines: [String] = []
        var changedLines: [String] = []
        var fields: [String: String] = [:]
        var named = 0
        var privateKept = false
        var offerSuggestion = true

        for key in preservedKeys {
            guard let name = phrase(key), !isPrivate(key) else {
                privateKept = true
                offerSuggestion = false
                continue
            }
            named += 1
            if let shown = quotable(kept[key] ?? "") {
                keptLines.append("\(name) stays \"\(shown)\".")
            } else {
                keptLines.append("\(name) stayed as you set it.")
                offerSuggestion = false
            }
            if let verbatim = verbatim(suggested[key] ?? "") {
                fields[key] = verbatim
                suggestionLines.append("The suggestion for \(name) is \"\(verbatim)\".")
            } else {
                offerSuggestion = false
            }
        }
        if privateKept {
            keptLines.append("A private value stayed as you set it.")
        }
        guard named > 0 || privateKept else { return nil }
        if !offerSuggestion || fields.count != named {
            fields = [:]
            suggestionLines = []
        }

        for key in unique(applied) where !preservedKeys.contains(key) {
            guard let name = phrase(key), !isPrivate(key) else {
                changedLines.append("A private value was updated.")
                continue
            }
            if let shown = quotable(kept[key] ?? suggested[key] ?? "") {
                changedLines.append("\(name) is now \"\(shown)\".")
            } else {
                changedLines.append("\(name) was updated.")
            }
        }

        let detail = (keptLines + suggestionLines + changedLines).joined(separator: " ")
        guard !detail.isEmpty else { return nil }
        let title = phrase(objectID).map { "Your edits to \($0) stayed" } ?? "Your edits stayed"
        let secondary = fields.isEmpty ? nil : PersistenceConflictCard.useSuggestion
        return PersistenceConflictCard(title: title, detail: detail, primaryAction: keepYours,
                                       secondaryAction: secondary, suggestedFields: fields)
    }

    /// A generation mismatch. The numbers choose whether this is a conflict.
    /// They are not written on the card. The same mismatch always produces the same card.
    public static func file(record: Record, expected: Int, found: Int) -> PersistenceConflictCard? {
        guard expected >= 0, found >= 0, expected != found else { return nil }
        let detail: String
        switch record {
        case .scene:
            detail = "The scene already on this Mac was left as it is."
        case .jobs:
            detail = "The saved work already on this Mac was left as it is."
        }
        return PersistenceConflictCard(title: fileTitle, detail: detail, primaryAction: keepSavedCopy,
                                       secondaryAction: nil, suggestedFields: [:])
    }

    private init(title: String, detail: String, primaryAction: String, secondaryAction: String?,
                 suggestedFields: [String: String]) {
        self.title = title
        self.detail = detail
        self.primaryAction = primaryAction
        self.secondaryAction = secondaryAction
        self.suggestedFields = suggestedFields
        let actions = [primaryAction] + (secondaryAction.map { [$0] } ?? [])
        self.keyboardActions = actions
        self.focusOrder = [title, detail] + actions
        let spoken = [title + "."] + [detail] + actions.map { $0.hasSuffix(".") ? $0 : $0 + "." }
        self.voiceOverLabel = spoken.joined(separator: " ")
        self.ink = GuidancePrivacyLog.instructionInk
        self.paper = GuidancePrivacyLog.instructionPaper
        self.textContrast = GuidancePrivacyLog.contrastRatio(GuidancePrivacyLog.instructionInk, GuidancePrivacyLog.instructionPaper)
        self.reduceMotion = PersistenceConflictCard.reduceMotionLine
    }

    private static func unique(_ keys: [String]) -> [String] {
        var seen: [String] = []
        for key in keys where !seen.contains(key) {
            seen.append(key)
        }
        return seen.sorted()
    }

    private static func phrase(_ key: String) -> String? {
        guard (1...40).contains(key.count) else { return nil }
        let scalars = Array(key.unicodeScalars)
        guard scalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-" }) else { return nil }
        var words: [String] = []
        var current = ""
        func flush() {
            if !current.isEmpty {
                words.append(current.lowercased())
                current = ""
            }
        }
        for scalar in scalars {
            if scalar == "_" || scalar == "-" {
                flush()
                continue
            }
            if CharacterSet.uppercaseLetters.contains(scalar) {
                flush()
            }
            current.append(Character(scalar))
        }
        flush()
        guard let first = words.first, !first.isEmpty else { return nil }
        if isPrivate(words.joined(separator: " ")) { return nil }
        let head = String(first.prefix(1)).uppercased() + first.dropFirst()
        return ([head] + words.dropFirst()).joined(separator: " ")
    }

    private static func isPrivate(_ text: String) -> Bool {
        let folded = text.lowercased()
        let needles = ["password", "passcode", "passphrase", "one-time", "otp", "cvv", "cvc", "card number", "payment"]
        return needles.contains { folded.contains($0) }
    }

    /// A value safe to quote. Longer text is shortened. Nil means the card must not quote it.
    private static func quotable(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= SceneSnapshotStore.maxFieldLength else { return nil }
        if isPrivate(trimmed) { return nil }
        if trimmed.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 || $0 == "\"" || $0 == "“" || $0 == "”" }) {
            return nil
        }
        if trimmed.count <= 80 { return trimmed }
        let end = trimmed.index(trimmed.startIndex, offsetBy: 79)
        return String(trimmed[..<end]) + "…"
    }

    /// The suggestion is stored only when the person can read all of it.
    private static func verbatim(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let shown = quotable(trimmed), shown == trimmed else { return nil }
        return trimmed
    }
}

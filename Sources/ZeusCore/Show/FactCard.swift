import Foundation

/// Facts checked by a person for one curated topic. After 180 days the card shows its date and the
/// board may no longer call anything the latest.
public struct FactCard: Equatable, Sendable, Identifiable {
    public static let freshDays = 180

    public var id: String
    /// The question the card answers, in the board's language.
    public var question: String
    /// ISO date the facts were checked, "2026-12-22".
    public var checkedOn: String
    public var claims: [FactClaim]
    /// One plain sentence per fact, for a model writing about the topic.
    public var notes: [String]
    /// Units that must never be stated, lowercased, because no figure is published.
    public var forbiddenUnits: [String]
    /// Words naming things that can only push or pull downward.
    public var downwardOnly: [String]

    public init(id: String, question: String, checkedOn: String, claims: [FactClaim] = [], notes: [String] = [],
                forbiddenUnits: [String] = [], downwardOnly: [String] = []) {
        self.id = id
        self.question = question
        self.checkedOn = checkedOn
        self.claims = claims
        self.notes = notes
        self.forbiddenUnits = forbiddenUnits
        self.downwardOnly = downwardOnly
    }

    /// True more than 180 days after the check, or when the date cannot be read.
    public func isStale(on today: Date) -> Bool {
        guard let checked = Self.date(checkedOn) else { return true }
        return today.timeIntervalSince(checked) > Double(Self.freshDays) * 86_400
    }

    /// The line for the provenance strip.
    public func provenance(language: String) -> String {
        (language.lowercased().hasPrefix("fr") ? "Faits vérifiés le " : "Facts checked ") + checkedOn
    }

    /// The claim with the same value and unit, if the card holds one.
    public func claim(matching fact: FactClaim) -> FactClaim? {
        claims.first { $0.value == fact.value && ShowLint.fold($0.unit) == ShowLint.fold(fact.unit) }
    }

    public func promptLines(language: String) -> String {
        notes.map { "- " + $0 }.joined(separator: "\n")
    }

    private static func date(_ iso: String) -> Date? {
        let parts = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let utc = TimeZone(identifier: "UTC") else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

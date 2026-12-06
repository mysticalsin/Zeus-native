import Foundation

/// Compares two supplied visual-cue traces.
///
/// The traces are in-memory marks. This type does not read a recording, a hash,
/// or a wall clock. `referenceParity` stays `unmeasured`. A soft digest, or a
/// cited tip that is not the checkout tip, makes the citation `void` and
/// `structureAgrees` false. Agreement of two fixture traces is not F38 parity.
public struct VoiceVisualBeatMark: Equatable, Sendable {
    public var id: String
    public var phraseId: String
    public var atMs: Int
    public init(id: String, phraseId: String, atMs: Int) {
        self.id = id
        self.phraseId = phraseId
        self.atMs = atMs
    }
}

/// A summary offered in place of a recording. Every digest is void.
public enum VoiceVisualBeatDigest: Equatable, Sendable {
    case soft
}

public struct VoiceVisualBeatCompareReport: Equatable, Sendable {
    public let citation: String
    public let tip: String
    public let tipExact: Bool
    public let missing: [String]
    public let extra: [String]
    public let orderChanged: Bool
    public let phraseChanged: Bool
    public let maxOnsetErrorMs: Int
    /// True only for a tip-exact citation whose ids, order, phrases, and onsets
    /// sit inside the budget. A void citation is never agreement.
    public let structureAgrees: Bool

    /// F38 reference parity. The stored citation cannot change this.
    public var referenceParity: String { VoiceVisualBeatCompare.parity }
}

public enum VoiceVisualBeatCompare {
    public static let parity = "unmeasured"
    public static let voidCitation = "void"
    /// Fixture onset window. Not a hardware percentile.
    public static let onsetBudgetMs = 40
    public static let maxAtMs = 3_600_000

    public static func marks(in events: [VoiceVisualEvent]) throws -> [VoiceVisualBeatMark] {
        var marks: [VoiceVisualBeatMark] = []
        var seen = Set<String>()
        for event in events {
            guard let cue = event.cue else { continue }
            let mark = try validated(id: cue.cueId, phraseId: cue.phraseId, atMs: cue.atMs)
            guard seen.insert(mark.id).inserted else { throw VoiceVisualFailure.conflictingDuplicate }
            marks.append(mark)
            guard marks.count <= VoiceVisualLimits.maxObjects else { throw VoiceVisualFailure.oversized("beats") }
        }
        guard !marks.isEmpty else { throw VoiceVisualFailure.missingField("beats") }
        return marks
    }

    public static func compare(reference: [VoiceVisualBeatMark], candidate: [VoiceVisualBeatMark],
                               checkoutTip: String, citedTip: String,
                               digest: VoiceVisualBeatDigest? = nil) throws -> VoiceVisualBeatCompareReport {
        try requireCheckoutTip(checkoutTip)
        let referenceMarks = try validated(reference, name: "reference")
        let candidateMarks = try validated(candidate, name: "candidate")
        let tipExact = digest == nil && citedTip == checkoutTip
        let difference = diff(reference: referenceMarks, candidate: candidateMarks)
        let agrees = tipExact
            && difference.missing.isEmpty
            && difference.extra.isEmpty
            && !difference.orderChanged
            && !difference.phraseChanged
            && difference.maxOnsetErrorMs <= onsetBudgetMs
        return VoiceVisualBeatCompareReport(
            citation: tipExact ? parity : voidCitation,
            tip: citedTip,
            tipExact: tipExact,
            missing: difference.missing,
            extra: difference.extra,
            orderChanged: difference.orderChanged,
            phraseChanged: difference.phraseChanged,
            maxOnsetErrorMs: difference.maxOnsetErrorMs,
            structureAgrees: agrees)
    }

    private struct Difference {
        var missing: [String]
        var extra: [String]
        var orderChanged: Bool
        var phraseChanged: Bool
        var maxOnsetErrorMs: Int
    }

    private static func diff(reference: [VoiceVisualBeatMark], candidate: [VoiceVisualBeatMark]) -> Difference {
        let referenceIDs = reference.map(\.id)
        let candidateIDs = candidate.map(\.id)
        let referenceSet = Set(referenceIDs)
        let candidateSet = Set(candidateIDs)
        let missing = referenceIDs.filter { !candidateSet.contains($0) }
        let extra = candidateIDs.filter { !referenceSet.contains($0) }
        let sharedReference = referenceIDs.filter { candidateSet.contains($0) }
        let sharedCandidate = candidateIDs.filter { referenceSet.contains($0) }
        var byID: [String: VoiceVisualBeatMark] = [:]
        for mark in candidate { byID[mark.id] = mark }
        var phraseChanged = false
        var maxError = 0
        for mark in reference {
            guard let other = byID[mark.id] else { continue }
            if mark.phraseId != other.phraseId { phraseChanged = true }
            let delta = mark.atMs > other.atMs ? mark.atMs - other.atMs : other.atMs - mark.atMs
            if delta > maxError { maxError = delta }
        }
        return Difference(missing: missing, extra: extra, orderChanged: sharedReference != sharedCandidate,
                          phraseChanged: phraseChanged, maxOnsetErrorMs: maxError)
    }

    private static func validated(_ marks: [VoiceVisualBeatMark], name: String) throws -> [VoiceVisualBeatMark] {
        guard !marks.isEmpty else { throw VoiceVisualFailure.missingField(name) }
        guard marks.count <= VoiceVisualLimits.maxObjects else { throw VoiceVisualFailure.oversized(name) }
        var seen = Set<String>()
        var checked: [VoiceVisualBeatMark] = []
        for mark in marks {
            let next = try validated(id: mark.id, phraseId: mark.phraseId, atMs: mark.atMs)
            guard seen.insert(next.id).inserted else { throw VoiceVisualFailure.conflictingDuplicate }
            checked.append(next)
        }
        return checked
    }

    private static func validated(id: String, phraseId rawPhrase: String?, atMs: Int) throws -> VoiceVisualBeatMark {
        guard !id.isEmpty, id.count <= VoiceVisualLimits.maxIdLength else {
            throw id.isEmpty ? VoiceVisualFailure.missingField("id") : VoiceVisualFailure.oversized("id")
        }
        guard let phrase = rawPhrase, !phrase.isEmpty, phrase.count <= VoiceVisualLimits.maxIdLength else {
            let missing = rawPhrase == nil || rawPhrase?.isEmpty == true
            throw missing ? VoiceVisualFailure.missingField("phraseId") : VoiceVisualFailure.oversized("phraseId")
        }
        try rejectExecutable(id)
        try rejectExecutable(phrase)
        guard (0...maxAtMs).contains(atMs) else { throw VoiceVisualFailure.outOfRange("atMs") }
        return VoiceVisualBeatMark(id: id, phraseId: phrase, atMs: atMs)
    }

    private static func requireCheckoutTip(_ tip: String) throws {
        guard isTip(tip) else { throw VoiceVisualFailure.outOfRange("checkoutTip") }
    }

    private static func isTip(_ tip: String) -> Bool {
        tip.count == 40 && tip.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    private static func rejectExecutable(_ text: String) throws {
        let folded = text.lowercased()
        if folded.contains("://") || folded.contains("javascript:") || folded.contains("<script") || text.contains("\u{0000}") {
            throw VoiceVisualFailure.executableContent
        }
    }
}

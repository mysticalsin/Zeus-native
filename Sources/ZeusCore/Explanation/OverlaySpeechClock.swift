import Foundation

/// One measured speech chunk. `duration` is the provider's chunk length.
/// Nil means the chunk length has not been reported, so a word is refused once the
/// next phrase has started and is otherwise bounded only by that missing report.
public struct OverlayPhrase: Equatable, Sendable {
    public var id: String
    public var duration: Double?

    public init(id: String, duration: Double?) {
        self.id = id
        self.duration = duration
    }
}

/// A mark the overlay draws when the matching provider boundary arrives.
/// `wordIndex` nil waits for the phrase boundary. A value waits for that word.
public struct OverlayMark: Equatable, Sendable {
    public var id: String
    public var phraseID: String
    public var wordIndex: Int?
    public var sentenceIndex: Int?

    public init(id: String, phraseID: String, wordIndex: Int? = nil, sentenceIndex: Int? = nil) {
        self.id = id
        self.phraseID = phraseID
        self.wordIndex = wordIndex
        self.sentenceIndex = sentenceIndex
    }
}

/// A word or phrase boundary the speech provider already measured.
/// `time` is seconds from the start of this generation. Nothing here reads a clock.
public struct ProviderSpeechBoundary: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case phrase
        case word
    }

    public var generation: Int
    public var kind: Kind
    public var phraseID: String
    public var time: Double
    public var wordIndex: Int?

    public init(generation: Int, kind: Kind, phraseID: String, time: Double, wordIndex: Int? = nil) {
        self.generation = generation
        self.kind = kind
        self.phraseID = phraseID
        self.time = time
        self.wordIndex = wordIndex
    }
}

/// What one accepted or refused boundary did to the overlay.
/// On acceptance the audible phrase or word and `revealedMarkIDs` share `presentationTime`.
public struct OverlayClockStep: Equatable, Sendable {
    public var accepted: Bool
    public var presentationTime: Double
    public var audiblePhraseID: String?
    public var audibleWordIndex: Int?
    public var revealedMarkIDs: [String]
    public var revealedSentenceIndexes: [Int]
    public var visibleMarkIDs: [String]

    public init(accepted: Bool, presentationTime: Double, audiblePhraseID: String? = nil,
                audibleWordIndex: Int? = nil, revealedMarkIDs: [String] = [],
                revealedSentenceIndexes: [Int] = [], visibleMarkIDs: [String] = []) {
        self.accepted = accepted
        self.presentationTime = presentationTime
        self.audiblePhraseID = audiblePhraseID
        self.audibleWordIndex = audibleWordIndex
        self.revealedMarkIDs = revealedMarkIDs
        self.revealedSentenceIndexes = revealedSentenceIndexes
        self.visibleMarkIDs = visibleMarkIDs
    }
}

/// Overlay playback clock driven by provider word and phrase boundaries.
///
/// The playhead moves only when `apply` accepts a boundary. There is no wall-clock
/// advance and no words-per-minute estimate. A missing word stays hidden. Roadster
/// events are one caller of this type, not a branch inside it.
public struct OverlaySpeechClock: Equatable, Sendable {
    public static let maxTime = 21_600.0
    public static let maxPhrases = 64
    public static let maxMarks = 256

    public let generation: Int
    public private(set) var presentationTime: Double
    public private(set) var paused = false
    public private(set) var buffering = false
    public private(set) var cancelled = false
    public private(set) var rate = 1.0
    public private(set) var providerBoundaryCount = 0

    private let phrases: [OverlayPhrase]
    private let marks: [OverlayMark]
    private var phraseStart: [String: Double] = [:]
    private var visible: [String] = []
    private var acceptedWords: Set<String> = []

    /// False when phrase ids are empty, duplicated, or out of range, or a duration is unusable.
    public init?(phrases: [OverlayPhrase], marks: [OverlayMark], generation: Int) {
        guard generation >= 0, (1...Self.maxPhrases).contains(phrases.count) else { return nil }
        var seen: Set<String> = []
        for phrase in phrases {
            guard !phrase.id.isEmpty, seen.insert(phrase.id).inserted else { return nil }
            if let duration = phrase.duration {
                guard duration.isFinite, duration > 0, duration <= 300 else { return nil }
            }
        }
        guard marks.count <= Self.maxMarks else { return nil }
        let ids = Set(phrases.map(\.id))
        var kept: [OverlayMark] = []
        var markIDs: Set<String> = []
        for mark in marks {
            guard !mark.id.isEmpty, ids.contains(mark.phraseID), markIDs.insert(mark.id).inserted else { continue }
            if let word = mark.wordIndex, !(0...4_096).contains(word) { continue }
            var copy = mark
            if let sentence = mark.sentenceIndex, sentence < 0 { copy.sentenceIndex = nil }
            kept.append(copy)
        }
        self.generation = generation
        self.presentationTime = 0
        self.phrases = phrases
        self.marks = kept
    }

    /// After the first accepted boundary, a wall-gap schedule must not reveal a later mark.
    public var wallScheduleMayContinue: Bool { providerBoundaryCount == 0 }

    public mutating func pause() { paused = true }
    public mutating func resume() { paused = false }
    public mutating func setBuffering(_ buffering: Bool) { self.buffering = buffering }

    /// Ignores a non-finite, non-positive, or above-4 rate. The playhead stays put.
    public mutating func setRate(_ rate: Double) {
        guard rate.isFinite, rate > 0, rate <= 4 else { return }
        self.rate = rate
    }

    public mutating func cancel() { cancelled = true }

    public func visibleMarkIDs() -> [String] { visible }

    /// Moves the playhead to `boundary.time` when the boundary is in order.
    /// The returned step lists the voice identity and the marks that become visible together.
    public mutating func apply(_ boundary: ProviderSpeechBoundary) -> OverlayClockStep {
        guard !paused, !buffering, !cancelled, boundary.generation == generation else { return refused() }
        guard boundary.time.isFinite, boundary.time >= 0, boundary.time <= Self.maxTime else { return refused() }
        guard boundary.time >= presentationTime else { return refused() }
        switch boundary.kind {
        case .phrase:
            return applyPhrase(boundary)
        case .word:
            return applyWord(boundary)
        }
    }

    private mutating func applyPhrase(_ boundary: ProviderSpeechBoundary) -> OverlayClockStep {
        guard boundary.wordIndex == nil, let index = phrases.firstIndex(where: { $0.id == boundary.phraseID }) else {
            return refused()
        }
        guard phraseStart[boundary.phraseID] == nil, index == phraseStart.count else { return refused() }
        if index > 0 {
            let previous = phrases[index - 1]
            guard let previousStart = phraseStart[previous.id] else { return refused() }
            if let duration = previous.duration {
                guard let end = add(previousStart, duration), boundary.time >= end else { return refused() }
            }
        }
        phraseStart[boundary.phraseID] = boundary.time
        presentationTime = boundary.time
        providerBoundaryCount += 1
        let revealed = reveal(phraseID: boundary.phraseID, wordIndex: nil)
        return acceptedStep(phraseID: boundary.phraseID, wordIndex: nil, revealed: revealed)
    }

    private mutating func applyWord(_ boundary: ProviderSpeechBoundary) -> OverlayClockStep {
        guard let wordIndex = boundary.wordIndex, (0...4_096).contains(wordIndex) else { return refused() }
        guard let start = phraseStart[boundary.phraseID],
              let phrase = phrases.first(where: { $0.id == boundary.phraseID }) else { return refused() }
        let key = "\(boundary.phraseID)#\(wordIndex)"
        guard !acceptedWords.contains(key) else { return refused() }
        var end = Self.maxTime + 1
        if let duration = phrase.duration {
            guard let phraseEnd = add(start, duration) else { return refused() }
            end = phraseEnd
        }
        if let next = nextPhraseStart(after: boundary.phraseID) {
            end = min(end, next)
        }
        guard boundary.time >= start, boundary.time < end else { return refused() }
        acceptedWords.insert(key)
        presentationTime = boundary.time
        providerBoundaryCount += 1
        let revealed = reveal(phraseID: boundary.phraseID, wordIndex: wordIndex)
        return acceptedStep(phraseID: boundary.phraseID, wordIndex: wordIndex, revealed: revealed)
    }

    private func nextPhraseStart(after phraseID: String) -> Double? {
        guard let index = phrases.firstIndex(where: { $0.id == phraseID }), index + 1 < phrases.count else { return nil }
        return phraseStart[phrases[index + 1].id]
    }

    private mutating func reveal(phraseID: String, wordIndex: Int?) -> [String] {
        var revealed: [String] = []
        for mark in marks where mark.phraseID == phraseID && mark.wordIndex == wordIndex && !visible.contains(mark.id) {
            visible.append(mark.id)
            revealed.append(mark.id)
        }
        return revealed
    }

    private func acceptedStep(phraseID: String, wordIndex: Int?, revealed: [String]) -> OverlayClockStep {
        let sentences = sentenceIndexes(in: revealed)
        return OverlayClockStep(accepted: true, presentationTime: presentationTime, audiblePhraseID: phraseID,
                                 audibleWordIndex: wordIndex, revealedMarkIDs: revealed,
                                 revealedSentenceIndexes: sentences, visibleMarkIDs: visible)
    }

    private func sentenceIndexes(in ids: [String]) -> [Int] {
        var seen: Set<Int> = []
        var ordered: [Int] = []
        for id in ids {
            guard let sentence = marks.first(where: { $0.id == id })?.sentenceIndex, seen.insert(sentence).inserted else { continue }
            ordered.append(sentence)
        }
        return ordered.sorted()
    }

    private func refused() -> OverlayClockStep {
        OverlayClockStep(accepted: false, presentationTime: presentationTime, visibleMarkIDs: visible)
    }

    private func add(_ start: Double, _ duration: Double) -> Double? {
        let sum = start + duration
        guard sum.isFinite, sum <= Self.maxTime else { return nil }
        return sum
    }
}

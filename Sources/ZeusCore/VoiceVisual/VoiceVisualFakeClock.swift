import Foundation

/// Sample-clock foundation for a later playback scheduler.
///
/// The playhead moves only when a caller advances samples. It does not read a
/// wall clock, estimate words per minute, or talk to a TTS engine. Phrase spans
/// are cumulative sample counts. Cue timing is a pure function of that playhead.
/// `VoiceVisualSpeechPlayhead` is the clock that moves from phrase and word
/// boundaries. This one stays a sample counter. `PlaybackClock` and `CueScheduler`
/// should call one of those clocks instead of inventing time.
public struct VoiceVisualPhraseSpan: Equatable, Sendable {
    public var id: String
    public var startSample: Int
    public var sampleCount: Int
    public var endSample: Int { startSample + sampleCount }
    public init(id: String, startSample: Int, sampleCount: Int) {
        self.id = id
        self.startSample = startSample
        self.sampleCount = sampleCount
    }
}

public enum VoiceVisualCueTiming: Equatable, Sendable {
    /// Playhead has not reached `atMs`, or playback is paused.
    case waiting
    /// Playhead is inside the cue window. `onsetErrorMs` is how far past `atMs` it is.
    case due(onsetErrorMs: Int)
    /// Playhead is past the cue window. The scheduler decides whether to apply or skip.
    case late(latenessMs: Int)
    /// The generation was cancelled. The cue must not draw.
    case dropped
}

public struct VoiceVisualFakeClock: Equatable, Sendable {
    public static let defaultSampleRate = 16_000
    public private(set) var sampleRate: Int
    public private(set) var playhead: Int
    public private(set) var paused: Bool
    public private(set) var rate: Double
    public private(set) var generationId: String
    public private(set) var cancelled: Bool

    public init(sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate, generationId: String) throws {
        guard sampleRate >= 8_000, sampleRate <= 96_000 else { throw VoiceVisualFailure.outOfRange("sampleRate") }
        guard !generationId.isEmpty, generationId.count <= VoiceVisualLimits.maxIdLength else {
            throw VoiceVisualFailure.missingField("generationId")
        }
        self.sampleRate = sampleRate
        self.playhead = 0
        self.paused = false
        self.rate = 1
        self.generationId = generationId
        self.cancelled = false
    }

    /// Phrase spans laid end to end. Sample counts are the fixture's audio, not a guess.
    public static func spans(_ phrases: [(id: String, sampleCount: Int)]) throws -> [VoiceVisualPhraseSpan] {
        var start = 0
        var spans: [VoiceVisualPhraseSpan] = []
        var seen = Set<String>()
        for phrase in phrases {
            guard !phrase.id.isEmpty, phrase.id.count <= VoiceVisualLimits.maxIdLength else {
                throw VoiceVisualFailure.missingField("phrase")
            }
            guard seen.insert(phrase.id).inserted else { throw VoiceVisualFailure.conflictingDuplicate }
            guard phrase.sampleCount > 0, start <= Int.max - phrase.sampleCount else {
                throw VoiceVisualFailure.outOfRange("sampleCount")
            }
            spans.append(VoiceVisualPhraseSpan(id: phrase.id, startSample: start, sampleCount: phrase.sampleCount))
            start += phrase.sampleCount
        }
        return spans
    }

    public func milliseconds(for samples: Int) -> Int {
        guard samples > 0 else { return 0 }
        return Int((Double(samples) * 1000.0 / Double(sampleRate)).rounded(.down))
    }

    public var playheadMs: Int { milliseconds(for: playhead) }

    public mutating func pause() { paused = true }

    public mutating func resume() { paused = false }

    public mutating func setRate(_ next: Double) throws {
        guard next.isFinite, next >= 0.5, next <= 2 else { throw VoiceVisualFailure.outOfRange("rate") }
        rate = next
    }

    /// Moves the playhead by `samples` times `rate` when the clock is running.
    /// A paused or cancelled clock stays put.
    public mutating func advance(samples: Int) {
        guard !paused, !cancelled, samples > 0 else { return }
        let scaled = Int((Double(samples) * rate).rounded(.down))
        guard scaled > 0, playhead <= Int.max - scaled else { return }
        playhead += scaled
    }

    public mutating func seek(to samples: Int) throws {
        guard samples >= 0 else { throw VoiceVisualFailure.outOfRange("playhead") }
        playhead = samples
    }

    public mutating func cancelGeneration() {
        cancelled = true
        paused = true
    }

    public func phraseHasStarted(_ span: VoiceVisualPhraseSpan) -> Bool {
        !cancelled && playhead >= span.startSample
    }

    /// Milliseconds past the phrase start once it has begun. Nil before that, or after cancel.
    public func onsetErrorMs(_ span: VoiceVisualPhraseSpan) -> Int? {
        guard phraseHasStarted(span) else { return nil }
        return milliseconds(for: playhead - span.startSample)
    }

    public func timing(atMs: Int, durationMs: Int) -> VoiceVisualCueTiming {
        if cancelled { return .dropped }
        if paused || playheadMs < atMs { return .waiting }
        let past = playheadMs - atMs
        if past <= durationMs { return .due(onsetErrorMs: past) }
        return .late(latenessMs: past - durationMs)
    }
}

/// Range checks for one phrase alignment. A word count is not a duration.
enum VoiceVisualAlignmentRules {
    static func check(phraseStart: Int, phraseCount: Int, words: [VoiceVisualAlignmentWord]) throws {
        guard phraseStart >= 0, phraseCount > 0, phraseStart <= Int.max - phraseCount else {
            throw VoiceVisualFailure.outOfRange("sampleCount")
        }
        guard words.count <= VoiceVisualLimits.maxWords else { throw VoiceVisualFailure.oversized("words") }
        let phraseEnd = phraseStart + phraseCount
        var previousIndex = -1
        var previousEnd = phraseStart
        for word in words {
            guard (0...VoiceVisualLimits.maxWordIndex).contains(word.wordIndex) else {
                throw VoiceVisualFailure.outOfRange("wordIndex")
            }
            guard word.wordIndex > previousIndex else { throw VoiceVisualFailure.conflictingDuplicate }
            guard word.sampleCount > 0 else { throw VoiceVisualFailure.outOfRange("sampleCount") }
            guard word.startSample >= 0, word.startSample <= Int.max - word.sampleCount else {
                throw VoiceVisualFailure.outOfRange("startSample")
            }
            let end = word.startSample + word.sampleCount
            guard word.startSample >= phraseStart, word.startSample >= previousEnd else {
                throw VoiceVisualFailure.outOfRange("startSample")
            }
            guard end <= phraseEnd else { throw VoiceVisualFailure.outOfRange("sampleCount") }
            previousIndex = word.wordIndex
            previousEnd = end
        }
    }
}

public enum VoiceVisualSpeechBoundaryKind: String, Equatable, Sendable {
    case phraseStart
    case phraseEnd
    case wordStart
    case wordEnd
}

/// A sample the speech alignment actually reported. The playhead may land here and nowhere else.
public struct VoiceVisualSpeechBoundary: Equatable, Sendable {
    public var kind: VoiceVisualSpeechBoundaryKind
    public var phraseId: String
    public var wordIndex: Int?
    public var sample: Int

    public init(kind: VoiceVisualSpeechBoundaryKind, phraseId: String, wordIndex: Int?, sample: Int) {
        self.kind = kind
        self.phraseId = phraseId
        self.wordIndex = wordIndex
        self.sample = sample
    }
}

/// Speech playhead. It advances only to phrase and word boundaries from alignment.
///
/// A caller reports a boundary sample, or asks for the next one. The playhead
/// does not read a wall clock, scale samples by a rate, or divide a phrase by
/// a word count. Pause holds it. A cancelled generation drops a later boundary.
/// Cue timing is this playhead in milliseconds, the same rule as `VoiceVisualFakeClock`.
public struct VoiceVisualSpeechPlayhead: Equatable, Sendable {
    public private(set) var sampleRate: Int
    public private(set) var playhead: Int
    public private(set) var paused: Bool
    public private(set) var cancelled: Bool
    public private(set) var generationId: String
    public private(set) var boundaries: [VoiceVisualSpeechBoundary]
    public private(set) var phraseIds: Set<String>
    /// End sample of the last installed phrase. Nil until the first phrase.
    public private(set) var coveredThrough: Int?
    /// Index of the next boundary `advance()` will land on.
    public private(set) var cursor: Int

    public init(sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate, generationId: String) throws {
        guard sampleRate >= 8_000, sampleRate <= 96_000 else { throw VoiceVisualFailure.outOfRange("sampleRate") }
        guard !generationId.isEmpty, generationId.count <= VoiceVisualLimits.maxIdLength else {
            throw VoiceVisualFailure.missingField("generationId")
        }
        self.sampleRate = sampleRate
        self.playhead = 0
        self.paused = false
        self.cancelled = false
        self.generationId = generationId
        self.boundaries = []
        self.phraseIds = []
        self.coveredThrough = nil
        self.cursor = 0
    }

    public func milliseconds(for samples: Int) -> Int {
        guard samples > 0 else { return 0 }
        return Int((Double(samples) * 1000.0 / Double(sampleRate)).rounded(.down))
    }

    public var playheadMs: Int { milliseconds(for: playhead) }

    public mutating func pause() { paused = true }

    public mutating func resume() {
        if cancelled { return }
        paused = false
    }

    public mutating func cancelGeneration() {
        cancelled = true
        paused = true
    }

    /// Records one alignment event. A different generation, a payload that is
    /// not alignment, or a late event after cancel does not move the playhead.
    public mutating func install(_ event: VoiceVisualEvent) throws {
        guard event.generationId == generationId else { throw VoiceVisualFailure.staleGeneration }
        try install(event.payload)
    }

    public mutating func install(_ payload: VoiceVisualPayload) throws {
        guard case .alignment(let phraseId, let start, let count, let words) = payload else {
            throw VoiceVisualFailure.missingField("alignment")
        }
        try install(phraseId: phraseId, startSample: start, sampleCount: count, words: words)
    }

    /// Appends the phrase start, each word start and end, and the phrase end.
    /// A phrase that starts inside an earlier phrase, a repeated phrase, or a
    /// word that leaves its phrase is refused and this playhead stays as it was.
    public mutating func install(phraseId: String, startSample: Int, sampleCount: Int, words: [VoiceVisualAlignmentWord]) throws {
        if cancelled { throw VoiceVisualFailure.completed }
        try Self.checkPhraseId(phraseId)
        let added = try Self.makeBoundaries(phraseId: phraseId, startSample: startSample, sampleCount: sampleCount, words: words)
        guard !phraseIds.contains(phraseId) else { throw VoiceVisualFailure.conflictingDuplicate }
        guard phraseIds.count < VoiceVisualLimits.maxObjects else { throw VoiceVisualFailure.oversized("phrases") }
        let end = startSample + sampleCount
        if let covered = coveredThrough, startSample < covered { throw VoiceVisualFailure.outOfRange("phrase") }
        phraseIds.insert(phraseId)
        coveredThrough = end
        boundaries.append(contentsOf: added)
    }

    /// Steps to the next boundary. Pause, cancel, and an exhausted list stay put.
    public mutating func advance() -> VoiceVisualSpeechBoundary? {
        guard !paused, !cancelled else { return nil }
        guard boundaries.indices.contains(cursor) else { return nil }
        let boundary = boundaries[cursor]
        playhead = boundary.sample
        cursor += 1
        return boundary
    }

    /// Moves forward to `sample` when that sample is a phrase or word boundary.
    /// Every boundary at or before it is reached. A sample that is not a boundary
    /// is refused. Pause and cancel leave the playhead where it is.
    public mutating func advance(to sample: Int) throws -> VoiceVisualSpeechBoundary? {
        guard boundaries.contains(where: { $0.sample == sample }) else {
            throw VoiceVisualFailure.outOfRange("boundary")
        }
        guard sample >= playhead else { throw VoiceVisualFailure.outOfRange("playhead") }
        guard !paused, !cancelled else { return nil }
        var last: VoiceVisualSpeechBoundary?
        while boundaries.indices.contains(cursor), boundaries[cursor].sample <= sample {
            last = boundaries[cursor]
            playhead = boundaries[cursor].sample
            cursor += 1
        }
        if last == nil {
            last = boundaries.last { $0.sample == sample }
        }
        return last
    }

    public func timing(atMs: Int, durationMs: Int) -> VoiceVisualCueTiming {
        if cancelled { return .dropped }
        if paused || playheadMs < atMs { return .waiting }
        let past = playheadMs - atMs
        if past <= durationMs { return .due(onsetErrorMs: past) }
        return .late(latenessMs: past - durationMs)
    }

    private static func checkPhraseId(_ phraseId: String) throws {
        guard !phraseId.isEmpty, phraseId.count <= VoiceVisualLimits.maxIdLength else {
            throw VoiceVisualFailure.missingField("phrase")
        }
        let folded = phraseId.lowercased()
        if folded.contains("://") || folded.contains("javascript:") || folded.contains("<script") || phraseId.contains("\u{0000}") {
            throw VoiceVisualFailure.executableContent
        }
    }

    private static func makeBoundaries(phraseId: String, startSample: Int, sampleCount: Int, words: [VoiceVisualAlignmentWord]) throws -> [VoiceVisualSpeechBoundary] {
        try VoiceVisualAlignmentRules.check(phraseStart: startSample, phraseCount: sampleCount, words: words)
        var list = [VoiceVisualSpeechBoundary(kind: .phraseStart, phraseId: phraseId, wordIndex: nil, sample: startSample)]
        for word in words {
            list.append(VoiceVisualSpeechBoundary(kind: .wordStart, phraseId: phraseId, wordIndex: word.wordIndex, sample: word.startSample))
            list.append(VoiceVisualSpeechBoundary(kind: .wordEnd, phraseId: phraseId, wordIndex: word.wordIndex, sample: word.endSample))
        }
        list.append(VoiceVisualSpeechBoundary(kind: .phraseEnd, phraseId: phraseId, wordIndex: nil, sample: startSample + sampleCount))
        return list
    }
}

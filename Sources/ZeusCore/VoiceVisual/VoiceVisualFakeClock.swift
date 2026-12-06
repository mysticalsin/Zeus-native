import Foundation

/// Sample-clock foundation for a later playback scheduler.
///
/// The playhead moves only when a caller advances samples. It does not read a
/// wall clock, estimate words per minute, or talk to a TTS engine. Phrase spans
/// are cumulative sample counts. Cue timing is a pure function of that playhead.
/// `PlaybackClock` and `CueScheduler` should call this instead of inventing time.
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

    /// Places measured word times on this clock's sample grid.
    ///
    /// The start sample rounds up, so the mark cannot become due before the
    /// spoken sample. The end sample rounds down and stops at the phrase end.
    /// A non-finite time, a word index that does not advance, a start with no
    /// samples left in the phrase, or a mark that cannot fit after the previous
    /// one is left out. A missing word is not given a time. Nothing here reads
    /// a wall clock or a synthesizer.
    public func align(_ marks: [VoiceVisualTTSMark], in span: VoiceVisualPhraseSpan) -> [VoiceVisualPlayheadMark] {
        guard span.sampleCount > 0, span.startSample >= 0, span.startSample <= Int.max - span.sampleCount else { return [] }
        var placed: [VoiceVisualPlayheadMark] = []
        var previousIndex = -1
        var previousEnd = span.startSample
        for mark in marks {
            guard mark.wordIndex > previousIndex, mark.wordIndex <= 4_096,
                  mark.start.isFinite, mark.end.isFinite, mark.start >= 0, mark.end >= mark.start else { continue }
            guard let localStart = samples(for: mark.start, rounding: .up),
                  localStart < span.sampleCount,
                  span.startSample <= Int.max - localStart else { continue }
            var start = span.startSample + localStart
            if start < previousEnd { start = previousEnd }
            let phraseEnd = span.endSample
            guard start < phraseEnd else { continue }
            let localEnd = samples(for: mark.end, rounding: .down) ?? 0
            var end = span.startSample + min(max(localEnd, 0), span.sampleCount)
            if end < start { end = start }
            if end > phraseEnd { end = phraseEnd }
            placed.append(VoiceVisualPlayheadMark(wordIndex: mark.wordIndex, startSample: start, endSample: end,
                                                   atMs: milliseconds(for: start)))
            previousIndex = mark.wordIndex
            previousEnd = end
        }
        return placed
    }

    /// Cue time that cannot lead the spoken mark. A missing mark keeps `declared`.
    public func resolvedAtMs(declared: Int, mark: VoiceVisualPlayheadMark?) -> Int {
        guard let mark else { return max(0, declared) }
        return max(declared, mark.atMs)
    }

    /// Sample comparison. A millisecond clock can share `atMs` with the sample
    /// just before the mark and would draw one sample early.
    public func timing(of mark: VoiceVisualPlayheadMark, durationMs: Int) -> VoiceVisualCueTiming {
        if cancelled { return .dropped }
        if paused || playhead < mark.startSample { return .waiting }
        let past = max(0, playheadMs - milliseconds(for: mark.startSample))
        if past <= durationMs { return .due(onsetErrorMs: past) }
        return .late(latenessMs: past - durationMs)
    }

    private func samples(for seconds: Double, rounding: FloatingPointRoundingRule) -> Int? {
        guard seconds.isFinite, seconds >= 0 else { return nil }
        let scaled = (seconds * Double(sampleRate)).rounded(rounding)
        guard scaled.isFinite, scaled >= 0, scaled <= Double(Int.max) else { return nil }
        return Int(scaled)
    }
}

/// A measured TTS word time. Seconds are from the start of one phrase.
/// The caller measured them. This type does not read a clock or a synthesizer.
public struct VoiceVisualTTSMark: Equatable, Sendable {
    public var wordIndex: Int
    public var start: Double
    public var end: Double
    public init(wordIndex: Int, start: Double, end: Double) {
        self.wordIndex = wordIndex
        self.start = start
        self.end = end
    }
}

/// One TTS mark placed on the sample playhead.
public struct VoiceVisualPlayheadMark: Equatable, Sendable {
    public var wordIndex: Int
    /// Absolute sample in the turn. The playhead must reach this before the mark is due.
    public var startSample: Int
    public var endSample: Int
    /// Milliseconds from the start of the turn, using the clock's sample floor.
    public var atMs: Int
    public init(wordIndex: Int, startSample: Int, endSample: Int, atMs: Int) {
        self.wordIndex = wordIndex
        self.startSample = startSample
        self.endSample = endSample
        self.atMs = atMs
    }
}

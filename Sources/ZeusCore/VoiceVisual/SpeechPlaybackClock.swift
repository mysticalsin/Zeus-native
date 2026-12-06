import Foundation

/// One word time the caller already measured, in seconds from the start of its phrase.
///
/// `start` is when the word becomes current. `end` is the caller's end of that word.
/// This value does not estimate either edge from a word count.
public struct SpeechWordMark: Equatable, Sendable {
    public var wordIndex: Int
    public var start: Double
    public var end: Double

    public init(wordIndex: Int, start: Double, end: Double) {
        self.wordIndex = wordIndex
        self.start = start
        self.end = end
    }
}

/// One phrase the caller already timed.
///
/// `duration` is that phrase's audio length in seconds. `words` are only the marks
/// the caller supplied. A phrase with no marks still has a start and an end.
public struct SpeechPhraseMark: Equatable, Sendable {
    public var id: String
    public var duration: Double
    public var words: [SpeechWordMark]

    public init(id: String, duration: Double, words: [SpeechWordMark] = []) {
        self.id = id
        self.duration = duration
        self.words = words
    }
}

/// Where the speech playhead is sitting.
public enum SpeechBoundaryKind: String, Equatable, Sendable {
    /// The first sample of a phrase.
    case phraseStart
    /// The caller-supplied start of a word.
    case word
    /// The last sample of a phrase, after its duration.
    case phraseEnd
}

/// The speech playhead. Its time is a caller-supplied boundary, never a wall-clock reading.
public struct SpeechPlayhead: Equatable, Sendable {
    public var phraseID: String
    public var kind: SpeechBoundaryKind
    public var wordIndex: Int?
    /// Seconds from the start of the first phrase. This is the boundary time.
    public var presentationTime: Double
    /// Sample index on `VoiceVisualFakeClock` for `presentationTime`.
    public var sample: Int
    /// Position in the boundary list. Equal times stay ordered: phrase start, then words, then phrase end.
    public var step: Int

    public init(phraseID: String, kind: SpeechBoundaryKind, wordIndex: Int?, presentationTime: Double,
                sample: Int, step: Int) {
        self.phraseID = phraseID
        self.kind = kind
        self.wordIndex = wordIndex
        self.presentationTime = presentationTime
        self.sample = sample
        self.step = step
    }
}

/// Speech playback clock aligned to caller-supplied phrase durations and word marks.
///
/// The playhead moves only by `advance()` and `align(toMediaTime:)`. Both land on a
/// phrase start, a word start, or a phrase end. A media time that falls between marks
/// stays on the earlier mark. A missing word is not given a time. This clock does not
/// read a wall clock, estimate words per minute, or talk to a TTS engine. The sample
/// playhead is `VoiceVisualFakeClock`. A reading here is not a hardware percentile.
public struct PlaybackClock: Equatable, Sendable {
    public static let maxPhrases = 64
    public static let maxWords = 4_096
    public static let maxPhraseDuration = 300.0

    public let spans: [VoiceVisualPhraseSpan]
    public private(set) var playhead: SpeechPlayhead
    private var sampleClock: VoiceVisualFakeClock
    private var boundaries: [Boundary]
    private var step: Int

    public init(phrases: [SpeechPhraseMark], sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate,
                generationId: String) throws {
        guard !phrases.isEmpty else { throw VoiceVisualFailure.missingField("phrase") }
        guard phrases.count <= Self.maxPhrases else { throw VoiceVisualFailure.oversized("phrases") }
        var seen = Set<String>()
        var counts: [(id: String, sampleCount: Int)] = []
        var wordCount = 0
        for phrase in phrases {
            guard !phrase.id.isEmpty, phrase.id.count <= VoiceVisualLimits.maxIdLength else {
                throw VoiceVisualFailure.missingField("phrase")
            }
            guard seen.insert(phrase.id).inserted else { throw VoiceVisualFailure.conflictingDuplicate }
            guard phrase.duration.isFinite else { throw VoiceVisualFailure.nonfinite }
            guard phrase.duration > 0, phrase.duration <= Self.maxPhraseDuration else {
                throw VoiceVisualFailure.outOfRange("duration")
            }
            let count = try Self.samples(for: phrase.duration, rate: sampleRate)
            guard count > 0 else { throw VoiceVisualFailure.outOfRange("sampleCount") }
            counts.append((phrase.id, count))
            var previousIndex = -1
            var previousEnd = 0.0
            for word in phrase.words {
                wordCount += 1
                guard wordCount <= Self.maxWords else { throw VoiceVisualFailure.oversized("words") }
                guard word.wordIndex >= 0, word.wordIndex <= Self.maxWords else {
                    throw VoiceVisualFailure.outOfRange("wordIndex")
                }
                guard word.wordIndex != previousIndex else { throw VoiceVisualFailure.conflictingDuplicate }
                guard word.wordIndex > previousIndex else { throw VoiceVisualFailure.outOfRange("wordIndex") }
                guard word.start.isFinite, word.end.isFinite else { throw VoiceVisualFailure.nonfinite }
                guard word.start >= previousEnd, word.end >= word.start, word.end <= phrase.duration else {
                    throw VoiceVisualFailure.outOfRange("word")
                }
                previousIndex = word.wordIndex
                previousEnd = word.end
            }
        }
        let spans = try VoiceVisualFakeClock.spans(counts)
        var boundaries: [Boundary] = []
        var cursor = 0.0
        for (phrase, span) in zip(phrases, spans) {
            boundaries.append(Boundary(phraseID: phrase.id, kind: .phraseStart, wordIndex: nil,
                                       presentationTime: cursor, sample: span.startSample))
            for word in phrase.words {
                let time = cursor + word.start
                let wordSamples = try Self.samples(for: word.start, rate: sampleRate)
                boundaries.append(Boundary(phraseID: phrase.id, kind: .word, wordIndex: word.wordIndex,
                                           presentationTime: time, sample: span.startSample + wordSamples))
            }
            let end = cursor + phrase.duration
            guard end.isFinite else { throw VoiceVisualFailure.nonfinite }
            boundaries.append(Boundary(phraseID: phrase.id, kind: .phraseEnd, wordIndex: nil,
                                       presentationTime: end, sample: span.endSample))
            cursor = end
        }
        self.spans = spans
        self.boundaries = boundaries
        self.sampleClock = try VoiceVisualFakeClock(sampleRate: sampleRate, generationId: generationId)
        self.step = 0
        self.playhead = SpeechPlayhead(phraseID: "", kind: .phraseStart, wordIndex: nil,
                                       presentationTime: 0, sample: 0, step: 0)
        guard place(0) else { throw VoiceVisualFailure.outOfRange("playhead") }
    }

    public var sampleRate: Int { sampleClock.sampleRate }
    public var generationId: String { sampleClock.generationId }
    /// Sample index held by `VoiceVisualFakeClock`. It matches `playhead.sample` after every move.
    public var samplePlayhead: Int { sampleClock.playhead }
    public var paused: Bool { sampleClock.paused }
    public var cancelled: Bool { sampleClock.cancelled }

    public mutating func pause() { sampleClock.pause() }

    public mutating func resume() { sampleClock.resume() }

    public mutating func cancel() { sampleClock.cancelGeneration() }

    /// Steps to the next phrase start, word start, or phrase end.
    /// Pause, cancel, and the last boundary hold the playhead.
    @discardableResult
    public mutating func advance() -> SpeechPlayhead {
        guard !sampleClock.paused, !sampleClock.cancelled else { return playhead }
        let next = step + 1
        guard next < boundaries.count else { return playhead }
        _ = place(next)
        return playhead
    }

    /// Moves the playhead to the latest caller-supplied boundary at or before `mediaTime`.
    ///
    /// The presentation time becomes that boundary, not `mediaTime`. A non-finite or
    /// negative time is ignored. Pause and cancel hold the playhead.
    @discardableResult
    public mutating func align(toMediaTime mediaTime: Double) -> SpeechPlayhead {
        guard !sampleClock.paused, !sampleClock.cancelled else { return playhead }
        guard mediaTime.isFinite, mediaTime >= 0 else { return playhead }
        var chosen: Int?
        for index in boundaries.indices where boundaries[index].presentationTime <= mediaTime {
            chosen = index
        }
        guard let chosen else { return playhead }
        _ = place(chosen)
        return playhead
    }

    /// The boundary for a cue. A word the caller did not mark returns nil.
    /// An unknown phrase or an empty cue id throws. No time is invented.
    fileprivate func onset(for request: SpeechCueRequest) throws -> SpeechCueOnset? {
        guard !request.id.isEmpty, request.id.count <= VoiceVisualLimits.maxIdLength else {
            throw VoiceVisualFailure.missingField("cue")
        }
        let phraseKnown = boundaries.contains { $0.phraseID == request.phraseID }
        guard phraseKnown else { throw VoiceVisualFailure.missingField("phrase") }
        let index: Int?
        switch request.anchor {
        case .phraseStart:
            index = boundaries.firstIndex { $0.phraseID == request.phraseID && $0.kind == .phraseStart }
        case .phraseEnd:
            index = boundaries.firstIndex { $0.phraseID == request.phraseID && $0.kind == .phraseEnd }
        case .word(let wordIndex):
            index = boundaries.firstIndex {
                $0.phraseID == request.phraseID && $0.kind == .word && $0.wordIndex == wordIndex
            }
            if index == nil { return nil }
        }
        guard let index else { throw VoiceVisualFailure.missingField("boundary") }
        let boundary = boundaries[index]
        return SpeechCueOnset(cueID: request.id, phraseID: boundary.phraseID, kind: boundary.kind,
                              wordIndex: boundary.wordIndex, presentationTime: boundary.presentationTime,
                              sample: boundary.sample, step: index)
    }

    @discardableResult
    private mutating func place(_ index: Int) -> Bool {
        let boundary = boundaries[index]
        do {
            try sampleClock.seek(to: boundary.sample)
        } catch {
            return false
        }
        step = index
        playhead = SpeechPlayhead(phraseID: boundary.phraseID, kind: boundary.kind, wordIndex: boundary.wordIndex,
                                  presentationTime: boundary.presentationTime, sample: boundary.sample, step: index)
        return true
    }

    private static func samples(for seconds: Double, rate: Int) throws -> Int {
        guard rate >= 8_000, rate <= 96_000 else { throw VoiceVisualFailure.outOfRange("sampleRate") }
        let product = seconds * Double(rate)
        guard product.isFinite, product >= 0, product < Double(Int.max) else {
            throw VoiceVisualFailure.outOfRange("sampleCount")
        }
        return Int(product.rounded(.down))
    }

    private struct Boundary: Equatable, Sendable {
        var phraseID: String
        var kind: SpeechBoundaryKind
        var wordIndex: Int?
        var presentationTime: Double
        var sample: Int
    }
}

/// A cue bound to a phrase edge or to one caller-supplied word.
public struct SpeechCueRequest: Equatable, Sendable {
    public var id: String
    public var phraseID: String
    public var anchor: Anchor

    public enum Anchor: Equatable, Sendable {
        case phraseStart
        case phraseEnd
        case word(Int)
    }

    public init(id: String, phraseID: String, anchor: Anchor) {
        self.id = id
        self.phraseID = phraseID
        self.anchor = anchor
    }
}

/// When a cue may draw. `presentationTime` is the caller-supplied boundary.
public struct SpeechCueOnset: Equatable, Sendable {
    public var cueID: String
    public var phraseID: String
    public var kind: SpeechBoundaryKind
    public var wordIndex: Int?
    public var presentationTime: Double
    public var sample: Int
    public var step: Int

    public init(cueID: String, phraseID: String, kind: SpeechBoundaryKind, wordIndex: Int?,
                presentationTime: Double, sample: Int, step: Int) {
        self.cueID = cueID
        self.phraseID = phraseID
        self.kind = kind
        self.wordIndex = wordIndex
        self.presentationTime = presentationTime
        self.sample = sample
        self.step = step
    }
}

/// Admits cues when the speech playhead reaches their phrase or word boundary.
///
/// A word anchor with no caller-supplied mark is left out. It is not moved to the
/// phrase start and it is not given a words-per-minute time. This is not
/// `ExplainCueScheduler`.
public enum CueScheduler {
    public static func schedule(_ cues: [SpeechCueRequest], on clock: PlaybackClock) throws -> [SpeechCueOnset] {
        var seen = Set<String>()
        var onsets: [SpeechCueOnset] = []
        for cue in cues {
            guard seen.insert(cue.id).inserted else { throw VoiceVisualFailure.conflictingDuplicate }
            guard let onset = try clock.onset(for: cue) else { continue }
            onsets.append(onset)
        }
        return onsets
    }

    /// Cues whose boundary the playhead has reached. Comparison is boundary order, so two
    /// boundaries that share a time do not admit each other early.
    public static func admitted(_ onsets: [SpeechCueOnset], at playhead: SpeechPlayhead) -> [SpeechCueOnset] {
        onsets.filter { $0.step <= playhead.step }
    }
}

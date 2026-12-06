import Foundation

/// Measured phrase audio. Sample counts come from a player or a fixture, never from a
/// words-per-minute estimate of the text.
public struct PlaybackPhraseAudio: Equatable, Sendable {
    public var phraseId: String
    public var sampleCount: Int
    public init(phraseId: String, sampleCount: Int) {
        self.phraseId = phraseId
        self.sampleCount = sampleCount
    }
}

/// How a cue or mark onset was chosen. This is a property of the sample clock, not of a live provider.
public enum ScheduleAlignment: String, Equatable, Sendable {
    /// The cue starts with its phrase. No word mark was supplied.
    case phrase
    /// A supplied word mark offset the cue inside its phrase.
    case word
    /// Caption mode. Every cue and mark is at presentation time zero.
    case staticFallback
}

/// Sample playhead for speech-synced visuals.
///
/// The playhead moves only when the caller reports rendered samples. `VoiceVisualFakeClock`
/// is that playhead in tests. A device player is not attached. Pause, buffering, and
/// cancellation hold the playhead, so a later cue cannot run ahead of audio.
/// `FixturePlaybackClock` in the explanation scene is a different type and stays there.
public struct PlaybackClock: Equatable, Sendable {
    public static let source = "sample-playhead"
    /// No live TTS provider was attached to this clock.
    public static let liveProviderRan = false
    public static let note = """
    PlaybackClock moves only when the caller reports rendered samples. Tests use \
    VoiceVisualFakeClock. A device player is not attached, and a measurement here is \
    not a hardware percentile. Live provider playback was not run.
    """

    public private(set) var playhead: VoiceVisualFakeClock
    public private(set) var spans: [VoiceVisualPhraseSpan]
    /// Audible time is not moving. Advance and seek do nothing, so visuals cannot run ahead.
    public private(set) var buffering: Bool

    public init(sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate, generationId: String) throws {
        playhead = try VoiceVisualFakeClock(sampleRate: sampleRate, generationId: generationId)
        spans = []
        buffering = false
    }

    public var generationId: String { playhead.generationId }
    public var playheadMs: Int { playhead.playheadMs }
    public var renderedSamples: Int { playhead.playhead }
    public var paused: Bool { playhead.paused }
    public var cancelled: Bool { playhead.cancelled }
    public var rate: Double { playhead.rate }

    /// Lays phrase audio end to end. Calling this twice is a conflict, not a new timeline.
    public mutating func addPhrases(_ audio: [PlaybackPhraseAudio]) throws {
        guard spans.isEmpty else { throw VoiceVisualFailure.conflictingDuplicate }
        spans = try VoiceVisualFakeClock.spans(audio.map { ($0.phraseId, $0.sampleCount) })
    }

    public func span(phraseId: String) -> VoiceVisualPhraseSpan? {
        spans.first { $0.id == phraseId }
    }

    public mutating func pause() { playhead.pause() }
    public mutating func resume() { playhead.resume() }
    public mutating func setBuffering(_ buffering: Bool) { self.buffering = buffering }

    public mutating func setRate(_ rate: Double) throws { try playhead.setRate(rate) }

    /// Media time moves by the reported samples times `rate`. Pause, buffering, and
    /// cancellation hold the playhead.
    public mutating func advance(samples: Int) {
        guard !buffering else { return }
        playhead.advance(samples: samples)
    }

    /// A paused, buffering, or cancelled clock stays put. A negative sample index is refused.
    public mutating func seek(to samples: Int) throws {
        guard !paused, !buffering, !cancelled else { return }
        try playhead.seek(to: samples)
    }

    public mutating func cancel() { playhead.cancelGeneration() }

    public func milliseconds(for samples: Int) -> Int { playhead.milliseconds(for: samples) }
}

public struct ScheduledExplainCue: Equatable, Sendable {
    public var sequence: Int
    public var cueId: String
    public var phraseId: String
    public var onsetMs: Int
    public var durationMs: Int
    public var alignment: ScheduleAlignment
    /// The event with `atMs` set from the clock. The model's number is not kept.
    public var event: VoiceVisualEvent
    public init(sequence: Int, cueId: String, phraseId: String, onsetMs: Int, durationMs: Int,
                alignment: ScheduleAlignment, event: VoiceVisualEvent) {
        self.sequence = sequence
        self.cueId = cueId
        self.phraseId = phraseId
        self.onsetMs = onsetMs
        self.durationMs = durationMs
        self.alignment = alignment
        self.event = event
    }
}

public struct ScheduledExplainMark: Equatable, Sendable {
    public var phraseId: String
    public var onsetMs: Int
    public var alignment: ScheduleAlignment
    public var mark: TalkDraw.Mark
    public init(phraseId: String, onsetMs: Int, alignment: ScheduleAlignment, mark: TalkDraw.Mark) {
        self.phraseId = phraseId
        self.onsetMs = onsetMs
        self.alignment = alignment
        self.mark = mark
    }
}

/// Cues and overlay marks for one explain, plus the clock that times them.
public struct ExplainClockSchedule: Equatable, Sendable {
    public var generationId: String
    public var clock: PlaybackClock
    /// Spoken order, with each visual cue's `atMs` replaced by the clock onset.
    public var events: [VoiceVisualEvent]
    public var cues: [ScheduledExplainCue]
    public var marks: [ScheduledExplainMark]
    public init(generationId: String, clock: PlaybackClock, events: [VoiceVisualEvent], cues: [ScheduledExplainCue], marks: [ScheduledExplainMark]) {
        self.generationId = generationId
        self.clock = clock
        self.events = events
        self.cues = cues
        self.marks = marks
    }
}

/// Which overlay marks belong on screen for the sentence that is playing.
///
/// A mark for a later sentence stays out. Marks already tied to the playing sentence,
/// including a second mark in that same sentence, stay with it.
public enum ExplainSentenceGate {
    public static func visible(_ marks: [TalkDraw.Mark], playing: Int) -> [TalkDraw.Mark] {
        guard playing >= 0 else { return [] }
        return marks.filter { $0.at <= playing }
    }
}

/// Places any explanation's cues and TalkDraw marks on a playback clock.
///
/// Phrase sample counts are the master boundaries. A word mark may offset one cue inside
/// its phrase. A missing count is refused. The playing sentence is the latest phrase whose
/// audio has started. A later mark stays hidden until that sentence is playing, even when
/// its onset was left at zero. `ExplainCueScheduler` remains the explanation-scene stub
/// and is not renamed into this type.
public enum CueScheduler {
    public static func schedule(turn: VoiceVisualExplainTurn, audio: [PlaybackPhraseAudio],
                                wordMarks: [Int: Int] = [:], staticFallback: Bool = false,
                                sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate,
                                generationId: String) throws -> ExplainClockSchedule {
        try schedule(phrases: turn.phrases, events: turn.events, marks: turn.overlay.marks, audio: audio,
                     wordMarks: wordMarks, staticFallback: staticFallback, sampleRate: sampleRate,
                     generationId: generationId)
    }

    public static func schedule(phrases: [VoiceVisualSpokenPhrase], events: [VoiceVisualEvent],
                                marks: [TalkDraw.Mark], audio: [PlaybackPhraseAudio],
                                wordMarks: [Int: Int] = [:], staticFallback: Bool = false,
                                sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate,
                                generationId: String) throws -> ExplainClockSchedule {
        guard !phrases.isEmpty else { throw VoiceVisualFailure.missingField("phrase") }
        var seenPhrase = Set<String>()
        for phrase in phrases {
            guard !phrase.id.isEmpty else { throw VoiceVisualFailure.missingField("phrase") }
            guard seenPhrase.insert(phrase.id).inserted else { throw VoiceVisualFailure.conflictingDuplicate }
        }
        var seenSequence = Set<Int>()
        for event in events {
            guard event.generationId == generationId else { throw VoiceVisualFailure.staleGeneration }
            guard seenSequence.insert(event.sequence).inserted else { throw VoiceVisualFailure.conflictingDuplicate }
        }
        let cueSequences = Set(events.compactMap { $0.cue == nil ? nil : $0.sequence })
        guard !cueSequences.isEmpty || !marks.isEmpty else { throw VoiceVisualFailure.missingField("cue") }
        for sequence in wordMarks.keys where !cueSequences.contains(sequence) {
            throw VoiceVisualFailure.missingField("wordMark")
        }
        var clock = try PlaybackClock(sampleRate: sampleRate, generationId: generationId)
        if !staticFallback {
            guard audio.map(\.phraseId) == phrases.map(\.id) else { throw VoiceVisualFailure.missingField("phrase") }
            try clock.addPhrases(audio)
        }
        var resolved: [VoiceVisualEvent] = []
        var cues: [ScheduledExplainCue] = []
        for event in events {
            guard var cue = event.cue else {
                resolved.append(event)
                continue
            }
            guard let phraseId = cue.phraseId, seenPhrase.contains(phraseId) else {
                throw VoiceVisualFailure.missingField("phraseId")
            }
            let onset: Int
            let alignment: ScheduleAlignment
            if staticFallback {
                onset = 0
                alignment = .staticFallback
            } else if let offset = wordMarks[event.sequence] {
                guard let span = clock.span(phraseId: phraseId) else { throw VoiceVisualFailure.missingField("phrase") }
                guard offset >= 0, offset < span.sampleCount else { throw VoiceVisualFailure.outOfRange("wordMark") }
                onset = clock.milliseconds(for: span.startSample + offset)
                alignment = .word
            } else {
                guard let span = clock.span(phraseId: phraseId) else { throw VoiceVisualFailure.missingField("phrase") }
                onset = clock.milliseconds(for: span.startSample)
                alignment = .phrase
            }
            cue.atMs = onset
            var copy = event
            copy.payload = .cue(cue)
            resolved.append(copy)
            cues.append(ScheduledExplainCue(sequence: event.sequence, cueId: cue.cueId, phraseId: phraseId,
                                            onsetMs: onset, durationMs: cue.durationMs, alignment: alignment, event: copy))
        }
        var scheduledMarks: [ScheduledExplainMark] = []
        for mark in marks {
            guard phrases.indices.contains(mark.at) else { throw VoiceVisualFailure.outOfRange("mark") }
            let phrase = phrases[mark.at]
            let onset: Int
            let alignment: ScheduleAlignment
            if staticFallback {
                onset = 0
                alignment = .staticFallback
            } else {
                guard let span = clock.span(phraseId: phrase.id) else { throw VoiceVisualFailure.missingField("phrase") }
                onset = clock.milliseconds(for: span.startSample)
                alignment = .phrase
            }
            scheduledMarks.append(ScheduledExplainMark(phraseId: phrase.id, onsetMs: onset, alignment: alignment, mark: mark))
        }
        return ExplainClockSchedule(generationId: generationId, clock: clock, events: resolved, cues: cues, marks: scheduledMarks)
    }

    /// Latest phrase whose audio has started. Nil in caption mode, which has no phrase spans.
    public static func playingSentence(_ schedule: ExplainClockSchedule) -> Int? {
        let rendered = schedule.clock.renderedSamples
        var index: Int?
        for (offset, span) in schedule.clock.spans.enumerated() where rendered >= span.startSample {
            index = offset
        }
        return index
    }

    /// Cues whose phrase has started and whose onset the playhead has reached.
    /// An onset left at zero cannot pull in a phrase that has not started.
    public static func dueCues(_ schedule: ExplainClockSchedule) throws -> [ScheduledExplainCue] {
        try require(schedule)
        let rendered = schedule.clock.renderedSamples
        return schedule.cues.filter { cue in
            if let span = schedule.clock.span(phraseId: cue.phraseId), rendered < span.startSample {
                return false
            }
            return schedule.clock.playheadMs >= cue.onsetMs
        }
    }

    /// Marks for the playing sentence and earlier ones, once their onset is reached.
    /// A mark tagged for a later sentence stays out even if its onset is zero.
    public static func dueMarks(_ schedule: ExplainClockSchedule) throws -> [ScheduledExplainMark] {
        try require(schedule)
        let rendered = schedule.clock.renderedSamples
        let playing = playingSentence(schedule)
        return schedule.marks.filter { mark in
            if let playing {
                guard ExplainSentenceGate.visible([mark.mark], playing: playing).count == 1 else { return false }
                if let span = schedule.clock.span(phraseId: mark.phraseId), rendered < span.startSample {
                    return false
                }
            }
            return schedule.clock.playheadMs >= mark.onsetMs
        }
    }

    /// Sentence indexes the overlay can reveal. Later sentences stay hidden.
    public static func dueSentences(_ schedule: ExplainClockSchedule) throws -> [Int] {
        let marks = try dueMarks(schedule)
        return Array(Set(marks.map(\.mark.at))).sorted()
    }

    /// Events in sequence order, stopping before the first visual cue that is not due yet.
    /// Earlier non-cue events stay in the prefix so the reducer does not see a gap.
    public static func dueEvents(_ schedule: ExplainClockSchedule) throws -> [VoiceVisualEvent] {
        let due = Set(try dueCues(schedule).map(\.sequence))
        var prefix: [VoiceVisualEvent] = []
        for event in schedule.events {
            if event.cue != nil, !due.contains(event.sequence) { break }
            prefix.append(event)
        }
        return prefix
    }

    /// A fresh scene of the cues the playhead has reached, in sequence order.
    public static func projectedScene(_ schedule: ExplainClockSchedule) throws -> VoiceVisualScene {
        let events = try dueEvents(schedule)
        guard let first = schedule.events.first else { throw VoiceVisualFailure.missingField("event") }
        var scene = VoiceVisualScene(sessionId: first.sessionId, turnId: first.turnId, generationId: first.generationId)
        for event in events {
            scene = try VoiceVisualSceneReducer.apply(event, to: scene)
        }
        return scene
    }

    private static func require(_ schedule: ExplainClockSchedule) throws {
        guard schedule.clock.generationId == schedule.generationId else { throw VoiceVisualFailure.staleGeneration }
    }
}

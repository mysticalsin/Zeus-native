import Foundation

/// Where an overlay playhead time came from.
///
/// Provider alignment outranks heard sample counts. A best-effort boundary is
/// labeled and is not alignment. A static fallback does not move the playhead.
public enum OverlayClockSource: String, Equatable, Sendable {
    case providerAlignment
    case sampleCount
    case boundaryCallback
    case staticFallback

    public var rank: Int {
        switch self {
        case .providerAlignment: 3
        case .sampleCount: 2
        case .boundaryCallback: 1
        case .staticFallback: 0
        }
    }

    public var label: String {
        switch self {
        case .providerAlignment: "provider-alignment"
        case .sampleCount: "sample-count"
        case .boundaryCallback: OverlaySampleClock.bestEffortLabel
        case .staticFallback: "static-fallback"
        }
    }
}

/// One word or phrase boundary already measured by a speech provider.
///
/// `sampleIndex` is an absolute count from the start of this generation.
/// `sampleIndex / sampleRate` is the overlay presentation time. Nothing here
/// reads a wall clock or estimates words per minute.
public struct OverlaySpeechBoundary: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case word
        case phrase
    }

    public var kind: Kind
    public var source: OverlayClockSource
    public var sampleIndex: Int
    public var sampleRate: Int
    public var wordIndex: Int?
    public var phraseID: String
    public var generation: UInt64
    public var epoch: UInt64

    public init(kind: Kind, source: OverlayClockSource, sampleIndex: Int, sampleRate: Int,
                wordIndex: Int?, phraseID: String, generation: UInt64, epoch: UInt64) {
        self.kind = kind
        self.source = source
        self.sampleIndex = sampleIndex
        self.sampleRate = sampleRate
        self.wordIndex = wordIndex
        self.phraseID = phraseID
        self.generation = generation
        self.epoch = epoch
    }
}

public struct OverlayClockDecision: Equatable, Sendable {
    public enum Reason: String, Equatable, Sendable {
        case providerAlignment
        case sampleCount
        case bestEffortBoundary
        case staticFallback
        case stale
        case paused
        case buffered
        case missingWord
        case ignored
    }

    public var accepted: Bool
    public var reason: Reason

    public init(accepted: Bool, reason: Reason) {
        self.accepted = accepted
        self.reason = reason
    }
}

/// Overlay playback clock driven by speech samples.
///
/// The presentation time is `playheadSamples / sampleRate`. A provider word or
/// phrase boundary writes that time. Heard sample counts write it only while no
/// provider boundary has been accepted for this epoch. A boundary past retained
/// audio buffers and does not reveal a later cue. Pause, seek, and barge-in mint
/// a new epoch so a callback from the old generation cannot move the playhead.
/// Rate changes the rate field only.
///
/// This clock does not start a synthesizer. Marks are caller-supplied. A run
/// here is not a heard TTS measurement and not a hardware percentile.
public struct OverlaySampleClock: Equatable, Sendable {
    public static let bestEffortLabel = "best-effort-boundary"
    public static let liveSpeechNote = """
    Provider marks are caller-supplied. This clock does not start a synthesizer, \
    and a run here is not a heard TTS measurement.
    """
    public static let sampleRateBounds = 8_000...96_000

    public private(set) var sample: PlaybackClockSample
    public private(set) var source: OverlayClockSource
    public private(set) var playheadSamples: Int
    public private(set) var sampleRate: Int
    public private(set) var generation: UInt64
    public private(set) var epoch: UInt64
    public private(set) var retainedSamples: Int
    /// True after a provider word or phrase boundary has moved this epoch's playhead.
    public private(set) var alignmentWins: Bool

    public init(sampleRate: Int, generation: UInt64) throws {
        guard Self.sampleRateBounds.contains(sampleRate) else { throw ExplanationFailure.invalid("sample rate") }
        self.sampleRate = sampleRate
        self.sample = PlaybackClockSample()
        self.source = .staticFallback
        self.playheadSamples = 0
        self.generation = generation
        self.epoch = 1
        self.retainedSamples = 0
        self.alignmentWins = false
    }

    public var label: String { source.label }

    public mutating func setRate(_ rate: Double) {
        guard rate.isFinite, rate > 0, rate <= 4 else { return }
        sample.rate = rate
    }

    public mutating func pause() {
        sample.paused = true
        bumpEpoch()
    }

    public mutating func resume() {
        sample.paused = false
    }

    /// Drops the old generation. The playhead stays so drawings already heard remain.
    public mutating func bargeIn() {
        generation &+= 1
        if generation == 0 { generation = 1 }
        bumpEpoch()
    }

    /// Starts a new explanation. The playhead returns to sample zero.
    public mutating func beginGeneration(_ generation: UInt64) {
        self.generation = generation == 0 ? 1 : generation
        bumpEpoch()
        playheadSamples = 0
        retainedSamples = 0
        source = .staticFallback
        alignmentWins = false
        let rate = sample.rate
        sample = PlaybackClockSample(presentationTime: 0, rate: rate)
    }

    public mutating func noteAudible(samples: Int) {
        guard samples > retainedSamples else { return }
        retainedSamples = samples
    }

    /// Moves the playhead inside retained audio and rejects boundaries from the old epoch.
    public mutating func seek(toSample sampleIndex: Int) -> OverlayClockDecision {
        bumpEpoch()
        guard sampleIndex >= 0 else { return OverlayClockDecision(accepted: false, reason: .ignored) }
        guard sampleIndex <= retainedSamples else {
            sample.buffering = true
            return OverlayClockDecision(accepted: false, reason: .buffered)
        }
        writePlayhead(sampleIndex, source: .sampleCount)
        return OverlayClockDecision(accepted: true, reason: .sampleCount)
    }

    public mutating func reach(_ boundary: OverlaySpeechBoundary, audibleSamples: Int) -> OverlayClockDecision {
        if audibleSamples > retainedSamples { retainedSamples = audibleSamples }
        return reach(boundary)
    }

    public mutating func reachHeard(samples: Int) -> OverlayClockDecision {
        guard samples >= 0 else { return OverlayClockDecision(accepted: false, reason: .ignored) }
        if samples > retainedSamples { retainedSamples = samples }
        let boundary = OverlaySpeechBoundary(kind: .phrase, source: .sampleCount, sampleIndex: samples,
                                             sampleRate: sampleRate, wordIndex: nil, phraseID: "",
                                             generation: generation, epoch: epoch)
        return reach(boundary)
    }

    /// Records the fallback. The playhead is left where it is.
    public mutating func useStaticFallback() -> OverlayClockDecision {
        if source.rank == 0 {
            source = .staticFallback
            alignmentWins = false
        }
        return OverlayClockDecision(accepted: true, reason: .staticFallback)
    }

    /// A missing word index is not given a time.
    public func rejectMissingWord() -> OverlayClockDecision {
        OverlayClockDecision(accepted: false, reason: .missingWord)
    }

    private mutating func reach(_ boundary: OverlaySpeechBoundary) -> OverlayClockDecision {
        guard boundary.generation == generation, boundary.epoch == epoch else {
            return OverlayClockDecision(accepted: false, reason: .stale)
        }
        guard !sample.paused else { return OverlayClockDecision(accepted: false, reason: .paused) }
        guard boundary.sampleRate == sampleRate, boundary.sampleIndex >= 0 else {
            return OverlayClockDecision(accepted: false, reason: .ignored)
        }
        if boundary.source == .staticFallback {
            return useStaticFallback()
        }
        guard boundary.sampleIndex <= retainedSamples else {
            sample.buffering = true
            return OverlayClockDecision(accepted: false, reason: .buffered)
        }
        if boundary.source.rank < source.rank {
            return OverlayClockDecision(accepted: false, reason: .ignored)
        }
        if boundary.source.rank == source.rank, boundary.sampleIndex < playheadSamples {
            return OverlayClockDecision(accepted: false, reason: .ignored)
        }
        writePlayhead(boundary.sampleIndex, source: boundary.source)
        return OverlayClockDecision(accepted: true, reason: reason(for: boundary.source))
    }

    private mutating func writePlayhead(_ samples: Int, source: OverlayClockSource) {
        playheadSamples = samples
        self.source = source
        alignmentWins = source == .providerAlignment
        sample.presentationTime = OverlaySampleAlignment.seconds(sampleIndex: samples, sampleRate: sampleRate) ?? 0
        sample.buffering = false
    }

    private mutating func bumpEpoch() {
        epoch &+= 1
        if epoch == 0 { epoch = 1 }
    }

    private func reason(for source: OverlayClockSource) -> OverlayClockDecision.Reason {
        switch source {
        case .providerAlignment: .providerAlignment
        case .sampleCount: .sampleCount
        case .boundaryCallback: .bestEffortBoundary
        case .staticFallback: .staticFallback
        }
    }
}

/// Converts provider mark times into absolute sample indexes.
public enum OverlaySampleAlignment {
    public static func seconds(sampleIndex: Int, sampleRate: Int) -> Double? {
        guard sampleIndex >= 0, OverlaySampleClock.sampleRateBounds.contains(sampleRate) else { return nil }
        return Double(sampleIndex) / Double(sampleRate)
    }

    public static func sampleIndex(seconds: Double, sampleRate: Int) -> Int? {
        guard seconds.isFinite, seconds >= 0, OverlaySampleClock.sampleRateBounds.contains(sampleRate) else { return nil }
        let scaled = seconds * Double(sampleRate)
        guard scaled.isFinite, scaled <= Double(Int.max) else { return nil }
        let rounded = scaled.rounded(.toNearestOrAwayFromZero)
        guard rounded >= 0, rounded <= Double(Int.max) else { return nil }
        return Int(rounded)
    }

    public static func boundaries(text: String, markers: [SystemSpeechMarkerFact], duration: Double,
                                  sampleRate: Int, phraseStartSample: Int, phraseID: String,
                                  generation: UInt64, epoch: UInt64) -> [OverlaySpeechBoundary] {
        let marks = SystemSpeechMarkerAlignment.sentenceWordMarks(text: text, markers: markers, duration: duration)
        return boundaries(marks: marks, sampleRate: sampleRate, phraseStartSample: phraseStartSample,
                          phraseID: phraseID, generation: generation, epoch: epoch)
    }

    public static func boundaries(marks: [ExplanationAlignmentMark], sampleRate: Int, phraseStartSample: Int,
                                  phraseID: String, generation: UInt64, epoch: UInt64) -> [OverlaySpeechBoundary] {
        guard phraseStartSample >= 0 else { return [] }
        var boundaries: [OverlaySpeechBoundary] = []
        for mark in marks {
            guard mark.wordIndex >= 0, let relative = sampleIndex(seconds: mark.start, sampleRate: sampleRate),
                  phraseStartSample <= Int.max - relative else { continue }
            boundaries.append(OverlaySpeechBoundary(kind: .word, source: .providerAlignment,
                                                    sampleIndex: phraseStartSample + relative, sampleRate: sampleRate,
                                                    wordIndex: mark.wordIndex, phraseID: phraseID,
                                                    generation: generation, epoch: epoch))
        }
        return boundaries
    }

    public static func boundaries(marks: [ExplanationElevenLabsAlignment.Mark], sampleRate: Int,
                                  phraseStartSample: Int, phraseID: String, generation: UInt64,
                                  epoch: UInt64) -> [OverlaySpeechBoundary] {
        let converted = marks.map { ExplanationAlignmentMark(wordIndex: $0.wordIndex, start: $0.start, end: $0.end) }
        return boundaries(marks: converted, sampleRate: sampleRate, phraseStartSample: phraseStartSample,
                          phraseID: phraseID, generation: generation, epoch: epoch)
    }
}

/// Binds any explanation plan to the overlay sample clock.
///
/// Cue onsets are the provider's sample times. The Roadster golden script is one
/// plan; a seed, a tide, and a lever use the same path. Fixture word estimates on
/// the plan are not the clock. A second `replace` drops the first plan's cues.
public struct ExplainOverlaySync: Equatable, Sendable {
    public private(set) var plan: ExplainScenePlan
    public private(set) var clock: OverlaySampleClock
    public var reduceMotion: Bool
    public private(set) var entries: [CueScheduleEntry]
    public private(set) var staticFallback: Bool
    public static let liveSpeechNote = OverlaySampleClock.liveSpeechNote

    private var phraseStart: [String: Int]
    private var phraseEnd: [String: Int]
    private var words: [String: [Int: Int]]

    public init(plan: ExplainScenePlan, sampleRate: Int, generation: UInt64 = 1, reduceMotion: Bool = false) throws {
        self.plan = plan
        self.clock = try OverlaySampleClock(sampleRate: sampleRate, generation: generation)
        self.reduceMotion = reduceMotion
        self.entries = []
        self.staticFallback = false
        self.phraseStart = [:]
        self.phraseEnd = [:]
        self.words = [:]
    }

    public mutating func replace(plan: ExplainScenePlan, generation: UInt64) {
        self.plan = plan
        clock.beginGeneration(generation)
        entries = []
        staticFallback = false
        phraseStart = [:]
        phraseEnd = [:]
        words = [:]
    }

    /// Records a word onset and does not move the playhead.
    public mutating func stageWord(beatID: String, wordIndex: Int, sampleIndex: Int) {
        guard wordIndex >= 0, sampleIndex >= 0 else { return }
        var row = words[beatID] ?? [:]
        row[wordIndex] = sampleIndex
        words[beatID] = row
        rebuild()
    }

    public mutating func applyPhrase(beatID: String, sampleIndex: Int, endSample: Int? = nil, audibleSamples: Int,
                                    source: OverlayClockSource = .providerAlignment) -> OverlayClockDecision {
        guard sampleIndex >= 0 else { return OverlayClockDecision(accepted: false, reason: .ignored) }
        phraseStart[beatID] = sampleIndex
        if let endSample, endSample >= sampleIndex { phraseEnd[beatID] = endSample }
        rebuild()
        return reach(kind: .phrase, source: source, sampleIndex: sampleIndex, wordIndex: nil,
                     phraseID: beatID, audibleSamples: audibleSamples)
    }

    public mutating func applyWord(beatID: String, wordIndex: Int, sampleIndex: Int,
                                  audibleSamples: Int) -> OverlayClockDecision {
        stageWord(beatID: beatID, wordIndex: wordIndex, sampleIndex: sampleIndex)
        return reach(kind: .word, source: .providerAlignment, sampleIndex: sampleIndex, wordIndex: wordIndex,
                     phraseID: beatID, audibleSamples: audibleSamples)
    }

    public mutating func applyHeard(samples: Int) -> OverlayClockDecision {
        clock.reachHeard(samples: samples)
    }

    public mutating func applyBestEffort(beatID: String, sampleIndex: Int, audibleSamples: Int) -> OverlayClockDecision {
        guard sampleIndex >= 0 else { return OverlayClockDecision(accepted: false, reason: .ignored) }
        if phraseStart[beatID] == nil { phraseStart[beatID] = sampleIndex }
        rebuild()
        return reach(kind: .phrase, source: .boundaryCallback, sampleIndex: sampleIndex, wordIndex: nil,
                     phraseID: beatID, audibleSamples: audibleSamples)
    }

    public mutating func useStaticFallback() -> OverlayClockDecision {
        staticFallback = true
        rebuild()
        return clock.useStaticFallback()
    }

    /// The word cue falls back to the phrase start when that phrase has one.
    /// The playhead does not gain an interpolated sample.
    public mutating func missingWord(beatID: String, wordIndex: Int) -> OverlayClockDecision {
        _ = beatID
        _ = wordIndex
        rebuild()
        return clock.rejectMissingWord()
    }

    public mutating func pause() { clock.pause() }
    public mutating func resume() { clock.resume() }
    public mutating func setRate(_ rate: Double) { clock.setRate(rate) }
    public mutating func bargeIn() { clock.bargeIn() }

    public mutating func seek(toSample sampleIndex: Int) -> OverlayClockDecision {
        clock.seek(toSample: sampleIndex)
    }

    public mutating func reach(_ boundary: OverlaySpeechBoundary, audibleSamples: Int) -> OverlayClockDecision {
        clock.reach(boundary, audibleSamples: audibleSamples)
    }

    public func schedule() -> [CueScheduleEntry] { entries }

    public func scene() throws -> ExplanationScene {
        try player().admittedScene()
    }

    public func player() -> ExplainScenePlayer {
        var player = ExplainScenePlayer(plan: plan, reduceMotion: reduceMotion, staticFallback: false,
                                        liveSchedule: entries)
        player.adopt(clock.sample)
        return player
    }

    private mutating func reach(kind: OverlaySpeechBoundary.Kind, source: OverlayClockSource, sampleIndex: Int,
                               wordIndex: Int?, phraseID: String, audibleSamples: Int) -> OverlayClockDecision {
        let boundary = OverlaySpeechBoundary(kind: kind, source: source, sampleIndex: sampleIndex,
                                             sampleRate: clock.sampleRate, wordIndex: wordIndex, phraseID: phraseID,
                                             generation: clock.generation, epoch: clock.epoch)
        return clock.reach(boundary, audibleSamples: audibleSamples)
    }

    private mutating func rebuild() {
        if staticFallback {
            entries = plan.events.flatMap { event in
                event.cues.map { cue in
                    CueScheduleEntry(cueID: cue.id, beatID: event.beatID, onset: 0, alignment: .staticFallback)
                }
            }
            return
        }
        var built: [CueScheduleEntry] = []
        for event in plan.events {
            for cue in event.cues {
                guard let placed = placement(beatID: event.beatID, cue: cue) else { continue }
                built.append(CueScheduleEntry(cueID: cue.id, beatID: event.beatID, onset: placed.onset,
                                              alignment: placed.kind))
            }
        }
        entries = built
    }

    private func placement(beatID: String, cue: ExplanationCue) -> (onset: Double, kind: CueAlignmentKind)? {
        let rate = clock.sampleRate
        switch cue.anchor.kind {
        case .start:
            guard let sample = phraseStart[beatID],
                  let onset = OverlaySampleAlignment.seconds(sampleIndex: sample, sampleRate: rate) else { return nil }
            return (onset, .phrase)
        case .end:
            guard let sample = phraseEnd[beatID],
                  let onset = OverlaySampleAlignment.seconds(sampleIndex: sample, sampleRate: rate) else { return nil }
            return (onset, .phrase)
        case .word:
            if let index = cue.anchor.wordIndex, let sample = words[beatID]?[index],
               let onset = OverlaySampleAlignment.seconds(sampleIndex: sample, sampleRate: rate) {
                return (onset, .word)
            }
            guard let sample = phraseStart[beatID],
                  let onset = OverlaySampleAlignment.seconds(sampleIndex: sample, sampleRate: rate) else { return nil }
            return (onset, .phrase)
        }
    }
}

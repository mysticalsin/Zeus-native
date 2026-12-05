import Foundation

/// Names the speech path this clock is attached to. The live renderer keeps its existing type name.
public enum SpeechCueRoute {
    /// `SpeechOutputProvider` in the app (`SystemExplanationSpeechOutput`).
    public static let liveRenderer = "SpeechOutputProvider"
    /// `Speaker` reads `AVAudioPlayerNode` time through `UltronAudioChain`.
    public static let playback = "UltronAudioChain.playerTime"
    /// Installed-voice fallback used by `SystemExplanationSpeechOutput`.
    public static let fallback = "AVSpeechSynthesizer"
    public static let fixture = "fixture"
}

public struct SpeechPhrase: Equatable, Sendable {
    public var id: String
    public var text: String
    /// Model language such as "when explaining the ramp jump". Not a millisecond value.
    public var anchor: String?

    public init(id: String, text: String, anchor: String?) {
        self.id = id
        self.text = text
        self.anchor = anchor
    }
}

public struct SpeechScript: Equatable, Sendable {
    public var id: String
    public var phrases: [SpeechPhrase]

    public init(id: String, phrases: [SpeechPhrase]) {
        self.id = id
        self.phrases = phrases
    }
}

public struct SpeechSynthesis: Equatable, Sendable {
    public var scriptID: String
    public var sampleRate: Double
    public var phrases: [SpeechPhraseAudio]
    public var quality: AlignmentQuality
    public var provider: String

    public init(scriptID: String, sampleRate: Double, phrases: [SpeechPhraseAudio], quality: AlignmentQuality, provider: String) {
        self.scriptID = scriptID
        self.sampleRate = sampleRate
        self.phrases = phrases
        self.quality = quality
        self.provider = provider
    }

    public var duration: Double { phrases.last?.end ?? 0 }

    public func phrase(_ id: String) -> SpeechPhraseAudio? {
        phrases.first { $0.phraseID == id }
    }
}

/// Clock-side synthesis. The app's `SpeechOutputProvider` remains the AVSpeech / installed-voice renderer.
public protocol TimedSpeechOutputProvider {
    func synthesize(_ script: SpeechScript) -> SpeechSynthesis
}

/// Fixed sample counts. Duration comes from the table, never from the length of the text.
public struct FixtureSpeechOutput: TimedSpeechOutputProvider, Sendable {
    public var sampleRate: Double
    public var secondsPerPhrase: [String: Double]
    public var wordMarks: [String: [SpeechWordMark]]

    public init(sampleRate: Double = 24_000, secondsPerPhrase: [String: Double], wordMarks: [String: [SpeechWordMark]] = [:]) {
        self.sampleRate = sampleRate
        self.secondsPerPhrase = secondsPerPhrase
        self.wordMarks = wordMarks
    }

    public func synthesize(_ script: SpeechScript) -> SpeechSynthesis {
        let rate = sampleRate.isFinite && sampleRate >= 8_000 && sampleRate <= 192_000 ? sampleRate : 24_000
        var cursor = 0
        var produced: [SpeechPhraseAudio] = []
        for phrase in script.phrases.prefix(64) {
            let asked = secondsPerPhrase[phrase.id] ?? 0
            let samples: Int
            let quality: AlignmentQuality
            if asked.isFinite, asked > 0 {
                samples = Int((asked * rate).rounded())
                let marks = (wordMarks[phrase.id] ?? []).filter { $0.time.isFinite && $0.time >= 0 }
                quality = marks.isEmpty ? .phrase : .word
            } else {
                samples = 0
                quality = .staticFallback
            }
            produced.append(SpeechPhraseAudio(phraseID: phrase.id, sampleStart: cursor, sampleCount: max(0, samples),
                                               sampleRate: rate, wordMarks: wordMarks[phrase.id] ?? [], quality: quality))
            cursor += max(0, samples)
        }
        let quality: AlignmentQuality
        if produced.isEmpty || produced.contains(where: { $0.quality == .staticFallback }) {
            quality = .staticFallback
        } else if produced.allSatisfy({ $0.quality == .word }) {
            quality = .word
        } else {
            quality = .phrase
        }
        return SpeechSynthesis(scriptID: script.id, sampleRate: rate, phrases: produced, quality: quality, provider: SpeechCueRoute.fixture)
    }
}

/// Phrase timing for a narration fixture. Drawings are not included.
public enum SpeechCueFixtures {
    public static let rampJumpNarration = SpeechScript(
        id: "ramp-jump-narration",
        phrases: [
            SpeechPhrase(id: "car-and-ground", text: "Here is a car on the ground.", anchor: "when showing the car"),
            SpeechPhrase(id: "ramp", text: "A ramp gives it a jump.", anchor: "when introducing the ramp"),
            SpeechPhrase(id: "ramp-jump", text: "The car leaves the ramp, follows an arc, and lands.", anchor: "when explaining the ramp jump"),
            SpeechPhrase(id: "hypothetical-hover", text: "A sustained hover is a different idea.", anchor: "when the hover diagram starts"),
            SpeechPhrase(id: "downward-air", text: "Air directed downward.", anchor: "when discussing downward-directed air"),
            SpeechPhrase(id: "upward-thrust", text: "That produces an upward reaction.", anchor: "when explaining the reaction force"),
            SpeechPhrase(id: "distinction", text: "A jump is not a hover.", anchor: "when the distinction is visible"),
        ]
    )

    public static let rampJumpDurations: [String: Double] = [
        "car-and-ground": 1.20,
        "ramp": 0.90,
        "ramp-jump": 1.50,
        "hypothetical-hover": 1.10,
        "downward-air": 0.80,
        "upward-thrust": 1.00,
        "distinction": 0.70,
    ]
}

public enum BargeInPolicy: String, Equatable, Sendable {
    case stop
    case duck
}

public struct BargeInResult: Equatable, Sendable {
    public var policy: BargeInPolicy
    public var invalidated: PlaybackGeneration
    public var generation: PlaybackGeneration
    public var preservedIDs: [String]
    /// The live chain stops speech. Ducking the output node is not implemented.
    public var duckSupported: Bool

    public init(policy: BargeInPolicy, invalidated: PlaybackGeneration, generation: PlaybackGeneration,
                preservedIDs: [String], duckSupported: Bool) {
        self.policy = policy
        self.invalidated = invalidated
        self.generation = generation
        self.preservedIDs = preservedIDs
        self.duckSupported = duckSupported
    }
}

/// Speech timeline plus the cues siblings schedule against it.
public final class SpeechCueSession {
    public let clock: ManualPlaybackClock
    private var scheduler = CueScheduler()
    private var deliveringBoundary = false
    public var onPhraseBoundaryHandler: ((PhraseBoundary) -> Void)?
    public var reducedMotion: Bool {
        get { scheduler.reducedMotion }
        set { scheduler.reducedMotion = newValue }
    }

    public init(clock: ManualPlaybackClock = ManualPlaybackClock()) {
        self.clock = clock
    }

    public var generation: PlaybackGeneration { clock.sample.generation }
    public var onsetErrors: [Double] { scheduler.onsetErrors }

    /// Loads a script onto the clock. Playback stays at zero until `advance(to:)` or a player sample.
    @discardableResult
    public func speak(_ script: SpeechScript, using provider: TimedSpeechOutputProvider) -> SpeechSynthesis {
        let synthesis = provider.synthesize(script)
        let preserved = !scheduler.preserved.isEmpty
        _ = clock.begin()
        scheduler.reset(generation: clock.sample.generation, keepPersistent: preserved)
        scheduler.install(synthesis.phrases)
        if synthesis.duration > 0 {
            clock.setAudibleThrough(synthesis.duration)
        }
        return synthesis
    }

    /// Opens a generation when this session is idle, then records the cue.
    /// Call this after `speak` when a fixture script owns the timeline. A failed or
    /// unavailable output does not accept new cues.
    @discardableResult
    public func scheduleCue(at time: SpeechCueTime, id: String, duration: Double = SpeechCueMotion.proposedStroke,
                            persistence: SpeechCuePersistence = .turn, kind: SpeechCueKind = .reveal) -> SpeechCueReceipt {
        if clock.sample.state == .failed || clock.sample.state == .outputUnavailable {
            return .rejected(id, "output unavailable")
        }
        ensureOpen()
        return scheduler.schedule(SpeechCueRequest(id: id, at: time, duration: duration, persistence: persistence, kind: kind))
    }

    @discardableResult
    public func onPhraseBoundary(_ boundary: PhraseBoundary) -> CueFrame {
        ensureOpen()
        scheduler.noteBoundary(boundary)
        if !deliveringBoundary {
            deliveringBoundary = true
            onPhraseBoundaryHandler?(boundary)
            deliveringBoundary = false
        }
        return tick()
    }

    /// Display tick at the current playhead. A skipped frame evaluates this time only.
    @discardableResult
    public func tick() -> CueFrame {
        scheduler.evaluate(clock.sample)
    }

    @discardableResult
    public func advance(to playhead: Double) -> CueFrame {
        let sample = clock.advance(to: playhead)
        return scheduler.evaluate(sample)
    }

    @discardableResult
    public func ingest(playhead: Double?, audibleThrough: Double?, generation: PlaybackGeneration) -> CueFrame {
        guard clock.sample.generation == generation, clock.acceptsMedia else { return tick() }
        if clock.sample.state == .paused { return tick() }
        if let audibleThrough {
            clock.setAudibleThrough(audibleThrough)
        }
        guard let playhead else {
            _ = clock.noteTimingUnavailable()
            return tick()
        }
        _ = clock.noteTimingAvailable()
        scheduler.adoptNextOpenBoundary(playhead)
        return advance(to: playhead)
    }

    @discardableResult
    public func pause() -> CueFrame {
        _ = clock.pause()
        return tick()
    }

    @discardableResult
    public func resume() -> CueFrame {
        _ = clock.resume()
        return tick()
    }

    @discardableResult
    public func seek(to playhead: Double) -> CueFrame {
        let sample = clock.seek(to: playhead)
        return scheduler.replay(at: sample)
    }

    @discardableResult
    public func setRate(_ rate: Double) -> Bool {
        clock.setRate(rate)
    }

    @discardableResult
    public func bargeIn(policy: BargeInPolicy = .stop) -> BargeInResult {
        let invalidated = clock.sample.generation
        let preserved = scheduler.interruptKeepingPersistent()
        let sample = clock.bargeIn()
        scheduler.reset(generation: sample.generation, keepPersistent: true)
        return BargeInResult(policy: policy, invalidated: invalidated, generation: sample.generation,
                              preservedIDs: preserved, duckSupported: false)
    }

    @discardableResult
    public func cancel() -> CueFrame {
        _ = scheduler.interruptKeepingPersistent()
        scheduler.reset(generation: clock.sample.generation, keepPersistent: false)
        _ = clock.cancel()
        return tick()
    }

    /// Phrase-level still poses when no alignment exists. This does not claim word sync.
    @discardableResult
    public func useStaticFallback() -> [SpeechCueReceipt] {
        scheduler.degradeUnresolvedToStaticFallback()
    }

    @discardableResult
    public func fail(_ reason: String) -> CueFrame {
        _ = scheduler.degradeUnresolvedToStaticFallback()
        _ = clock.fail(reason)
        return tick()
    }

    @discardableResult
    public func outputUnavailable(_ reason: String) -> CueFrame {
        scheduler.degradeUnresolvedToStaticFallback()
        _ = clock.outputUnavailable(reason)
        return tick()
    }

    private func ensureOpen() {
        guard !clock.acceptsMedia || clock.sample.generation == .idle else { return }
        let keep = !scheduler.preserved.isEmpty
        _ = clock.begin()
        if scheduler.generation != clock.sample.generation {
            scheduler.reset(generation: clock.sample.generation, keepPersistent: keep)
        }
    }
}

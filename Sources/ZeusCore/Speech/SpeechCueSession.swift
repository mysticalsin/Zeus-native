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

/// One line of an explain ask and the cue that belongs with it.
public struct ExplainLine: Equatable, Sendable {
    public var text: String
    public var cueID: String
    public var anchor: String?

    public init(text: String, cueID: String, anchor: String? = nil) {
        self.text = text
        self.cueID = cueID
        self.anchor = anchor
    }
}

/// Phrase and cue lists for any explain. The same builder serves every ask.
public struct ExplainCueTimeline: Equatable, Sendable {
    public var script: SpeechScript
    public var cues: [SpeechCueRequest]

    public init(script: SpeechScript, cues: [SpeechCueRequest]) {
        self.script = script
        self.cues = cues
    }

    public static func make(id: String = "explain", lines: [ExplainLine]) -> ExplainCueTimeline {
        var phrases: [SpeechPhrase] = []
        var cues: [SpeechCueRequest] = []
        var seenCues = Set<String>()
        for (index, line) in lines.prefix(64).enumerated() {
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let phraseID = "phrase-\(phrases.count)"
            let anchor = line.anchor?.trimmingCharacters(in: .whitespacesAndNewlines)
            phrases.append(SpeechPhrase(id: phraseID, text: text, anchor: anchor?.isEmpty == false ? anchor : nil))
            var cueID = line.cueID.trimmingCharacters(in: .whitespacesAndNewlines)
            if cueID.isEmpty || !seenCues.insert(cueID).inserted {
                cueID = "cue-\(index)"
                seenCues.insert(cueID)
            }
            cues.append(SpeechCueRequest(id: cueID, at: .phrase(id: phraseID, edge: .start)))
        }
        return ExplainCueTimeline(script: SpeechScript(id: id, phrases: phrases), cues: cues)
    }

    public func phraseID(anchor: String) -> String? {
        let key = anchor.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return script.phrases.first { $0.anchor == key }?.id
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
    /// True when the decision ducks Zeus's own speech instead of stopping it.
    public var duckSupported: Bool
    /// Stop clears the player. Duck leaves it running at `SpeechBargeInDecision.duckFraction`.
    public var stopsPlayback: Bool

    public init(policy: BargeInPolicy, invalidated: PlaybackGeneration, generation: PlaybackGeneration,
                preservedIDs: [String], duckSupported: Bool, stopsPlayback: Bool) {
        self.policy = policy
        self.invalidated = invalidated
        self.generation = generation
        self.preservedIDs = preservedIDs
        self.duckSupported = duckSupported
        self.stopsPlayback = stopsPlayback
    }
}

/// Stop or duck. The fraction matches `AudioQuiet`'s default so a barge-in duck is the same amount as system ducking.
public struct SpeechBargeInDecision: Equatable, Sendable {
    public static let duckFraction: Float = 0.35
    public var policy: BargeInPolicy
    public var stopsPlayback: Bool
    public var duckFraction: Float?

    public init(policy: BargeInPolicy, stopsPlayback: Bool, duckFraction: Float?) {
        self.policy = policy
        self.stopsPlayback = stopsPlayback
        self.duckFraction = duckFraction
    }

    public static func decide(_ policy: BargeInPolicy) -> SpeechBargeInDecision {
        switch policy {
        case .stop:
            return SpeechBargeInDecision(policy: .stop, stopsPlayback: true, duckFraction: nil)
        case .duck:
            return SpeechBargeInDecision(policy: .duck, stopsPlayback: false, duckFraction: duckFraction)
        }
    }
}

/// Speaker sound is not a new user turn. Input must clear the output level by `margin`.
public enum SpeechEchoGate {
    public static let margin = 0.08

    public static func acceptsUserSpeech(inputLevel: Double, outputLevel: Double, outputActive: Bool) -> Bool {
        guard inputLevel.isFinite, outputLevel.isFinite, inputLevel >= 0, outputLevel >= 0, inputLevel <= 1, outputLevel <= 1 else {
            return false
        }
        if !outputActive || outputLevel <= 0.000_1 { return inputLevel > 0 }
        return inputLevel > outputLevel + margin
    }

    /// Live listen and barge-in. A measured speaker level must be cleared. No measurement does not drop the words.
    public static func acceptsListen(outputActive: Bool, inputLevel: Double, outputLevel: Double) -> Bool {
        guard outputActive, outputLevel > 0.000_1 else { return true }
        return acceptsUserSpeech(inputLevel: inputLevel, outputLevel: outputLevel, outputActive: true)
    }

    /// The recogniser's final text. A live partial that cleared the speaker still counts after the level falls.
    /// Echo that was rejected does not become the turn when the final result arrives.
    public static func acceptsCommitted(acceptedLive: Bool, rejectedEcho: Bool, outputActive: Bool, inputLevel: Double, outputLevel: Double) -> Bool {
        if acceptedLive { return true }
        if rejectedEcho { return false }
        return acceptsListen(outputActive: outputActive, inputLevel: inputLevel, outputLevel: outputLevel)
    }
}

/// Old player callbacks must not move a cue generation that started after them.
public enum MediaClockGate {
    /// `origin` is the queued timeline at the last barge-in. Time before it belongs to the old generation.
    /// `audibleSinceOrigin` caps a stale node time after the player timeline is discarded.
    public static func playhead(scheduledEpoch: UInt64, liveEpoch: UInt64, renderPlayhead: Double?, origin: Double = 0, audibleSinceOrigin: Double? = nil) -> Double? {
        guard scheduledEpoch == liveEpoch else { return nil }
        guard let renderPlayhead, renderPlayhead.isFinite, renderPlayhead >= 0 else { return nil }
        guard origin.isFinite, origin >= 0 else { return nil }
        let relative = renderPlayhead - origin
        guard relative >= -0.000_001 else { return nil }
        let heard = max(0, relative)
        if let audibleSinceOrigin {
            guard audibleSinceOrigin.isFinite, audibleSinceOrigin >= 0 else { return nil }
            guard heard <= audibleSinceOrigin + 0.05 else { return nil }
        }
        return heard
    }
}

/// Duck ends when the next buffer is scheduled or the player drains. `stop()` is not the only release.
public enum SpeechDuckRelease {
    public static func stillDucked(newSchedule: Bool, drained: Bool) -> Bool {
        !(newSchedule || drained)
    }
}

/// One phrase's samples on the turn timeline. Times come from the sample count, not from text length.
public struct SpeechChunkRange: Equatable, Sendable {
    public var phraseID: String
    public var sampleStart: Int
    public var sampleCount: Int
    public var sampleRate: Double

    public init(phraseID: String, sampleStart: Int, sampleCount: Int, sampleRate: Double) {
        self.phraseID = phraseID
        self.sampleStart = sampleStart
        self.sampleCount = sampleCount
        self.sampleRate = sampleRate
    }

    public var start: Double {
        guard sampleRate > 0 else { return 0 }
        return Double(sampleStart) / sampleRate
    }

    public var end: Double {
        guard sampleRate > 0 else { return start }
        return Double(sampleStart + sampleCount) / sampleRate
    }
}

/// Absolute cue error for one controlled run. A sample under 30 is preliminary, not a stable percentile.
public struct CueTimingReport: Equatable, Sendable {
    public static let stableSampleCount = 30
    public var absoluteErrors: [Double]
    public var p50: Double?
    public var p95: Double?
    public var worst: Double?
    public var preliminary: Bool
    public var meetsFakeClockBudget: Bool

    public init(absoluteErrors: [Double]) {
        let finite = absoluteErrors.filter(\.isFinite).sorted()
        self.absoluteErrors = finite
        p50 = Self.percentile(0.50, finite)
        p95 = CueTimingBudget.percentile95(finite)
        worst = finite.last
        preliminary = finite.count < Self.stableSampleCount
        meetsFakeClockBudget = CueTimingBudget.meetsFakeClockBudget(finite)
    }

    private static func percentile(_ fraction: Double, _ sorted: [Double]) -> Double? {
        guard !sorted.isEmpty else { return nil }
        let rank = Int((fraction * Double(sorted.count)).rounded(.up))
        let index = min(sorted.count, max(1, rank)) - 1
        return sorted[index]
    }
}

/// Which clock the pen may use. Speech time wins while the player timeline is live.
public struct SpeechDrawClock: Equatable, Sendable {
    public var elapsed: Double
    public var quality: AlignmentQuality
    /// True when the pen must stay on `elapsed` instead of a wall clock.
    public var frozen: Bool
    /// No speech clock. The caller may use the phrase-gap schedule.
    public var usePhraseSchedule: Bool

    public init(elapsed: Double, quality: AlignmentQuality, frozen: Bool, usePhraseSchedule: Bool) {
        self.elapsed = elapsed
        self.quality = quality
        self.frozen = frozen
        self.usePhraseSchedule = usePhraseSchedule
    }

    public static func choose(playhead: Double, state: PlaybackTransportState, timingAvailable: Bool,
                              speechEnabled: Bool, frozen: Double) -> SpeechDrawClock {
        let held = frozen.isFinite && frozen >= 0 ? frozen : 0
        if !speechEnabled {
            return SpeechDrawClock(elapsed: held, quality: .staticFallback, frozen: true, usePhraseSchedule: true)
        }
        guard playhead.isFinite, playhead >= 0 else {
            return SpeechDrawClock(elapsed: held, quality: .staticFallback, frozen: true, usePhraseSchedule: false)
        }
        if !timingAvailable || state == .paused || state == .failed || state == .outputUnavailable || state == .canceled {
            let quality: AlignmentQuality = (state == .failed || state == .outputUnavailable) ? .staticFallback : .boundaryCallback
            return SpeechDrawClock(elapsed: held, quality: quality, frozen: true, usePhraseSchedule: false)
        }
        if state == .playing || state == .buffering {
            return SpeechDrawClock(elapsed: playhead, quality: .phrase, frozen: false, usePhraseSchedule: false)
        }
        return SpeechDrawClock(elapsed: held, quality: .boundaryCallback, frozen: true, usePhraseSchedule: false)
    }
}

/// Sample index for a seek. The player can only rewind audio it still holds.
public struct PlaybackSeek: Equatable, Sendable {
    public var frame: Int
    public var available: Bool

    public init(frame: Int, available: Bool) {
        self.frame = frame
        self.available = available
    }

    public static func frame(at seconds: Double, sampleRate: Double, availableFrames: Int) -> PlaybackSeek {
        guard seconds.isFinite, seconds >= 0, sampleRate.isFinite, sampleRate > 0, availableFrames >= 0 else {
            return PlaybackSeek(frame: 0, available: false)
        }
        let raw = Int((seconds * sampleRate).rounded(.down))
        let clamped = min(max(0, raw), availableFrames)
        return PlaybackSeek(frame: clamped, available: raw <= availableFrames)
    }
}

/// Mic and speaker levels share one 0...1 scale so echo can be compared.
public enum SpeechLevelScale {
    public static func unit(rms: Double) -> Double {
        guard rms.isFinite, rms > 0 else { return 0 }
        return min(max((rms - 0.008) * 10.2, 0), 1)
    }
}

/// Speech timeline plus the cues siblings schedule against it.
public final class SpeechCueSession {
    public let clock: ManualPlaybackClock
    private var scheduler = CueScheduler()
    private var deliveringBoundary = false
    private var openPhrase: (id: String, frame: Int)?
    /// Phrase ids waiting for the next live boundary. Empty means the speaker names its own.
    private var armedPhraseIDs: [String] = []
    /// Seconds between the player timeline and sound leaving the device. Zero until the chain reports one.
    public var outputLatency: Double = 0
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
    public var timingReport: CueTimingReport { CueTimingReport(absoluteErrors: scheduler.onsetErrors) }

    /// Loads a script onto the clock. Playback stays at zero until `advance(to:)` or a player sample.
    @discardableResult
    public func speak(_ script: SpeechScript, using provider: TimedSpeechOutputProvider) -> SpeechSynthesis {
        let synthesis = provider.synthesize(script)
        let preserved = !scheduler.preserved.isEmpty
        _ = clock.begin()
        scheduler.reset(generation: clock.sample.generation, keepPersistent: preserved)
        openPhrase = nil
        armedPhraseIDs = []
        scheduler.install(synthesis.phrases)
        if synthesis.duration > 0 {
            clock.setAudibleThrough(synthesis.duration)
        }
        return synthesis
    }

    /// One spoken line of any explain, plus the cue that should appear with it.
    /// Phrase ids are `phrase-0`, `phrase-1`, … and are not tied to one subject.
    public func armExplain(_ lines: [ExplainLine], seconds: [Double] = []) -> SpeechSynthesis? {
        let timeline = ExplainCueTimeline.make(lines: lines)
        guard !timeline.script.phrases.isEmpty else { return nil }
        var synthesis: SpeechSynthesis?
        if seconds.count == timeline.script.phrases.count, seconds.allSatisfy({ $0.isFinite && $0 > 0 }) {
            var durations: [String: Double] = [:]
            for (phrase, duration) in zip(timeline.script.phrases, seconds) {
                durations[phrase.id] = duration
            }
            synthesis = speak(timeline.script, using: FixtureSpeechOutput(secondsPerPhrase: durations))
        } else {
            ensureOpen()
        }
        scheduler.clearTurnCues()
        armedPhraseIDs = timeline.script.phrases.map(\.id)
        for cue in timeline.cues {
            _ = scheduler.schedule(cue)
        }
        return synthesis
    }

    /// The next phrase the live speaker should announce. Armed explain lines win over `spoken-N`.
    public func takeLivePhraseID(fallback serial: Int) -> String {
        if !armedPhraseIDs.isEmpty { return armedPhraseIDs.removeFirst() }
        return "spoken-\(serial)"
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

    /// Closes the previous phrase at `frame` and opens the next one. Sample counts are the alignment.
    @discardableResult
    public func openChunk(phraseID: String, atFrame frame: Int, sampleRate: Double) -> SpeechChunkRange? {
        let closed = closeOpenChunk(atFrame: frame, sampleRate: sampleRate)
        if !phraseID.isEmpty, frame >= 0 { openPhrase = (phraseID, frame) }
        return closed
    }

    @discardableResult
    public func closeOpenChunk(atFrame frame: Int, sampleRate: Double) -> SpeechChunkRange? {
        guard let open = openPhrase, frame >= open.frame, sampleRate > 0 else { return nil }
        openPhrase = nil
        let count = frame - open.frame
        guard count > 0 else { return nil }
        let range = SpeechChunkRange(phraseID: open.id, sampleStart: open.frame, sampleCount: count, sampleRate: sampleRate)
        scheduler.upsertPhrase(SpeechPhraseAudio(phraseID: open.id, sampleStart: open.frame, sampleCount: count,
                                                  sampleRate: sampleRate, wordMarks: [], quality: .phrase))
        return range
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
        let latency = outputLatency.isFinite && outputLatency > 0 ? outputLatency : 0
        let heard = max(0, playhead - latency)
        scheduler.adoptNextOpenBoundary(heard)
        return advance(to: heard)
    }

    /// Output device changed. The frozen playhead stays. The next render sample continues after it.
    @discardableResult
    public func noteDeviceChange() -> CueFrame {
        _ = clock.noteDeviceChange()
        return tick()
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
        let decision = SpeechBargeInDecision.decide(policy)
        let invalidated = clock.sample.generation
        let preserved = scheduler.interruptKeepingPersistent()
        let sample = clock.bargeIn()
        scheduler.reset(generation: sample.generation, keepPersistent: true)
        openPhrase = nil
        armedPhraseIDs = []
        return BargeInResult(policy: policy, invalidated: invalidated, generation: sample.generation,
                              preservedIDs: preserved, duckSupported: decision.duckFraction != nil,
                              stopsPlayback: decision.stopsPlayback)
    }

    @discardableResult
    public func cancel() -> CueFrame {
        _ = scheduler.interruptKeepingPersistent()
        scheduler.reset(generation: clock.sample.generation, keepPersistent: false)
        armedPhraseIDs = []
        openPhrase = nil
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

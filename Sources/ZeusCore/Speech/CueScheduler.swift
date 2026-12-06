import Foundation

/// Where a cue sits on the speech timeline. Semantic phrase ids are resolved from alignment,
/// not from a words-per-minute estimate.
public enum SpeechCueTime: Equatable, Sendable {
    case media(Double)
    case phrase(id: String, edge: PhraseEdge)
    case word(phraseID: String, wordIndex: Int)
}

public enum PhraseEdge: String, Equatable, Sendable {
    case start
    case end
}

public enum SpeechCuePersistence: String, Equatable, Sendable {
    /// Cleared when the generation is interrupted.
    case turn
    /// Kept across barge-in so a later turn can still show it.
    case persistent
}

public enum SpeechCueKind: String, Equatable, Sendable {
    /// Stroke or entrance. Proposed duration is 300–500 ms.
    case reveal
    /// Stays at its final pose after the entrance.
    case hold
    /// Short emphasis. A missed window is obsolete.
    case pulse
}

public enum AlignmentQuality: String, Equatable, Sendable {
    case word
    case phrase
    case boundaryCallback
    case staticFallback
}

public enum CueDisposition: String, Equatable, Sendable {
    case onTime
    case applied
    case skippedObsolete
}

/// Proposed Zeus budgets from the timing spec. They are engineering targets, not a measured reference recording.
public enum CueTimingBudget {
    public static let fakeClockAbsoluteErrorP95: Double = 0.050
    public static let firstVisibleMarkSlack: Double = 0.100
    public static let phraseOnsetSlack: Double = 0.250
    /// Live speech-to-cue target. This package does not measure a speaker or a display.
    public static let liveSpeechToCueTarget: Double = 0.120
    public static let strokeRevealSeconds: ClosedRange<Double> = 0.300...0.500
    public static let frameSeconds: Double = 1.0 / 60.0
    public static let minimumSampleCount = 10
}

public enum SpeechCueMotion {
    public static let proposedStroke: Double = 0.400

    public static func clampedStroke(_ duration: Double) -> Double {
        guard duration.isFinite else { return proposedStroke }
        return min(CueTimingBudget.strokeRevealSeconds.upperBound, max(CueTimingBudget.strokeRevealSeconds.lowerBound, duration))
    }

    /// Smoothstep. The value stays inside 0...1 and does not overshoot.
    public static func ease(_ unit: Double) -> Double {
        let x = min(1, max(0, unit))
        return x * x * (3 - 2 * x)
    }

    public static func strokeProgress(time: Double, start: Double, duration: Double, reducedMotion: Bool) -> Double {
        guard time.isFinite, start.isFinite, time >= start else { return 0 }
        if reducedMotion { return 1 }
        let span = duration > 0 ? duration : CueTimingBudget.frameSeconds
        return ease(min(1, (time - start) / span))
    }
}

public struct SpeechCueRequest: Equatable, Sendable {
    public var id: String
    public var at: SpeechCueTime
    public var duration: Double
    public var persistence: SpeechCuePersistence
    public var kind: SpeechCueKind

    public init(id: String, at: SpeechCueTime, duration: Double = SpeechCueMotion.proposedStroke,
                persistence: SpeechCuePersistence = .turn, kind: SpeechCueKind = .reveal) {
        self.id = id
        self.at = at
        self.duration = duration
        self.persistence = persistence
        self.kind = kind
    }
}

public struct SpeechCueReceipt: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case scheduled(mediaTime: Double, quality: AlignmentQuality, duration: Double)
        case pending(quality: AlignmentQuality)
        case rejected(String)
    }
    public var id: String
    public var status: Status

    public init(id: String, status: Status) {
        self.id = id
        self.status = status
    }

    public static func rejected(_ id: String, _ reason: String) -> SpeechCueReceipt {
        SpeechCueReceipt(id: id, status: .rejected(reason))
    }
}

public struct PhraseBoundary: Equatable, Sendable {
    public var phraseID: String
    public var edge: PhraseEdge
    public var mediaTime: Double?
    public var quality: AlignmentQuality

    public init(phraseID: String, edge: PhraseEdge, mediaTime: Double?, quality: AlignmentQuality) {
        self.phraseID = phraseID
        self.edge = edge
        self.mediaTime = mediaTime
        self.quality = quality
    }
}

public struct SpeechWordMark: Equatable, Sendable {
    public var wordIndex: Int
    public var time: Double

    public init(wordIndex: Int, time: Double) {
        self.wordIndex = wordIndex
        self.time = time
    }
}

public struct SpeechPhraseAudio: Equatable, Sendable {
    public var phraseID: String
    public var sampleStart: Int
    public var sampleCount: Int
    public var sampleRate: Double
    public var wordMarks: [SpeechWordMark]
    public var quality: AlignmentQuality

    public init(phraseID: String, sampleStart: Int, sampleCount: Int, sampleRate: Double,
                wordMarks: [SpeechWordMark], quality: AlignmentQuality) {
        self.phraseID = phraseID
        self.sampleStart = sampleStart
        self.sampleCount = sampleCount
        self.sampleRate = sampleRate
        self.wordMarks = wordMarks
        self.quality = quality
    }

    /// Word sync requires every index in `0..<expectedCount`. A gap downgrades the whole phrase.
    public static func wordQuality(marks: [SpeechWordMark], expectedCount: Int) -> AlignmentQuality {
        guard expectedCount > 0, expectedCount <= 10_000 else { return .phrase }
        let indexes = Set(marks.filter { $0.time.isFinite && $0.time >= 0 }.map(\.wordIndex))
        guard indexes == Set(0..<expectedCount) else { return .phrase }
        return .word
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

public struct CueOnset: Equatable, Sendable {
    public var id: String
    public var generation: PlaybackGeneration
    public var scheduledAt: Double
    public var firedAt: Double
    public var absoluteError: Double
    public var progress: Double
    public var disposition: CueDisposition
    public var quality: AlignmentQuality
    public var persistence: SpeechCuePersistence

    public init(id: String, generation: PlaybackGeneration, scheduledAt: Double, firedAt: Double,
                absoluteError: Double, progress: Double, disposition: CueDisposition,
                quality: AlignmentQuality, persistence: SpeechCuePersistence) {
        self.id = id
        self.generation = generation
        self.scheduledAt = scheduledAt
        self.firedAt = firedAt
        self.absoluteError = absoluteError
        self.progress = progress
        self.disposition = disposition
        self.quality = quality
        self.persistence = persistence
    }
}

public struct SpeechCuePose: Equatable, Sendable {
    public var id: String
    public var progress: Double
    public var opacity: Double
    public var scheduledAt: Double
    public var persistence: SpeechCuePersistence

    public init(id: String, progress: Double, opacity: Double, scheduledAt: Double, persistence: SpeechCuePersistence) {
        self.id = id
        self.progress = progress
        self.opacity = opacity
        self.scheduledAt = scheduledAt
        self.persistence = persistence
    }
}

public struct CueFrame: Equatable, Sendable {
    public var generation: PlaybackGeneration
    public var playhead: Double
    public var state: PlaybackTransportState
    public var onsets: [CueOnset]
    public var poses: [SpeechCuePose]
    /// Cue ids a barge-in kept. Transient turn cues are absent.
    public var preservedIDs: [String]
    public var timingAvailable: Bool

    public init(generation: PlaybackGeneration, playhead: Double, state: PlaybackTransportState,
                onsets: [CueOnset], poses: [SpeechCuePose], preservedIDs: [String], timingAvailable: Bool) {
        self.generation = generation
        self.playhead = playhead
        self.state = state
        self.onsets = onsets
        self.poses = poses
        self.preservedIDs = preservedIDs
        self.timingAvailable = timingAvailable
    }

    public static let idle = CueFrame(generation: .idle, playhead: 0, state: .waiting, onsets: [], poses: [],
                                       preservedIDs: [], timingAvailable: false)
}

struct ResolvedCue: Equatable {
    var id: String
    var time: Double
    var duration: Double
    var persistence: SpeechCuePersistence
    var kind: SpeechCueKind
    var quality: AlignmentQuality
    var phraseID: String?
    var wordIndex: Int?
}

struct PendingCue: Equatable {
    var request: SpeechCueRequest
    var duration: Double
}

/// Maps speech time to visual cues. Evaluation is a function of the playback sample.
struct CueScheduler: Equatable {
    private(set) var generation: PlaybackGeneration = .idle
    private var resolved: [ResolvedCue] = []
    private var pending: [PendingCue] = []
    private var emitted: Set<String> = []
    private var phrases: [String: SpeechPhraseAudio] = [:]
    private var boundaries: [String: PhraseBoundary] = [:]
    private(set) var preserved: [ResolvedCue] = []
    var reducedMotion = false

    static let maxCues = 256

    mutating func reset(generation: PlaybackGeneration, keepPersistent: Bool) {
        let kept = keepPersistent ? preserved : []
        self.generation = generation
        resolved = []
        pending = []
        emitted = []
        phrases = [:]
        boundaries = [:]
        preserved = kept
    }

    mutating func upsertPhrase(_ audio: SpeechPhraseAudio) {
        phrases[audio.phraseID] = audio
        resolvePending()
    }

    mutating func clearTurnCues() {
        let removed = Set(resolved.filter { $0.persistence == .turn }.map(\.id))
        resolved.removeAll { $0.persistence == .turn }
        pending.removeAll { $0.request.persistence == .turn }
        emitted.subtract(removed)
    }

    mutating func noteBoundary(_ boundary: PhraseBoundary) {
        guard !boundary.phraseID.isEmpty else { return }
        let key = boundary.phraseID + "/" + boundary.edge.rawValue
        boundaries[key] = boundary
        resolvePending()
    }

    mutating func schedule(_ request: SpeechCueRequest) -> SpeechCueReceipt {
        let id = request.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return .rejected(request.id, "missing cue id") }
        guard resolved.count + pending.count < Self.maxCues else { return .rejected(id, "cue limit") }
        guard !resolved.contains(where: { $0.id == id }), !pending.contains(where: { $0.request.id == id }),
              !preserved.contains(where: { $0.id == id }) else {
            return .rejected(id, "duplicate cue id")
        }
        let duration = animated(request.kind) ? SpeechCueMotion.clampedStroke(request.duration) : max(0, request.duration)
        guard duration.isFinite else { return .rejected(id, "invalid duration") }
        var parked = request
        parked.id = id
        parked.duration = duration
        if case .word(let phraseID, let wordIndex) = parked.at {
            downgradePhraseIfMarkMissing(phraseID, wordIndex: wordIndex)
        }
        if let resolvedCue = resolve(parked) {
            resolved.append(resolvedCue)
            return SpeechCueReceipt(id: id, status: .scheduled(mediaTime: resolvedCue.time, quality: resolvedCue.quality, duration: duration))
        }
        pending.append(PendingCue(request: parked, duration: duration))
        return SpeechCueReceipt(id: id, status: .pending(quality: .boundaryCallback))
    }

    /// Unresolved cues become a static pose at media time zero. Word sync is not claimed.
    @discardableResult
    mutating func degradeUnresolvedToStaticFallback() -> [SpeechCueReceipt] {
        let parked = pending
        pending.removeAll()
        var receipts: [SpeechCueReceipt] = []
        for item in parked {
            let cue = ResolvedCue(id: item.request.id, time: 0, duration: item.duration,
                                  persistence: item.request.persistence, kind: item.request.kind,
                                  quality: .staticFallback, phraseID: nil, wordIndex: nil)
            resolved.append(cue)
            receipts.append(SpeechCueReceipt(id: cue.id, status: .scheduled(mediaTime: 0, quality: .staticFallback, duration: cue.duration)))
        }
        return receipts
    }

    mutating func evaluate(_ sample: PlaybackSample) -> CueFrame {
        guard sample.generation == generation, sample.timingAvailable else {
            return frame(sample: sample, onsets: [])
        }
        guard sample.state == .playing || sample.state == .buffering else {
            return frame(sample: sample, onsets: [])
        }
        var onsets: [CueOnset] = []
        let due = resolved.filter { !emitted.contains($0.id) && $0.time <= sample.playhead + 0.000_001 }
            .sorted { ($0.time, $0.id) < ($1.time, $1.id) }
        for cue in due {
            emitted.insert(cue.id)
            let error = max(0, sample.playhead - cue.time)
            let obsolete = cue.kind == .pulse && sample.playhead > cue.time + cue.duration + 0.000_001
            let disposition: CueDisposition
            if obsolete {
                disposition = .skippedObsolete
            } else if error <= CueTimingBudget.frameSeconds {
                disposition = .onTime
            } else {
                disposition = .applied
            }
            let progress = obsolete ? 0 : SpeechCueMotion.strokeProgress(
                time: sample.playhead, start: cue.time, duration: cue.duration, reducedMotion: reducedMotion)
            onsets.append(CueOnset(id: cue.id, generation: generation, scheduledAt: cue.time, firedAt: sample.playhead,
                                   absoluteError: error, progress: progress, disposition: disposition,
                                   quality: cue.quality, persistence: cue.persistence))
        }
        return frame(sample: sample, onsets: onsets)
    }

    /// Checkpoint. Cues after `playhead` can fire again. Earlier cues are poses, not new onsets.
    mutating func replay(at sample: PlaybackSample) -> CueFrame {
        guard sample.generation == generation else { return frame(sample: sample, onsets: []) }
        emitted = Set(resolved.filter { $0.time <= sample.playhead + 0.000_001 }.map(\.id))
        return frame(sample: sample, onsets: [])
    }

    mutating func interruptKeepingPersistent() -> [String] {
        let kept = (resolved + preserved).filter { $0.persistence == .persistent }
        var seen = Set<String>()
        preserved = kept.filter { seen.insert($0.id).inserted }
        resolved.removeAll()
        pending.removeAll()
        emitted.removeAll()
        return preserved.map(\.id)
    }

    func pose(for cue: ResolvedCue, at time: Double) -> SpeechCuePose {
        let progress = SpeechCueMotion.strokeProgress(time: time, start: cue.time, duration: cue.duration, reducedMotion: reducedMotion)
        let visible = time + 0.000_001 >= cue.time
        let opacity = reducedMotion ? (visible ? 1 : 0) : progress
        return SpeechCuePose(id: cue.id, progress: progress, opacity: opacity, scheduledAt: cue.time, persistence: cue.persistence)
    }

    private func frame(sample: PlaybackSample, onsets: [CueOnset]) -> CueFrame {
        let preservedIDs = Set(preserved.map(\.id))
        var seen = Set<String>()
        let active = (preserved + resolved).filter { cue in
            guard seen.insert(cue.id).inserted else { return false }
            if preservedIDs.contains(cue.id) { return true }
            return emitted.contains(cue.id)
                && cue.time <= sample.playhead + 0.000_001
                && !isObsolete(cue, at: sample.playhead)
        }
        let poses = active.map { cue in
            let at = preservedIDs.contains(cue.id) ? max(sample.playhead, cue.time) : sample.playhead
            return pose(for: cue, at: at)
        }
        return CueFrame(generation: sample.generation, playhead: sample.playhead, state: sample.state,
                        onsets: onsets, poses: poses, preservedIDs: preserved.map(\.id), timingAvailable: sample.timingAvailable)
    }

    private mutating func resolvePending() {
        var still: [PendingCue] = []
        for item in pending {
            if let cue = resolve(item.request) {
                resolved.append(cue)
            } else {
                still.append(item)
            }
        }
        pending = still
    }

    private func resolve(_ request: SpeechCueRequest) -> ResolvedCue? {
        switch request.at {
        case .media(let time):
            guard time.isFinite, time >= 0 else { return nil }
            return ResolvedCue(id: request.id, time: time, duration: request.duration,
                                persistence: request.persistence, kind: request.kind, quality: .phrase,
                                phraseID: nil, wordIndex: nil)
        case .phrase(let id, let edge):
            return phraseTime(id: id, edge: edge).map {
                ResolvedCue(id: request.id, time: $0.time, duration: request.duration,
                            persistence: request.persistence, kind: request.kind, quality: $0.quality,
                            phraseID: id, wordIndex: nil)
            }
        case .word(let phraseID, let wordIndex):
            return wordTime(phraseID: phraseID, wordIndex: wordIndex).map {
                ResolvedCue(id: request.id, time: $0.time, duration: request.duration,
                            persistence: request.persistence, kind: request.kind, quality: $0.quality,
                            phraseID: phraseID, wordIndex: wordIndex)
            }
        }
    }

    private func isObsolete(_ cue: ResolvedCue, at playhead: Double) -> Bool {
        cue.kind == .pulse && playhead > cue.time + cue.duration + 0.000_001
    }

    private func phraseTime(id: String, edge: PhraseEdge) -> (time: Double, quality: AlignmentQuality)? {
        if let audio = phrases[id], audio.sampleCount > 0, audio.quality == .word || audio.quality == .phrase {
            return (edge == .start ? audio.start : audio.end, audio.quality == .word ? .phrase : audio.quality)
        }
        let key = id + "/" + edge.rawValue
        if let boundary = boundaries[key], let time = boundary.mediaTime, time.isFinite, time >= 0 {
            let quality: AlignmentQuality = boundary.quality == .staticFallback ? .staticFallback : boundary.quality
            return (time, quality)
        }
        return nil
    }

    /// A missing word mark drops the whole phrase to its phrase boundary. Missing words are not interpolated.
    private func wordTime(phraseID: String, wordIndex: Int) -> (time: Double, quality: AlignmentQuality)? {
        guard let audio = phrases[phraseID] else {
            return phraseTime(id: phraseID, edge: .start)
        }
        if audio.quality == .word, let mark = audio.wordMarks.first(where: { $0.wordIndex == wordIndex }),
           mark.time.isFinite, mark.time >= 0 {
            return (mark.time, .word)
        }
        if audio.sampleCount > 0 {
            return (audio.start, .phrase)
        }
        return phraseTime(id: phraseID, edge: .start)
    }

    private mutating func downgradePhraseIfMarkMissing(_ phraseID: String, wordIndex: Int) {
        guard var audio = phrases[phraseID], audio.quality == .word else { return }
        let present = audio.wordMarks.contains { $0.wordIndex == wordIndex && $0.time.isFinite && $0.time >= 0 }
        guard !present else { return }
        audio.quality = .phrase
        phrases[phraseID] = audio
        for index in resolved.indices where resolved[index].phraseID == phraseID && resolved[index].wordIndex != nil {
            resolved[index].time = audio.start
            resolved[index].quality = .phrase
        }
    }

    private func animated(_ kind: SpeechCueKind) -> Bool {
        kind == .reveal || kind == .pulse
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

public enum BargeInPolicy: String, Equatable, Sendable {
    case stop
    case duck
}

public struct BargeInResult: Equatable, Sendable {
    public var policy: BargeInPolicy
    public var invalidated: PlaybackGeneration
    public var generation: PlaybackGeneration
    public var preservedIDs: [String]
    public var stopsPlayback: Bool

    public init(policy: BargeInPolicy, invalidated: PlaybackGeneration, generation: PlaybackGeneration,
                preservedIDs: [String], stopsPlayback: Bool) {
        self.policy = policy
        self.invalidated = invalidated
        self.generation = generation
        self.preservedIDs = preservedIDs
        self.stopsPlayback = stopsPlayback
    }
}

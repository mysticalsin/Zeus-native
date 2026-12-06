import Foundation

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

public struct SpeechPhrase: Equatable, Sendable {
    public var id: String
    public var text: String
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

/// Phrase and cue lists for any explain. Phrase ids are `phrase-0`, `phrase-1`, and are not tied to one subject.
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
}

/// Speech timeline. Phrase and word boundaries advance the sample playhead.
/// Wall-clock ticks do not. `onStart` alone is only a labeled best-effort boundary.
public final class SpeechCueSession {
    public let clock: ManualPlaybackClock
    private var scheduler = CueScheduler()
    private var armedPhraseIDs: [String] = []
    public private(set) var boundaryEpoch: UInt64 = 1

    public init(clock: ManualPlaybackClock = ManualPlaybackClock()) {
        self.clock = clock
    }

    public var generation: PlaybackGeneration { clock.sample.generation }
    public var reducedMotion: Bool {
        get { scheduler.reducedMotion }
        set { scheduler.reducedMotion = newValue }
    }

    /// Opens a generation when this session is idle or finished, and resumes a pause.
    @discardableResult
    public func openForBoundaries() -> SpeechBoundaryTurn {
        if clock.sample.state == .paused {
            _ = clock.resume()
        }
        if !clock.acceptsMedia || clock.sample.generation == .idle {
            _ = clock.begin()
            scheduler.reset(generation: clock.sample.generation, keepPersistent: !scheduler.preserved.isEmpty)
        }
        return SpeechBoundaryTurn(generation: clock.sample.generation, epoch: boundaryEpoch)
    }

    /// Records provider marks for one phrase. A missing index downgrades that phrase off word sync.
    public func installAlignment(phraseID: String, marks: [SpeechWordMark], sampleStart: Int, sampleCount: Int, sampleRate: Double) {
        let expected = (marks.map(\.wordIndex).max() ?? -1) + 1
        let quality = SpeechPhraseAudio.wordQuality(marks: marks, expectedCount: expected)
        scheduler.upsertPhrase(SpeechPhraseAudio(phraseID: phraseID, sampleStart: sampleStart, sampleCount: max(0, sampleCount),
                                                  sampleRate: sampleRate, wordMarks: marks, quality: quality))
    }

    /// Advances the sample playhead from one boundary. A stale generation or epoch is ignored.
    /// Pause holds the playhead. A time past audible audio buffers instead of running the picture ahead.
    @discardableResult
    public func advancePlayhead(_ report: SpeechBoundaryReport) -> SpeechPlayheadAdvance {
        let choice = SpeechPlayheadLadder.choose(report)
        let sample = clock.sample
        if report.generation != sample.generation || report.epoch != boundaryEpoch || !clock.acceptsMedia {
            return SpeechPlayheadAdvance(accepted: false, stale: true, playhead: sample.playhead, quality: choice.quality,
                                          label: choice.label, generation: sample.generation, state: sample.state)
        }
        if sample.state == .paused {
            return SpeechPlayheadAdvance(accepted: false, stale: false, playhead: sample.playhead, quality: choice.quality,
                                          label: choice.label, generation: sample.generation, state: sample.state)
        }
        if !choice.movesPlayhead {
            _ = scheduler.degradeUnresolvedToStaticFallback()
            _ = scheduler.evaluate(clock.sample)
            return SpeechPlayheadAdvance(accepted: true, stale: false, playhead: clock.sample.playhead, quality: .staticFallback,
                                          label: SpeechPlayheadLadder.staticFallback, generation: clock.sample.generation, state: clock.sample.state)
        }
        if choice.label == SpeechPlayheadLadder.providerAlignment || choice.label == SpeechPlayheadLadder.sampleCount {
            let heard: Double
            if let index = report.sampleIndex, let rate = report.sampleRate, rate > 0 {
                heard = Double(index) / rate
            } else {
                heard = choice.time
            }
            clock.setAudibleThrough(min(choice.time, max(0, heard)))
        }
        if choice.quality == .word || choice.quality == .phrase || choice.quality == .boundaryCallback {
            scheduler.noteBoundary(PhraseBoundary(phraseID: report.phraseID, edge: report.edge, mediaTime: choice.time, quality: choice.quality))
        }
        _ = clock.advance(to: choice.time)
        _ = scheduler.evaluate(clock.sample)
        let after = clock.sample
        return SpeechPlayheadAdvance(accepted: true, stale: false, playhead: after.playhead, quality: choice.quality,
                                      label: choice.label, generation: after.generation, state: after.state)
    }

    @discardableResult
    public func scheduleCue(at time: SpeechCueTime, id: String, duration: Double = SpeechCueMotion.proposedStroke,
                            persistence: SpeechCuePersistence = .turn, kind: SpeechCueKind = .reveal) -> SpeechCueReceipt {
        if clock.sample.state == .failed || clock.sample.state == .outputUnavailable || clock.sample.state == .canceled {
            return .rejected(id, "output unavailable")
        }
        _ = openForBoundaries()
        return scheduler.schedule(SpeechCueRequest(id: id, at: time, duration: duration, persistence: persistence, kind: kind))
    }

    /// Loads phrase cues for the lines about to be spoken. Playback stays put until a boundary arrives.
    public func armExplain(_ lines: [ExplainLine]) {
        let timeline = ExplainCueTimeline.make(lines: lines)
        _ = openForBoundaries()
        scheduler.clearTurnCues()
        armedPhraseIDs = timeline.script.phrases.map(\.id)
        for cue in timeline.cues {
            _ = scheduler.schedule(cue)
        }
    }

    /// The next phrase the live speaker should announce. Armed explain lines win over `spoken-N`.
    public func takeLivePhraseID(fallback serial: Int) -> String {
        if !armedPhraseIDs.isEmpty { return armedPhraseIDs.removeFirst() }
        return "spoken-\(serial)"
    }

    @discardableResult
    public func sample() -> CueFrame {
        scheduler.evaluate(clock.sample)
    }

    /// Freezes the playhead and drops boundary callbacks that were already in flight.
    @discardableResult
    public func pause() -> CueFrame {
        _ = invalidateBoundaries()
        _ = clock.pause()
        return scheduler.evaluate(clock.sample)
    }

    @discardableResult
    public func resume() -> CueFrame {
        _ = clock.resume()
        return scheduler.evaluate(clock.sample)
    }

    /// Moves the playhead and forgets cues that had fired after the new time.
    /// A boundary minted before the seek cannot move the playhead.
    @discardableResult
    public func seek(to playhead: Double) -> CueFrame {
        _ = invalidateBoundaries()
        let sample = clock.seek(to: playhead)
        return scheduler.replay(at: sample)
    }

    /// Playback speed. Cue media times and the playhead do not move.
    @discardableResult
    public func setRate(_ rate: Double) -> Bool {
        clock.setRate(rate)
    }

    @discardableResult
    public func bargeIn(policy: BargeInPolicy = .stop) -> BargeInResult {
        let decision = SpeechBargeInDecision.decide(policy)
        _ = invalidateBoundaries()
        let invalidated = clock.sample.generation
        let preserved = scheduler.interruptKeepingPersistent()
        let sample = clock.bargeIn()
        scheduler.reset(generation: sample.generation, keepPersistent: true)
        armedPhraseIDs = []
        return BargeInResult(policy: policy, invalidated: invalidated, generation: sample.generation,
                              preservedIDs: preserved, stopsPlayback: decision.stopsPlayback)
    }

    @discardableResult
    public func cancel() -> CueFrame {
        _ = invalidateBoundaries()
        _ = scheduler.interruptKeepingPersistent()
        scheduler.reset(generation: clock.sample.generation, keepPersistent: false)
        armedPhraseIDs = []
        _ = clock.cancel()
        return scheduler.evaluate(clock.sample)
    }

    @discardableResult
    public func useStaticFallback() -> [SpeechCueReceipt] {
        scheduler.degradeUnresolvedToStaticFallback()
    }

    @discardableResult
    public func invalidateBoundaries() -> UInt64 {
        boundaryEpoch &+= 1
        if boundaryEpoch == 0 { boundaryEpoch = 1 }
        return boundaryEpoch
    }
}

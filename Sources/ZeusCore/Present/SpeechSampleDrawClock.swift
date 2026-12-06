import Foundation

/// Playhead for marks that are drawn while speech is playing.
///
/// Time moves when played frames arrive, or when a phrase boundary opens the next
/// sentence. It does not read a wall clock and it does not estimate words per minute.
/// A paused, buffering, cancelled, or retired generation ignores later input.
/// This is not an audio-device timeline. A fraction here is not a hardware percentile.
public struct SpeechSampleDrawClock: Equatable, Sendable {
    public enum Source: String, Equatable, Sendable {
        case silent
        case phraseBoundary
        case speechSamples
    }

    public private(set) var source: Source
    public private(set) var presentationTime: Double
    public private(set) var heardFrames: Int
    public private(set) var sampleRate: Int
    public private(set) var rate: Double
    public private(set) var paused: Bool
    public private(set) var buffering: Bool
    public private(set) var cancelled: Bool
    public private(set) var generation: Int
    public private(set) var engaged: Bool
    public private(set) var highestStartedPhrase: Int?

    private var pendingFrames: Double
    private var activePhrase: Int?
    private var earlyFrames: Int
    private var playedInPhrase: [Int: Int]
    private var budgets: [Int: Int]
    private var peakFraction: [Int: Double]
    private var completedPhrases: Set<Int>

    public init() {
        source = .silent
        presentationTime = 0
        heardFrames = 0
        sampleRate = 24_000
        rate = 1
        paused = false
        buffering = false
        cancelled = false
        generation = 0
        engaged = false
        highestStartedPhrase = nil
        pendingFrames = 0
        activePhrase = nil
        earlyFrames = 0
        playedInPhrase = [:]
        budgets = [:]
        peakFraction = [:]
        completedPhrases = []
    }

    /// Opens a turn. The returned generation is the only one later input may use.
    public mutating func beginTurn() -> Int {
        generation += 1
        source = .silent
        presentationTime = 0
        heardFrames = 0
        pendingFrames = 0
        paused = false
        buffering = false
        cancelled = false
        engaged = true
        highestStartedPhrase = nil
        activePhrase = nil
        earlyFrames = 0
        playedInPhrase = [:]
        budgets = [:]
        peakFraction = [:]
        completedPhrases = []
        return generation
    }

    /// Drops the turn. A callback that still holds the old generation cannot move the clock.
    public mutating func retire() {
        generation += 1
        engaged = false
        cancelled = true
        paused = true
        activePhrase = nil
    }

    public mutating func pause() { paused = true }
    public mutating func resume() {
        guard !cancelled else { return }
        paused = false
    }

    public mutating func setBuffering(_ buffering: Bool) { self.buffering = buffering }

    /// Changes how fast future frames become seconds. The playhead and phrase fractions stay.
    public mutating func setRate(_ rate: Double) {
        guard rate.isFinite, rate > 0, rate <= 4 else { return }
        self.rate = rate
    }

    /// Opens `index` when it is the next sentence. The previous sentence's ink is then complete.
    /// `frameBudget` is that sentence's queued frame count. Zero leaves the fraction at the opening
    /// step until the next boundary, instead of inventing a duration.
    public mutating func notePhraseBoundary(_ index: Int, generation: Int, frameBudget: Int = 0) {
        guard accepts(generation) else { return }
        guard index >= 0, index < 64 else { return }
        let expected = (highestStartedPhrase ?? -1) + 1
        guard index == expected else { return }
        if let previous = highestStartedPhrase {
            completedPhrases.insert(previous)
            peakFraction[previous] = 1
        }
        highestStartedPhrase = index
        activePhrase = index
        if earlyFrames > 0 {
            playedInPhrase[index, default: 0] += earlyFrames
            earlyFrames = 0
        }
        if frameBudget > 0 {
            budgets[index] = frameBudget
        }
        storeFraction(index)
        if source == .silent { source = .phraseBoundary }
    }

    /// Heard frames of the phrase that is already open. Leftover frames stay so a slow rate
    /// does not drop them. Frames do not move a paused, buffering, or stale clock.
    public mutating func acceptPlayedFrames(_ frames: Int, sampleRate: Int, generation: Int) {
        guard accepts(generation) else { return }
        guard frames > 0, sampleRate >= 8_000, sampleRate <= 384_000 else { return }
        if self.sampleRate != sampleRate {
            if self.sampleRate > 0, pendingFrames > 0 {
                let leftover = pendingFrames / Double(self.sampleRate) * rate
                if leftover.isFinite, leftover > 0 { presentationTime += leftover }
            }
            pendingFrames = 0
            self.sampleRate = sampleRate
        }
        let incoming = Double(frames) * rate
        guard incoming.isFinite, incoming > 0 else { return }
        pendingFrames += incoming
        let whole = Int(pendingFrames.rounded(.down))
        if whole > 0 {
            pendingFrames -= Double(whole)
            let seconds = Double(whole) / Double(sampleRate)
            if seconds.isFinite { presentationTime += seconds }
        }
        // Phrase progress counts the frames that finished, not the rate. Rate only
        // changes how those frames become seconds, so a faster rate cannot finish the ink early.
        heardFrames += frames
        if let phrase = activePhrase {
            playedInPhrase[phrase, default: 0] += frames
            if let budget = budgets[phrase], budget > 0, playedInPhrase[phrase, default: 0] >= budget {
                completedPhrases.insert(phrase)
            }
            storeFraction(phrase)
            source = .speechSamples
        } else {
            earlyFrames += frames
        }
    }

    public func fraction(for phrase: Int) -> Double {
        if completedPhrases.contains(phrase) { return 1 }
        return peakFraction[phrase] ?? 0
    }

    public func phraseIsComplete(_ phrase: Int) -> Bool {
        completedPhrases.contains(phrase)
    }

    /// Sentence indexes that may be on screen. Index 0 is the opening frame.
    /// A later index waits until that phrase boundary has been accepted.
    public func revealedSentences(count: Int) -> [Int] {
        guard engaged, count > 0 else { return [] }
        let limit = min(count, 64)
        var ready = [0]
        guard let started = highestStartedPhrase, started > 0 else { return ready }
        for index in 1...min(started, limit - 1) {
            ready.append(index)
        }
        return ready
    }

    private func accepts(_ generation: Int) -> Bool {
        engaged && !cancelled && !paused && !buffering && generation == self.generation
    }

    private mutating func storeFraction(_ index: Int) {
        let raw: Double
        if completedPhrases.contains(index) {
            raw = 1
        } else if let budget = budgets[index], budget > 0 {
            raw = min(1, Double(playedInPhrase[index] ?? 0) / Double(budget))
        } else {
            raw = 0
        }
        peakFraction[index] = max(peakFraction[index] ?? 0, raw)
    }
}

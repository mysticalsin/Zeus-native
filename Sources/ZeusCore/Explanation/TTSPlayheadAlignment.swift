import Foundation

/// Pass 4. Word and phrase cues share one playhead.
///
/// Marks are caller-supplied. This type does not call a provider, read a player,
/// or estimate a time from a word count. `providerCalled` stays false.
///
/// An interior word starts at or after zero and before the phrase end. A mark
/// that begins at or after that end is held on the phrase boundary, so the cue
/// meets the playhead there and does not start inside the next phrase. A missing
/// mark, a non-finite time, a negative start, an end before its start, or two
/// different starts for one word index is not an interior word.
public enum TTSPlayheadAlignment {
    public static let pass = 4
    public static let providerCalled = false

    public enum WordPlace: Equatable, Sendable {
        /// Measured start, in seconds from the phrase start, strictly inside the phrase.
        case interior(Double)
        /// The mark begins at or after the phrase end. Hold the cue on that boundary.
        case phraseEnd
        /// No usable mark. The cue uses the phrase start.
        case phraseStart
    }

    public static func place(wordIndex: Int?, marks: [ExplanationAlignmentMark], duration: Double) -> WordPlace {
        guard let wordIndex, duration.isFinite, duration > 0 else { return .phraseStart }
        let usable = marks.filter { mark in
            mark.wordIndex == wordIndex
                && mark.start.isFinite && mark.end.isFinite
                && mark.end >= mark.start && mark.start >= 0
        }
        let starts = Set(usable.map(\.start))
        guard starts.count == 1, let start = starts.first else { return .phraseStart }
        if start < duration { return .interior(start) }
        return .phraseEnd
    }

    /// Cue times for one chunk, in seconds from the chunk start.
    ///
    /// A word cue with no usable mark falls every word cue in the chunk back to
    /// the phrase start. An end cue stays on the phrase end. A mark past the
    /// phrase is held at that end. Each time is at least the previous cue's time,
    /// so a prefix playhead cannot skip a later cue or reveal it early.
    public static func playbackTimes(cues: [ExplanationCue], marks: [ExplanationAlignmentMark], duration: Double) -> [Double] {
        let safeDuration = duration.isFinite && duration > 0 ? duration : 0
        let wordCues = cues.filter { $0.anchor.kind == .word }
        let incomplete = wordCues.contains {
            if case .phraseStart = place(wordIndex: $0.anchor.wordIndex, marks: marks, duration: safeDuration) {
                return true
            }
            return false
        }
        if incomplete {
            return cues.map { $0.anchor.kind == .end ? safeDuration : 0 }
        }
        var times: [Double] = []
        var previous = 0.0
        for cue in cues {
            let raw: Double
            switch cue.anchor.kind {
            case .start:
                raw = 0
            case .end:
                raw = safeDuration
            case .word:
                switch place(wordIndex: cue.anchor.wordIndex, marks: marks, duration: safeDuration) {
                case .interior(let start): raw = start
                case .phraseEnd: raw = safeDuration
                case .phraseStart: raw = 0
                }
            }
            let time = max(previous, min(max(raw, 0), safeDuration))
            times.append(time)
            previous = time
        }
        return times
    }

    /// The playhead has reached `onset` on the sample grid.
    ///
    /// The onset sample rounds up and the position sample rounds down, so a
    /// position whose millisecond display already matches the word stays waiting
    /// until the spoken sample. Once `position` is at `audibleEnd`, a cue that
    /// was scheduled at or before that end is due, including when the chunk
    /// ends on a partial sample. A rate outside the audio range compares seconds.
    public static func playheadReached(onset: Double, position: Double, sampleRate: Double, audibleEnd: Double) -> Bool {
        guard onset.isFinite, position.isFinite, position >= 0 else { return false }
        guard let onsetSample = samples(onset, rate: sampleRate, rounding: .up),
              let positionSample = samples(position, rate: sampleRate, rounding: .down) else {
            return onset <= position
        }
        if positionSample >= onsetSample { return true }
        return audibleEnd.isFinite && position >= audibleEnd && onset <= audibleEnd
    }

    private static func samples(_ seconds: Double, rate: Double, rounding: FloatingPointRoundingRule) -> Int? {
        guard seconds.isFinite, seconds >= 0, rate.isFinite, (8_000...192_000).contains(rate) else { return nil }
        var scaled = seconds * rate
        guard scaled.isFinite, scaled >= 0, scaled <= Double(Int.max) else { return nil }
        let nearest = scaled.rounded(.toNearestOrAwayFromZero)
        if abs(scaled - nearest) < 1e-4 { scaled = nearest }
        let directed = scaled.rounded(rounding)
        guard directed.isFinite, directed >= 0, directed <= Double(Int.max) else { return nil }
        return Int(directed)
    }
}

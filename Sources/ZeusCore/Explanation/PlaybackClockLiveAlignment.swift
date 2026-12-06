import Foundation

/// Pass 2 of speech-synced cue timing.
///
/// The caller supplies word marks it already measured (an ElevenLabs alignment
/// object, or system-speech marker facts) and a media position it already
/// observed. This type does not open a connection, read a player, estimate
/// words per minute, or claim a hardware percentile. `providerCalled` stays false.
///
/// A chunk is retimed only when every word-anchored cue in that chunk has a
/// usable mark. A partial or invalid set drops that chunk's fixture marks, so
/// those cues fall back to the phrase start and are labeled `.phrase`.
/// Chunks the caller does not mention keep their fixture marks.
public enum PlaybackClockLiveAlignment {
    public static let pass = 2
    public static let providerCalled = false
    public static let callerSource = "caller-supplied-marks"
    public static let fixtureSource = "fixture"

    public struct Report: Equatable, Sendable {
        public var pass: Int
        public var providerCalled: Bool
        public var source: String
        /// Chunks whose word cues took the caller-supplied marks.
        public var replacedChunks: [String]
        /// Chunks whose supplied marks were incomplete or unusable, so the
        /// fixture word times were not kept.
        public var phraseFallbackChunks: [String]

        public init(pass: Int, providerCalled: Bool, source: String,
                    replacedChunks: [String], phraseFallbackChunks: [String]) {
            self.pass = pass
            self.providerCalled = providerCalled
            self.source = source
            self.replacedChunks = replacedChunks
            self.phraseFallbackChunks = phraseFallbackChunks
        }
    }

    public struct Applied: Equatable, Sendable {
        public var alignment: [String: [ExplanationAlignmentMark]]
        public var report: Report
        public init(alignment: [String: [ExplanationAlignmentMark]], report: Report) {
            self.alignment = alignment
            self.report = report
        }
    }

    /// Word marks from ElevenLabs character times. Audio bytes are not read.
    public static func marks(from fragments: [ExplanationElevenLabsAlignment.Fragment],
                             duration: Double) -> [ExplanationAlignmentMark] {
        ExplanationElevenLabsAlignment.marks(from: fragments, duration: duration).map {
            ExplanationAlignmentMark(wordIndex: $0.wordIndex, start: $0.start, end: $0.end)
        }
    }

    /// Word marks from system-speech facts, keyed by the utterance word index.
    public static func marks(text: String, markers: [SystemSpeechMarkerFact],
                             duration: Double) -> [ExplanationAlignmentMark] {
        SystemSpeechMarkerAlignment.playbackMarks(text: text, markers: markers, duration: duration)
    }

    public static func apply(fixture: [String: [ExplanationAlignmentMark]],
                             live: [String: [ExplanationAlignmentMark]],
                             events: [ExplanationEvent],
                             phrases: [PhraseSpan]) -> Applied {
        var alignment = fixture
        var replaced: [String] = []
        var fallback: [String] = []
        for chunkID in live.keys.sorted() {
            let marks = live[chunkID] ?? []
            guard let event = events.first(where: { $0.speech.chunkID == chunkID }) else { continue }
            let wordCues = event.cues.filter { $0.anchor.kind == .word }
            guard !wordCues.isEmpty else { continue }
            let phrase = phrases.first { $0.beatID == event.beatID }
            let needed = wordCues.compactMap(\.anchor.wordIndex)
            let complete = needed.count == wordCues.count
                && phrase.map { usable(marks, duration: $0.duration) } == true
                && Set(needed).isSubset(of: Set(marks.map(\.wordIndex)))
            if complete {
                alignment[chunkID] = marks
                replaced.append(chunkID)
            } else {
                alignment[chunkID] = []
                fallback.append(chunkID)
            }
        }
        let report = Report(pass: pass, providerCalled: providerCalled,
                            source: live.isEmpty ? fixtureSource : callerSource,
                            replacedChunks: replaced, phraseFallbackChunks: fallback)
        return Applied(alignment: alignment, report: report)
    }

    /// How far the playhead is past a due onset, in seconds.
    /// Nil while the cue is still waiting, or while pause or buffering holds the clock.
    /// This is subtraction on the supplied sample. It is not a hardware percentile.
    public static func onsetError(onset: Double, sample: PlaybackClockSample) -> Double? {
        guard !sample.paused, !sample.buffering,
              onset.isFinite, sample.presentationTime.isFinite, sample.presentationTime >= onset else { return nil }
        let error = sample.presentationTime - onset
        guard error.isFinite else { return nil }
        return error
    }

    private static func usable(_ marks: [ExplanationAlignmentMark], duration: Double) -> Bool {
        guard marks.count <= 4096, duration.isFinite, duration > 0, duration <= 300 else { return false }
        var previousIndex = -1
        var previousEnd = 0.0
        for mark in marks {
            guard mark.wordIndex > previousIndex, mark.wordIndex <= 4096,
                  mark.start.isFinite, mark.end.isFinite,
                  mark.start >= previousEnd, mark.end >= mark.start, mark.end <= duration else { return false }
            previousIndex = mark.wordIndex
            previousEnd = mark.end
        }
        return true
    }
}

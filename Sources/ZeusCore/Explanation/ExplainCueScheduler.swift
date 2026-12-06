import Foundation

/// How a cue onset was chosen. This is a property of the fixture clock, not of a live provider.
public enum CueAlignmentKind: String, Equatable, Sendable {
    /// A fixture or provider alignment mark matched the cue's word index.
    case word
    /// The cue is bound to the start or end of a phrase-sized audio chunk.
    case phrase
    /// No clock. Every cue is placed at presentation time zero and labeled as such.
    case staticFallback
}

public struct PhraseSpan: Equatable, Sendable {
    public var beatID: String
    public var duration: Double
    public init(beatID: String, duration: Double) {
        self.beatID = beatID
        self.duration = duration
    }
}

public struct CueScheduleEntry: Equatable, Sendable {
    public var cueID: String
    public var beatID: String
    public var onset: Double
    public var alignment: CueAlignmentKind
    public init(cueID: String, beatID: String, onset: Double, alignment: CueAlignmentKind) {
        self.cueID = cueID
        self.beatID = beatID
        self.onset = onset
        self.alignment = alignment
    }
}

/// Maps phrase chunks and alignment marks onto cue onsets for an explanation scene.
///
/// Named `ExplainCueScheduler` so it does not redeclare Speech `CueScheduler` from #948.
/// That speech scheduler stays unchanged. Word anchors use a matching mark when one was
/// supplied and its start lies inside the phrase. A mark that begins at or after the
/// phrase end is held on that boundary, so it does not start inside the next phrase.
/// A missing, non-finite, or conflicting mark falls back to the phrase start and is
/// labeled `.phrase`, never a guessed words-per-minute time. `staticFallback` places every cue at zero.
public enum ExplainCueScheduler {
    public static let stubNote = PlaybackClockStub.note

    public static func schedule(events: [ExplanationEvent], phrases: [PhraseSpan],
                                alignment: [String: [ExplanationAlignmentMark]],
                                staticFallback: Bool) throws -> [CueScheduleEntry] {
        try ExplanationSceneReducer.check(!events.isEmpty, "cue schedule events")
        var cursor = 0.0
        var entries: [CueScheduleEntry] = []
        for event in events {
            guard let phrase = phrases.first(where: { $0.beatID == event.beatID }) else {
                throw ExplanationFailure.invalid("missing phrase")
            }
            try ExplanationSceneReducer.check(phrase.duration.isFinite && phrase.duration > 0 && phrase.duration <= 300,
                                              "phrase duration")
            let marks = alignment[event.speech.chunkID] ?? []
            for cue in event.cues {
                let onset: Double
                let kind: CueAlignmentKind
                if staticFallback {
                    onset = 0
                    kind = .staticFallback
                } else {
                    switch cue.anchor.kind {
                    case .start:
                        onset = cursor
                        kind = .phrase
                    case .end:
                        onset = cursor + phrase.duration
                        kind = .phrase
                    case .word:
                        switch TTSPlayheadAlignment.place(wordIndex: cue.anchor.wordIndex, marks: marks,
                                                           duration: phrase.duration) {
                        case .interior(let start):
                            onset = cursor + start
                            kind = .word
                        case .phraseEnd:
                            onset = cursor + phrase.duration
                            kind = .phrase
                        case .phraseStart:
                            onset = cursor
                            kind = .phrase
                        }
                    }
                }
                try ExplanationSceneReducer.check(onset.isFinite && onset >= 0, "cue onset")
                entries.append(CueScheduleEntry(cueID: cue.id, beatID: event.beatID, onset: onset, alignment: kind))
            }
            if !staticFallback { cursor += phrase.duration }
        }
        return entries
    }

    public static func admitted(_ schedule: [CueScheduleEntry], at sample: PlaybackClockSample) -> [CueScheduleEntry] {
        guard sample.presentationTime.isFinite, sample.presentationTime >= 0 else { return [] }
        return schedule.filter { $0.onset <= sample.presentationTime }
    }
}

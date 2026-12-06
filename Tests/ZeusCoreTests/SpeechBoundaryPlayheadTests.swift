import Foundation
import Testing
@testable import ZeusCore

@Suite struct SpeechBoundaryPlayheadTests {
    private func session() -> (SpeechCueSession, SpeechBoundaryTurn) {
        let clock = SpeechCueSession()
        return (clock, clock.openForBoundaries())
    }

    private func heard(_ turn: SpeechBoundaryTurn, phrase: String = "phrase-0", frames: Int, rate: Double = 24_000,
                       marks: [SpeechWordMark] = [], end: Int? = nil, hint: Double? = nil,
                       edge: PhraseEdge = .end) -> SpeechBoundaryReport {
        SpeechOutputBoundaries.report(phraseID: phrase, edge: edge, generation: turn.generation, epoch: turn.epoch,
                                       wordMarks: marks, heardFrames: frames, sampleRate: rate, phraseEndFrames: end,
                                       boundaryHint: hint)
    }

    @Test func providerAlignmentAdvancesThePlayheadAheadOfSampleCounts() {
        let (clock, turn) = session()
        let marks = [SpeechWordMark(wordIndex: 0, time: 0.40)]
        clock.installAlignment(phraseID: "phrase-0", marks: marks, sampleStart: 0, sampleCount: 24_000, sampleRate: 24_000)
        let receipt = clock.scheduleCue(at: .word(phraseID: "phrase-0", wordIndex: 0), id: "arrow")
        guard case .scheduled(let media, let quality, _) = receipt.status else {
            Issue.record("word cue was not scheduled")
            return
        }
        #expect(media == 0.40)
        #expect(quality == .word)
        let report = heard(turn, frames: 19_200, marks: marks, hint: 0.10)
        #expect(report.alignmentTime == 0.40)
        let advance = clock.advancePlayhead(report)
        #expect(advance.accepted)
        #expect(advance.label == SpeechPlayheadLadder.providerAlignment)
        #expect(advance.quality == .word)
        #expect(advance.playhead == 0.40)
        #expect(clock.clock.sample.playhead == 0.40)
        #expect(clock.sample().poses.contains { $0.id == "arrow" && abs($0.scheduledAt - 0.40) < 0.000_001 })
    }

    @Test func sampleCountsAdvanceWhenTheProviderHasNoAlignment() {
        let (clock, turn) = session()
        let report = heard(turn, frames: 4_800)
        #expect(report.alignmentTime == nil)
        #expect(report.sampleIndex == 4_800)
        let advance = clock.advancePlayhead(report)
        #expect(advance.accepted)
        #expect(advance.label == SpeechPlayheadLadder.sampleCount)
        #expect(advance.quality == .phrase)
        #expect(abs(advance.playhead - 0.20) < 0.000_001)
        #expect(advance.state == .playing)
    }

    @Test func aBestEffortBoundaryIsLabeledAndDoesNotPretendToBeAlignment() {
        let (clock, turn) = session()
        clock.clock.setAudibleThrough(1)
        let report = SpeechBoundaryReport(phraseID: "phrase-0", edge: .start, generation: turn.generation, epoch: turn.epoch,
                                           boundaryHint: 0.25)
        let advance = clock.advancePlayhead(report)
        #expect(advance.accepted)
        #expect(advance.label == SpeechPlayheadLadder.bestEffortBoundary)
        #expect(advance.quality == .boundaryCallback)
        #expect(abs(advance.playhead - 0.25) < 0.000_001)
        #expect(advance.label != SpeechPlayheadLadder.providerAlignment)
    }

    @Test func missingTimingUsesAStaticFallbackAndDoesNotMoveThePlayhead() {
        let (clock, turn) = session()
        let moved = clock.advancePlayhead(heard(turn, frames: 2_400))
        #expect(abs(moved.playhead - 0.10) < 0.000_001)
        let report = SpeechBoundaryReport(phraseID: "phrase-0", edge: .end, generation: turn.generation, epoch: turn.epoch)
        let advance = clock.advancePlayhead(report)
        #expect(advance.accepted)
        #expect(!advance.stale)
        #expect(advance.label == SpeechPlayheadLadder.staticFallback)
        #expect(advance.quality == .staticFallback)
        #expect(abs(advance.playhead - 0.10) < 0.000_001)
        #expect(abs(clock.clock.sample.playhead - 0.10) < 0.000_001)
    }

    @Test func aMissingWordMarkDoesNotInventATime() {
        let (clock, _) = session()
        let marks = [SpeechWordMark(wordIndex: 0, time: 0.10), SpeechWordMark(wordIndex: 2, time: 0.50)]
        clock.installAlignment(phraseID: "phrase-0", marks: marks, sampleStart: 0, sampleCount: 24_000, sampleRate: 24_000)
        let receipt = clock.scheduleCue(at: .word(phraseID: "phrase-0", wordIndex: 1), id: "gap")
        guard case .scheduled(let media, let quality, _) = receipt.status else {
            Issue.record("gap cue was not scheduled")
            return
        }
        #expect(quality == .phrase)
        #expect(media == 0)
        #expect(media != 0.30)
    }

    @Test func pauseRejectsABoundaryAndKeepsThePlayhead() {
        let (clock, turn) = session()
        let started = clock.advancePlayhead(heard(turn, frames: 9_600))
        #expect(abs(started.playhead - 0.40) < 0.000_001)
        let frozen = clock.pause()
        #expect(frozen.state == .paused)
        #expect(abs(frozen.playhead - 0.40) < 0.000_001)
        let stale = clock.advancePlayhead(heard(turn, frames: 21_600))
        #expect(stale.stale)
        #expect(!stale.accepted)
        #expect(abs(clock.clock.sample.playhead - 0.40) < 0.000_001)
        let during = SpeechBoundaryReport(phraseID: "phrase-0", edge: .end, generation: clock.generation,
                                           epoch: clock.boundaryEpoch, sampleIndex: 21_600, sampleRate: 24_000)
        let held = clock.advancePlayhead(during)
        #expect(!held.accepted)
        #expect(!held.stale)
        #expect(abs(held.playhead - 0.40) < 0.000_001)
        _ = clock.resume()
        let after = clock.advancePlayhead(SpeechBoundaryReport(phraseID: "phrase-0", edge: .end, generation: clock.generation,
                                                                 epoch: clock.boundaryEpoch, sampleIndex: 16_800, sampleRate: 24_000))
        #expect(after.accepted)
        #expect(abs(after.playhead - 0.70) < 0.000_001)
    }

    @Test func seekDropsCuesAfterThePlayheadAndRejectsAStaleBoundary() {
        let (clock, turn) = session()
        clock.clock.setAudibleThrough(2)
        _ = clock.scheduleCue(at: .media(0.20), id: "early")
        _ = clock.scheduleCue(at: .media(0.80), id: "late")
        let played = clock.advancePlayhead(heard(turn, frames: 24_000))
        #expect(abs(played.playhead - 1) < 0.000_001)
        #expect(clock.sample().poses.contains { $0.id == "early" })
        #expect(clock.sample().poses.contains { $0.id == "late" })
        let frame = clock.seek(to: 0.30)
        #expect(abs(frame.playhead - 0.30) < 0.000_001)
        #expect(frame.poses.contains { $0.id == "early" })
        #expect(!frame.poses.contains { $0.id == "late" })
        let stale = clock.advancePlayhead(heard(turn, frames: 21_600))
        #expect(stale.stale)
        #expect(abs(clock.clock.sample.playhead - 0.30) < 0.000_001)
        let live = SpeechBoundaryTurn(generation: clock.generation, epoch: clock.boundaryEpoch)
        let continued = clock.advancePlayhead(heard(live, frames: 12_000))
        #expect(continued.accepted)
        #expect(abs(continued.playhead - 0.50) < 0.000_001)
        #expect(!clock.sample().poses.contains { $0.id == "late" })
    }

    @Test func rateChangeDoesNotMoveThePlayheadOrCueTimes() {
        let (clock, turn) = session()
        clock.clock.setAudibleThrough(2)
        let receipt = clock.scheduleCue(at: .media(0.50), id: "mark")
        guard case .scheduled(let media, _, _) = receipt.status else {
            Issue.record("cue was not scheduled")
            return
        }
        #expect(media == 0.50)
        let before = clock.clock.sample.playhead
        #expect(clock.setRate(2))
        #expect(clock.clock.sample.rate == 2)
        #expect(clock.clock.sample.playhead == before)
        #expect(!clock.setRate(8))
        #expect(clock.clock.sample.rate == 2)
        let advance = clock.advancePlayhead(heard(turn, frames: 12_000))
        #expect(abs(advance.playhead - 0.50) < 0.000_001)
        #expect(clock.sample().poses.contains { $0.id == "mark" && abs($0.scheduledAt - 0.50) < 0.000_001 })
        #expect(clock.clock.sample.rate == 2)
    }

    @Test func bufferingHoldsThePlayheadAndSkipsCuesPastAudibleAudio() {
        let (clock, turn) = session()
        clock.clock.setAudibleThrough(1)
        _ = clock.scheduleCue(at: .media(0.20), id: "heard")
        _ = clock.scheduleCue(at: .media(1.40), id: "ahead")
        let report = SpeechBoundaryReport(phraseID: "phrase-0", edge: .end, generation: turn.generation, epoch: turn.epoch,
                                           boundaryHint: 1.50)
        let advance = clock.advancePlayhead(report)
        #expect(advance.accepted)
        #expect(advance.label == SpeechPlayheadLadder.bestEffortBoundary)
        #expect(abs(advance.playhead - 1) < 0.000_001)
        #expect(advance.state == .buffering)
        #expect(clock.sample().poses.contains { $0.id == "heard" })
        #expect(!clock.sample().poses.contains { $0.id == "ahead" })
        #expect(!clock.sample().onsets.contains { $0.id == "ahead" })
    }

    @Test func bargeInRejectsAStaleBoundaryAndDropsTurnCues() {
        let (clock, turn) = session()
        clock.clock.setAudibleThrough(2)
        _ = clock.scheduleCue(at: .media(0.20), id: "turn-mark", persistence: .turn)
        _ = clock.scheduleCue(at: .media(0.20), id: "kept", persistence: .persistent)
        _ = clock.advancePlayhead(heard(turn, frames: 12_000))
        #expect(clock.sample().poses.contains { $0.id == "turn-mark" })
        let result = clock.bargeIn()
        #expect(result.invalidated == turn.generation)
        #expect(result.generation != turn.generation)
        #expect(result.preservedIDs == ["kept"])
        #expect(result.stopsPlayback)
        #expect(clock.clock.sample.playhead == 0)
        #expect(clock.sample().poses.contains { $0.id == "kept" })
        #expect(!clock.sample().poses.contains { $0.id == "turn-mark" })
        let stale = clock.advancePlayhead(heard(turn, frames: 18_000))
        #expect(stale.stale)
        #expect(!stale.accepted)
        #expect(clock.clock.sample.playhead == 0)
        #expect(clock.generation == result.generation)
    }
}

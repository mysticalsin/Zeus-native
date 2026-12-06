import Foundation
import Testing
@testable import ZeusCore

@Suite struct SimultaneousVoiceDrawTests {
    @Test func aLateAudioStartCannotStampTheNextTurnAndWallTimeCannotSkipAheadOfSpeech() {
        var session = SimultaneousVoiceDraw()
        session.begin(sentenceCount: 3, speak: true, beats: [0, 1, 2])
        let retired = session.generation
        #expect(session.noteElapsed(0) == [0])
        #expect(session.noteElapsed(3) == [])
        #expect(session.noteAudioStart(generation: retired, index: 0, at: 0.1) == [])
        #expect(session.revealedMarks == [0])
        session.retire()
        #expect(session.noteAudioStart(generation: retired, index: 1, at: 0.4) == nil)
        #expect(session.noteElapsed(4) == [])

        session.begin(sentenceCount: 3, speak: true, beats: [0, 1, 2])
        let live = session.generation
        #expect(live != retired)
        #expect(session.noteAudioStart(generation: retired, index: 0, at: 0.2) == nil)
        #expect(session.audioStarts == [nil, nil, nil])
        #expect(session.noteElapsed(2) == [0])
        #expect(session.noteElapsed(2) == [])
        #expect(session.noteAudioStart(generation: live, index: 0, at: 0.3) == [])
        #expect(session.audioStarts[0] == 0.3)
        #expect(session.noteElapsed(5) == [])
        #expect(session.revealedMarks == [0])
        #expect(session.noteAudioStart(generation: live, index: 1, at: 1.1) == [1])
        #expect(session.revealedMarks == [0, 1])
        #expect(session.noteAudioStart(generation: live, index: 1, at: 9) == [])
        #expect(session.audioStarts[1] == 1.1)
    }

    @Test func aSpokenOpeningBeatDoesNotPullLaterMarks() {
        var session = SimultaneousVoiceDraw()
        session.begin(sentenceCount: 3, speak: true, beats: [0, 2])
        #expect(session.noteElapsed(4) == [0])
        #expect(session.noteElapsed(.nan) == [])
        #expect(session.noteAudioStart(generation: session.generation, index: 2, at: .infinity) == nil)
        #expect(session.noteAudioStart(generation: session.generation, index: -1, at: 0.2) == nil)
        #expect(session.noteAudioStart(generation: session.generation, index: 1, at: 0.4) == [])
        #expect(session.revealedMarks == [0])
        #expect(session.noteAudioStart(generation: session.generation, index: 2, at: 1.2) == [2])
        #expect(session.isComplete)
        #expect(SimultaneousVoiceDraw.marksVisible(at: 5, audioStarts: [0.2, nil, nil], speechArmed: true, beats: [0, 1, 2]) == [0])
        #expect(SimultaneousVoiceDraw.marksVisible(at: 1.4, audioStarts: [0, 1.2, 4], speechArmed: true, beats: [0, 1, 2]) == [0, 1])
    }

    @Test func aSilentTurnFollowsTheGapAndIgnoresAudioStarts() {
        var session = SimultaneousVoiceDraw()
        session.begin(sentenceCount: 3, speak: false, beats: [0, 2])
        #expect(session.noteAudioStart(generation: session.generation, index: 0, at: 0) == nil)
        #expect(session.audioStarts == [nil, nil, nil])
        #expect(session.noteElapsed(0) == [0])
        #expect(session.noteElapsed(SimultaneousVoiceDraw.gap - 0.05) == [])
        #expect(session.noteElapsed(SimultaneousVoiceDraw.gap + 0.05) == [2])
        #expect(session.isComplete)
        let silent = SimultaneousVoiceDraw.marksVisible(at: .infinity, audioStarts: [0, 0.2, 0.4], speechArmed: false, beats: [0, 1, 2])
        #expect(silent == [0])
        let jumped = SimultaneousVoiceDraw.marksVisible(at: SimultaneousVoiceDraw.gap * 3, audioStarts: [], speechArmed: false, beats: [0, 1, 2])
        #expect(jumped == [0, 1, 2])
    }

    @Test func anOutOfOrderAudioStartWaitsForTheMissingSentence() {
        var session = SimultaneousVoiceDraw()
        session.begin(sentenceCount: 3, speak: true, beats: [0, 1, 2])
        let generation = session.generation
        #expect(session.noteAudioStart(generation: generation, index: 2, at: 0.4) == [])
        #expect(session.revealedMarks.isEmpty)
        #expect(session.audioStarts[2] == 0.4)
        #expect(session.noteAudioStart(generation: generation, index: 0, at: 0.1) == [0])
        #expect(session.noteAudioStart(generation: generation, index: 1, at: 0.2) == [1, 2])
        #expect(session.revealedMarks == [0, 1, 2])
        #expect(session.paddedStarts(minimum: 5).count == 5)
        #expect(session.paddedStarts(minimum: 2).count == 3)
    }
}

import Foundation
import Testing
@testable import ZeusCore

@Suite struct SpeechPlaybackClockTests {
    private let climbs = SpeechWordMark(wordIndex: 2, start: 0.25, end: 0.5)
    private let arc = SpeechWordMark(wordIndex: 5, start: 1.5, end: 1.75)

    private func phrases() -> [SpeechPhraseMark] {
        [
            SpeechPhraseMark(id: "ground", duration: 2),
            SpeechPhraseMark(id: "jump", duration: 4, words: [climbs, arc]),
        ]
    }

    @Test func wordMarksAlignThePlayheadAndAdvanceStopsOnPhraseAndWordBoundaries() throws {
        var clock = try PlaybackClock(phrases: phrases(), generationId: "g1")
        #expect(clock.spans.map(\.startSample) == [0, 32_000])
        #expect(clock.spans.map(\.sampleCount) == [32_000, 64_000])
        #expect(clock.playhead.kind == .phraseStart)
        #expect(clock.playhead.phraseID == "ground")
        #expect(clock.playhead.wordIndex == nil)
        #expect(clock.playhead.presentationTime == 0)
        #expect(clock.playhead.sample == 0)
        #expect(clock.samplePlayhead == 0)

        let groundEnd = clock.advance()
        #expect(groundEnd.kind == .phraseEnd)
        #expect(groundEnd.phraseID == "ground")
        #expect(groundEnd.presentationTime == 2)
        #expect(groundEnd.sample == 32_000)
        #expect(clock.samplePlayhead == 32_000)

        let jumpStart = clock.advance()
        #expect(jumpStart.kind == .phraseStart)
        #expect(jumpStart.phraseID == "jump")
        #expect(jumpStart.presentationTime == 2)
        #expect(jumpStart.sample == 32_000)
        #expect(jumpStart.step == groundEnd.step + 1)

        let climbsHead = clock.advance()
        #expect(climbsHead.kind == .word)
        #expect(climbsHead.wordIndex == 2)
        #expect(climbsHead.presentationTime == 2 + climbs.start)
        #expect(climbsHead.sample == 36_000)
        #expect(clock.samplePlayhead == 36_000)

        let arcHead = clock.advance()
        #expect(arcHead.kind == .word)
        #expect(arcHead.wordIndex == 5)
        #expect(arcHead.presentationTime == 2 + arc.start)
        #expect(arcHead.sample == 56_000)

        let jumpEnd = clock.advance()
        #expect(jumpEnd.kind == .phraseEnd)
        #expect(jumpEnd.presentationTime == 6)
        #expect(jumpEnd.sample == 96_000)
        #expect(clock.advance() == jumpEnd)
        #expect(clock.samplePlayhead == 96_000)

        let between = clock.align(toMediaTime: 2.4)
        #expect(between.kind == .word)
        #expect(between.wordIndex == 2)
        #expect(between.presentationTime == 2 + climbs.start)
        #expect(between.presentationTime != 2.4)
        #expect(between.sample == 36_000)
        #expect(clock.samplePlayhead == 36_000)

        let onArc = clock.align(toMediaTime: 2 + arc.start)
        #expect(onArc.wordIndex == 5)
        #expect(onArc.presentationTime == 2 + arc.start)

        let shared = clock.align(toMediaTime: 2)
        #expect(shared.phraseID == "jump")
        #expect(shared.kind == .phraseStart)
        #expect(shared.presentationTime == 2)
        #expect(shared.step == jumpStart.step)

        let early = clock.align(toMediaTime: 0.1)
        #expect(early.phraseID == "ground")
        #expect(early.kind == .phraseStart)
        #expect(early.presentationTime == 0)
        #expect(early.wordIndex == nil)

        let past = clock.align(toMediaTime: 100)
        #expect(past == jumpEnd)
        #expect(clock.align(toMediaTime: .nan) == past)
        #expect(clock.align(toMediaTime: -1) == past)
        #expect(clock.align(toMediaTime: .infinity) == past)

        var led = try PlaybackClock(phrases: [
            SpeechPhraseMark(id: "line", duration: 1, words: [SpeechWordMark(wordIndex: 0, start: 0, end: 0.25)]),
        ], generationId: "g1")
        #expect(led.playhead.kind == .phraseStart)
        let opening = led.align(toMediaTime: 0)
        #expect(opening.kind == .word)
        #expect(opening.wordIndex == 0)
        #expect(opening.presentationTime == 0)
        #expect(opening.step == 1)
        #expect(led.samplePlayhead == 0)
    }

    @Test func aMediaTimeBetweenMarksStaysOnTheCallerWordAndAMissingWordIsNotEstimated() throws {
        var clock = try PlaybackClock(phrases: phrases(), generationId: "g1")
        let schedule = try CueScheduler.schedule([
            SpeechCueRequest(id: "ground-show", phraseID: "ground", anchor: .phraseStart),
            SpeechCueRequest(id: "jump-open", phraseID: "jump", anchor: .phraseStart),
            SpeechCueRequest(id: "jump-climbs", phraseID: "jump", anchor: .word(2)),
            SpeechCueRequest(id: "jump-arc", phraseID: "jump", anchor: .word(5)),
            SpeechCueRequest(id: "jump-missing", phraseID: "jump", anchor: .word(9)),
            SpeechCueRequest(id: "jump-done", phraseID: "jump", anchor: .phraseEnd),
        ], on: clock)
        #expect(schedule.map(\.cueID) == ["ground-show", "jump-open", "jump-climbs", "jump-arc", "jump-done"])
        #expect(schedule.allSatisfy { $0.cueID != "jump-missing" })
        let arcOnset = try #require(schedule.first { $0.cueID == "jump-arc" })
        #expect(arcOnset.presentationTime == 2 + arc.start)
        #expect(arcOnset.sample == 56_000)
        #expect(arcOnset.kind == .word)
        let jumpOpen = try #require(schedule.first { $0.cueID == "jump-open" })
        let groundEnd = clock.advance()
        #expect(groundEnd.presentationTime == jumpOpen.presentationTime)
        #expect(CueScheduler.admitted(schedule, at: groundEnd).map(\.cueID) == ["ground-show"])
        let atJump = clock.advance()
        #expect(CueScheduler.admitted(schedule, at: atJump).map(\.cueID) == ["ground-show", "jump-open"])
        let between = clock.align(toMediaTime: 3)
        #expect(between.wordIndex == 2)
        #expect(between.presentationTime == 2 + climbs.start)
        #expect(CueScheduler.admitted(schedule, at: between).map(\.cueID) == ["ground-show", "jump-open", "jump-climbs"])
        let onArc = clock.align(toMediaTime: arcOnset.presentationTime)
        #expect(CueScheduler.admitted(schedule, at: onArc).map(\.cueID).contains("jump-arc"))
        #expect(!CueScheduler.admitted(schedule, at: onArc).map(\.cueID).contains("jump-done"))
        let done = clock.align(toMediaTime: 6)
        #expect(CueScheduler.admitted(schedule, at: done).map(\.cueID) == ["ground-show", "jump-open", "jump-climbs", "jump-arc", "jump-done"])

        var paused = clock
        paused.pause()
        let frozen = paused.playhead
        #expect(paused.advance() == frozen)
        #expect(paused.align(toMediaTime: 0) == frozen)
        #expect(paused.samplePlayhead == frozen.sample)
        paused.resume()
        paused.cancel()
        paused.resume()
        #expect(paused.cancelled)
        #expect(paused.advance() == paused.playhead)
        #expect(paused.align(toMediaTime: 0) == paused.playhead)

        #expect(throws: VoiceVisualFailure.missingField("phrase")) {
            try PlaybackClock(phrases: [], generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.conflictingDuplicate) {
            try PlaybackClock(phrases: [
                SpeechPhraseMark(id: "ground", duration: 1),
                SpeechPhraseMark(id: "ground", duration: 1),
            ], generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.outOfRange("duration")) {
            try PlaybackClock(phrases: [SpeechPhraseMark(id: "ground", duration: 0)], generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.nonfinite) {
            try PlaybackClock(phrases: [SpeechPhraseMark(id: "ground", duration: .nan)], generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.outOfRange("duration")) {
            try PlaybackClock(phrases: [SpeechPhraseMark(id: "ground", duration: 301)], generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.outOfRange("sampleCount")) {
            try PlaybackClock(phrases: [SpeechPhraseMark(id: "ground", duration: 1e-9)], generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.nonfinite) {
            try PlaybackClock(phrases: [SpeechPhraseMark(id: "jump", duration: 2, words: [
                SpeechWordMark(wordIndex: 0, start: .nan, end: 1),
            ])], generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.outOfRange("word")) {
            try PlaybackClock(phrases: [SpeechPhraseMark(id: "jump", duration: 2, words: [
                SpeechWordMark(wordIndex: 0, start: 0.5, end: 0.25),
            ])], generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.outOfRange("word")) {
            try PlaybackClock(phrases: [SpeechPhraseMark(id: "jump", duration: 1, words: [
                SpeechWordMark(wordIndex: 0, start: 0.2, end: 1.1),
            ])], generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.outOfRange("word")) {
            try PlaybackClock(phrases: [SpeechPhraseMark(id: "jump", duration: 2, words: [
                SpeechWordMark(wordIndex: 0, start: 0, end: 0.5),
                SpeechWordMark(wordIndex: 1, start: 0.4, end: 0.8),
            ])], generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.conflictingDuplicate) {
            try PlaybackClock(phrases: [SpeechPhraseMark(id: "jump", duration: 2, words: [
                SpeechWordMark(wordIndex: 1, start: 0, end: 0.2),
                SpeechWordMark(wordIndex: 1, start: 0.2, end: 0.4),
            ])], generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.outOfRange("sampleRate")) {
            try PlaybackClock(phrases: phrases(), sampleRate: 1_000, generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.missingField("generationId")) {
            try PlaybackClock(phrases: phrases(), generationId: "")
        }
        #expect(throws: VoiceVisualFailure.missingField("cue")) {
            try CueScheduler.schedule([
                SpeechCueRequest(id: "", phraseID: "ground", anchor: .phraseStart),
            ], on: clock)
        }
        #expect(throws: VoiceVisualFailure.conflictingDuplicate) {
            try CueScheduler.schedule([
                SpeechCueRequest(id: "same", phraseID: "ground", anchor: .phraseStart),
                SpeechCueRequest(id: "same", phraseID: "jump", anchor: .phraseEnd),
            ], on: clock)
        }
        #expect(throws: VoiceVisualFailure.missingField("phrase")) {
            try CueScheduler.schedule([
                SpeechCueRequest(id: "other", phraseID: "missing", anchor: .word(0)),
            ], on: clock)
        }
    }
}

import Foundation
import Testing
@testable import ZeusCore

@Suite struct ExplainClockScheduleTests {
    @Test func aLeverExplainSchedulesCuesAndMarksFromPhraseAudio() throws {
        let utterance = "explain how a lever lifts a load"
        let turn = try #require(VoiceVisualExplainRouter.plan(utterance: utterance))
        let audio = phraseAudio(turn.phrases, counts: [16_000, 4_000, 12_000])
        let scheduled = try opened(VoiceVisualExplainRouter.scheduleOnClock(utterance: utterance, audio: audio))
        let direct = try CueScheduler.schedule(turn: turn, audio: audio, generationId: turn.events[0].generationId)
        #expect(scheduled.cues.map(\.onsetMs) == direct.cues.map(\.onsetMs))
        #expect(scheduled.marks.map(\.onsetMs) == direct.marks.map(\.onsetMs))
        #expect(PlaybackClock.liveProviderRan == false)
        #expect(PlaybackClock.source == "sample-playhead")
        #expect(PlaybackClock.note.contains("not run"))
        #expect(scheduled.cues.allSatisfy { $0.alignment == .phrase })
        #expect(onset(scheduled, phraseId: "subject") == 0)
        #expect(onset(scheduled, phraseId: "relation") == 1_000)
        #expect(onset(scheduled, phraseId: "question") == 1_250)
        #expect(scheduled.cues.contains { $0.phraseId == "relation" && $0.event.cue?.atMs == 1_000 })
        #expect(!scheduled.cues.contains { $0.event.cue?.atMs == 500 })
        #expect(scheduled.marks.contains { $0.phraseId == "subject" && $0.onsetMs == 0 })
        #expect(scheduled.marks.contains { $0.phraseId == "relation" && $0.onsetMs == 1_000 })
        #expect(scheduled.marks.contains { $0.phraseId == "question" && $0.onsetMs == 1_250 })
        let early = try CueScheduler.projectedScene(scheduled)
        #expect(early.objects["subject-ring"] != nil)
        #expect(early.objects["subject-label"] != nil)
        #expect(early.objects["relation-arrow"] == nil)
        #expect(early.objects["question-card"] == nil)
        #expect(try CueScheduler.dueSentences(scheduled) == [0])
        var playing = scheduled
        playing.clock.advance(samples: 16_000)
        let mid = try CueScheduler.projectedScene(playing)
        #expect(mid.objects["relation-arrow"] != nil)
        #expect(mid.objects["relation-ink"] != nil)
        #expect(mid.objects["question-card"] == nil)
        #expect(try CueScheduler.dueSentences(playing) == [0, 1])
        playing.clock.advance(samples: 4_000)
        let done = try CueScheduler.projectedScene(playing)
        #expect(done.objects["question-card"] != nil)
        #expect(try CueScheduler.dueSentences(playing) == [0, 1, 2])
        let names = objectIDs(done)
        #expect(!names.contains(VoiceVisualRoadsterFixture.thrustId))
        #expect(!names.contains("ramp-jump"))
        #expect(turn.phrases[0].text.contains("lever"))
        #expect(!turn.phrases[0].text.contains("Roadster"))
        #expect(try VoiceVisualExplainRouter.scheduleOnClock(utterance: "point at the password", audio: audio) == nil)
    }

    @Test func pauseBufferingSeekAndCancelHoldLaterExplainMarks() throws {
        var scheduled = try lever()
        scheduled.clock.setBuffering(true)
        scheduled.clock.advance(samples: 20_000)
        #expect(try CueScheduler.dueSentences(scheduled) == [0])
        try scheduled.clock.seek(to: 0)
        #expect(scheduled.clock.playheadMs == 0)
        scheduled.clock.setBuffering(false)
        scheduled.clock.advance(samples: 16_000)
        #expect(try CueScheduler.dueSentences(scheduled) == [0, 1])
        scheduled.clock.pause()
        scheduled.clock.advance(samples: 20_000)
        #expect(scheduled.clock.playheadMs == 1_000)
        #expect(try CueScheduler.projectedScene(scheduled).objects["question-card"] == nil)
        scheduled.clock.resume()
        scheduled.clock.advance(samples: 4_000)
        #expect(try CueScheduler.projectedScene(scheduled).objects["question-card"] != nil)
        var again = try lever()
        again.clock.advance(samples: 16_000)
        again.clock.cancel()
        again.clock.resume()
        again.clock.advance(samples: 20_000)
        #expect(again.clock.cancelled)
        #expect(again.clock.playheadMs == 1_000)
        #expect(try CueScheduler.projectedScene(again).objects["relation-arrow"] != nil)
        #expect(try CueScheduler.projectedScene(again).objects["question-card"] == nil)
        var rated = try lever()
        let relationOnset = onset(rated, phraseId: "relation")
        try rated.clock.setRate(2)
        rated.clock.advance(samples: 8_000)
        #expect(rated.clock.playheadMs == 1_000)
        #expect(onset(rated, phraseId: "relation") == relationOnset)
        #expect(try CueScheduler.dueSentences(rated) == [0, 1])
        rated.clock.advance(samples: 8_000)
        try rated.clock.seek(to: 0)
        #expect(rated.clock.playheadMs == 0)
        #expect(try CueScheduler.projectedScene(rated).objects["relation-arrow"] == nil)
    }

    @Test func theRoadsterFixtureIsOnlyAnExampleOnTheSameClock() throws {
        let events = try VoiceVisualRoadsterFixture.events().map { event -> VoiceVisualEvent in
            guard var cue = event.cue else { return event }
            cue.atMs = 50_000
            var copy = event
            copy.payload = .cue(cue)
            return copy
        }
        let phrases = VoiceVisualRoadsterFixture.phrases.map { VoiceVisualSpokenPhrase(id: $0.id, text: $0.text) }
        let audio = VoiceVisualRoadsterFixture.phrases.map { PlaybackPhraseAudio(phraseId: $0.id, sampleCount: $0.sampleCount) }
        let thrust = TalkDraw.Mark(shape: .arrow(from: .init(x: 10, y: 20), to: .init(x: 10, y: 4)), at: 5)
        let scheduled = try CueScheduler.schedule(phrases: phrases, events: events, marks: [thrust], audio: audio, generationId: "g1")
        #expect(onset(scheduled, phraseId: "ramp-jump") == 1_000)
        #expect(onset(scheduled, phraseId: "hover") == 1_500)
        #expect(onset(scheduled, phraseId: "thrust") == 2_500)
        #expect(onset(scheduled, phraseId: "ramp-jump") < onset(scheduled, phraseId: "hover"))
        #expect(onset(scheduled, phraseId: "hover") < onset(scheduled, phraseId: "thrust"))
        #expect(scheduled.cues.allSatisfy { $0.event.cue?.atMs != 50_000 })
        #expect(scheduled.marks.first?.onsetMs == 2_500)
        #expect(scheduled.marks.first?.phraseId == "thrust")
        var playing = scheduled
        playing.clock.advance(samples: 24_000)
        let shown = try CueScheduler.projectedScene(playing)
        #expect(shown.objects["ramp-jump"] != nil)
        #expect(shown.objects["hover-card"] != nil)
        #expect(shown.objects[VoiceVisualRoadsterFixture.thrustId] == nil)
        playing.clock.advance(samples: 16_000)
        #expect(try CueScheduler.projectedScene(playing).objects[VoiceVisualRoadsterFixture.thrustId] != nil)
        let lever = try lever()
        let leverIDs = Set(lever.cues.flatMap { cue in
            cue.event.cue?.ops.compactMap { op -> String? in
                if case .upsert(let object) = op { return object.id }
                return nil
            } ?? []
        })
        #expect(!leverIDs.contains(VoiceVisualRoadsterFixture.thrustId))
        #expect(!leverIDs.contains("ramp-jump"))
    }

    @Test func missingPhraseAudioIsRefusedAndStaticFallbackStaysAtZero() throws {
        let turn = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how a lever lifts a load"))
        let audio = phraseAudio(turn.phrases, counts: [16_000, 4_000, 12_000])
        #expect(throws: VoiceVisualFailure.missingField("phrase")) {
            try VoiceVisualExplainRouter.scheduleOnClock(utterance: "explain how a lever lifts a load", audio: [])
        }
        #expect(throws: VoiceVisualFailure.missingField("phrase")) {
            try VoiceVisualExplainRouter.scheduleOnClock(utterance: "explain how a lever lifts a load", audio: [audio[0]])
        }
        #expect(throws: VoiceVisualFailure.outOfRange("sampleCount")) {
            try VoiceVisualExplainRouter.scheduleOnClock(
                utterance: "explain how a lever lifts a load",
                audio: phraseAudio(turn.phrases, counts: [16_000, 0, 12_000]))
        }
        let arrow = try #require(turn.events.first { event in
            event.cue?.ops.contains { op in
                if case .upsert(let object) = op { return object.kind == .arrow }
                return false
            } ?? false
        })
        #expect(throws: VoiceVisualFailure.outOfRange("wordMark")) {
            try CueScheduler.schedule(turn: turn, audio: audio, wordMarks: [arrow.sequence: 4_000], generationId: "local")
        }
        #expect(throws: VoiceVisualFailure.missingField("wordMark")) {
            try CueScheduler.schedule(turn: turn, audio: audio, wordMarks: [99: 10], generationId: "local")
        }
        #expect(throws: VoiceVisualFailure.staleGeneration) {
            try CueScheduler.schedule(turn: turn, audio: audio, generationId: "other")
        }
        #expect(throws: VoiceVisualFailure.outOfRange("mark")) {
            try CueScheduler.schedule(phrases: turn.phrases, events: turn.events,
                                     marks: [TalkDraw.Mark(shape: .card(origin: .init(x: 1, y: 1), text: "Late"), at: 7)],
                                     audio: audio, generationId: "local")
        }
        let worded = try CueScheduler.schedule(turn: turn, audio: audio, wordMarks: [arrow.sequence: 2_000], generationId: "local")
        #expect(worded.cues.first { $0.sequence == arrow.sequence }?.alignment == .word)
        #expect(worded.cues.first { $0.sequence == arrow.sequence }?.onsetMs == 1_125)
        #expect(worded.cues.first { $0.phraseId == "relation" && $0.sequence != arrow.sequence }?.onsetMs == 1_000)
        #expect(worded.marks.first { $0.phraseId == "relation" }?.onsetMs == 1_000)
        var held = worded
        held.clock.advance(samples: 16_000)
        #expect(try CueScheduler.projectedScene(held).objects["relation-ink"] != nil)
        #expect(try CueScheduler.projectedScene(held).objects["relation-arrow"] == nil)
        let still = try CueScheduler.schedule(turn: turn, audio: [], wordMarks: [arrow.sequence: 99_999],
                                             staticFallback: true, generationId: "local")
        #expect(still.cues.allSatisfy { $0.onsetMs == 0 && $0.alignment == .staticFallback })
        #expect(still.marks.allSatisfy { $0.onsetMs == 0 && $0.alignment == .staticFallback })
        #expect(try CueScheduler.projectedScene(still).objects["question-card"] != nil)
        #expect(try CueScheduler.dueSentences(still) == [0, 1, 2])
        #expect(CueScheduler.playingSentence(still) == nil)
    }

    @Test func laterMarksStayOnThePlayingSentence() throws {
        var scheduled = try lever()
        #expect(CueScheduler.playingSentence(scheduled) == 0)
        let subjectMarks = scheduled.marks.filter { $0.phraseId == "subject" }
        #expect(subjectMarks.count >= 2)
        #expect(subjectMarks.allSatisfy { $0.mark.at == 0 })
        #expect(try CueScheduler.dueMarks(scheduled).allSatisfy { $0.phraseId == "subject" })
        let visibleNow = ExplainSentenceGate.visible(scheduled.marks.map(\.mark), playing: 0)
        #expect(visibleNow.allSatisfy { $0.at == 0 })
        #expect(ExplainSentenceGate.visible(scheduled.marks.map(\.mark), playing: -1).isEmpty)

        if let index = scheduled.marks.firstIndex(where: { $0.phraseId == "question" }) {
            scheduled.marks[index].onsetMs = 0
        }
        if let index = scheduled.cues.firstIndex(where: { $0.phraseId == "relation" }) {
            scheduled.cues[index].onsetMs = 0
        }
        scheduled.clock.advance(samples: 15_999)
        #expect(CueScheduler.playingSentence(scheduled) == 0)
        #expect(try CueScheduler.dueSentences(scheduled) == [0])
        #expect(try CueScheduler.dueMarks(scheduled).allSatisfy { $0.mark.at == 0 && $0.phraseId == "subject" })
        let early = try CueScheduler.projectedScene(scheduled)
        #expect(early.objects["subject-ring"] != nil)
        #expect(early.objects["subject-label"] != nil)
        #expect(early.objects["relation-arrow"] == nil)
        #expect(early.objects["relation-ink"] == nil)
        #expect(early.objects["question-card"] == nil)

        scheduled.clock.advance(samples: 1)
        #expect(CueScheduler.playingSentence(scheduled) == 1)
        let duringRelation = try CueScheduler.dueMarks(scheduled)
        #expect(duringRelation.contains { $0.phraseId == "subject" })
        #expect(duringRelation.contains { $0.phraseId == "relation" })
        #expect(!duringRelation.contains { $0.phraseId == "question" })
        #expect(try CueScheduler.projectedScene(scheduled).objects["question-card"] == nil)
        let stillSubject = duringRelation.filter { $0.phraseId == "subject" }
        #expect(stillSubject.count == subjectMarks.count)
        #expect(stillSubject.allSatisfy { $0.mark.at == 0 })
    }

    private func lever() throws -> ExplainClockSchedule {
        let utterance = "explain how a lever lifts a load"
        let turn = try #require(VoiceVisualExplainRouter.plan(utterance: utterance))
        return try opened(VoiceVisualExplainRouter.scheduleOnClock(
            utterance: utterance, audio: phraseAudio(turn.phrases, counts: [16_000, 4_000, 12_000])))
    }

    private func opened(_ schedule: ExplainClockSchedule?) throws -> ExplainClockSchedule {
        guard let schedule else { throw VoiceVisualFailure.missingField("schedule") }
        return schedule
    }

    private func phraseAudio(_ phrases: [VoiceVisualSpokenPhrase], counts: [Int]) -> [PlaybackPhraseAudio] {
        zip(phrases, counts).map { PlaybackPhraseAudio(phraseId: $0.id, sampleCount: $1) }
    }

    private func onset(_ schedule: ExplainClockSchedule, phraseId: String) -> Int {
        schedule.cues.first { $0.phraseId == phraseId }?.onsetMs ?? -1
    }

    private func objectIDs(_ scene: VoiceVisualScene) -> Set<String> {
        Set(scene.objects.keys)
    }
}

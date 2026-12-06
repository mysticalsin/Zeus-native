import Testing
@testable import ZeusCore

struct TTSCardPlayheadTests {
    private func music(marks: [TTSCardSuppliedMark], audible: Int? = 16_000) throws -> (MusicCardDraw, TTSCardPlayhead) {
        let plan = MusicCardDraw.plan(see: "On", face: "Art", hear: "Quiet")
        let line = MusicCardAsk.line(see: "On", face: "Art", hear: "Quiet")
        let sync = try TTSCardPlayhead(
            kind: .music, spoken: line, indexes: plan.schedule.indexes,
            marks: marks, audibleSamples: audible)
        return (plan, sync)
    }

    @Test func alignmentRevealsTheMusicCardAheadOfSampleCounts() throws {
        let chosen = TTSCardPlayhead.choose(
            alignment: [.init(beat: 1, sample: 4_000, source: .sampleCount)],
            sampleCounts: [.init(beat: 1, sample: 12_000, source: .alignment)],
            boundaries: [.init(beat: 1, sample: 1_000, source: .boundaryCallback)])
        #expect(chosen == [.init(beat: 1, sample: 4_000, source: .alignment)])
        let (plan, sync) = try music(marks: chosen + [
            .init(beat: 2, sample: 8_000, source: .alignment),
            .init(beat: 3, sample: 12_000, source: .alignment),
        ])
        var running = sync
        #expect(running.revealedBeats() == [0])
        #expect(plan.playheadCaption(on: running) == "Music")
        running.advance(samples: 4_000)
        #expect(running.playhead == 4_000)
        #expect(running.revealedBeats() == [0, 1])
        #expect(plan.playheadCaption(on: running) == "See: On")
        let wall = plan.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001)
        #expect(wall == "Hear: Quiet")
        #expect(plan.playheadCaption(on: running) != wall)
    }

    @Test func sampleCountsRevealWhenTheProviderHasNoAlignment() throws {
        let chosen = TTSCardPlayhead.choose(
            alignment: [],
            sampleCounts: [.init(beat: 1, sample: 3_200, source: .boundaryCallback)],
            boundaries: [.init(beat: 1, sample: 100, source: .alignment)])
        #expect(chosen == [.init(beat: 1, sample: 3_200, source: .sampleCount)])
        var sync = try TTSCardPlayhead(
            kind: .voice,
            spoken: VoiceChoiceAsk.line(word: "Local Kokoro"),
            indexes: VoiceChoiceDraw.plan(word: "Local Kokoro").schedule.indexes,
            marks: chosen,
            audibleSamples: 8_000)
        let plan = VoiceChoiceDraw.plan(word: "Local Kokoro")
        sync.advance(samples: 3_199)
        #expect(plan.playheadCaption(on: sync) == "Voice")
        sync.advance(samples: 1)
        #expect(sync.playhead == 3_200)
        #expect(plan.playheadCaption(on: sync) == "Local Kokoro")
        #expect(sync.mark(for: 1)?.source == .sampleCount)
    }

    @Test func aBestEffortBoundaryIsLabeledAndDoesNotPretendToBeAlignment() throws {
        let chosen = TTSCardPlayhead.choose(alignment: [], sampleCounts: [], boundaries: [
            .init(beat: 1, sample: 2_000, source: .alignment),
        ])
        #expect(chosen.first?.source == .boundaryCallback)
        var sync = try TTSCardPlayhead(
            kind: .voice, spoken: "Voice cues play Listening.",
            indexes: [0, 1], marks: chosen, audibleSamples: nil)
        #expect(sync.authority == .boundaryCallback)
        sync.advance(samples: 2_000)
        #expect(sync.playhead == 0)
        let applied = sync.apply(TTSCardBoundary(beat: 1, sample: 2_000, source: .boundaryCallback, epoch: sync.epoch))
        #expect(applied)
        #expect(sync.playhead == 2_000)
        #expect(sync.mark(for: 1)?.source == .boundaryCallback)
        #expect(sync.revealedBeats() == [0, 1])
    }

    @Test func missingTimingUsesAStaticFallbackAndDoesNotMoveThePlayhead() throws {
        var sync = try TTSCardPlayhead(
            kind: .music,
            spoken: MusicCardAsk.line(see: "Off", face: "Hidden", hear: "Hidden"),
            indexes: [0, 1], marks: [], audibleSamples: nil)
        #expect(sync.authority == .staticFallback)
        let before = sync.playhead
        sync.advance(samples: 16_000)
        #expect(sync.playhead == before)
        #expect(sync.revealedBeats() == [0])
        #expect(sync.apply(TTSCardBoundary(beat: 1, sample: 10, source: .staticFallback, epoch: sync.epoch)) == false)
        #expect(sync.playhead == 0)
        #expect(sync.revealedBeats() == [0])
    }

    @Test func aMissingBeatIsNotGivenATimeBetweenItsNeighbors() throws {
        let marks = TTSCardPlayhead.choose(alignment: [
            .init(beat: 1, sample: 2_000, source: .alignment),
            .init(beat: 3, sample: 8_000, source: .alignment),
        ], sampleCounts: [], boundaries: [])
        var sync = try TTSCardPlayhead(
            kind: .music, spoken: "The music card is art, and nothing is playing.",
            indexes: [0, 1, 2, 3], marks: marks, audibleSamples: 12_000)
        #expect(sync.mark(for: 2) == nil)
        sync.advance(samples: 12_000)
        #expect(sync.revealedBeats() == [0, 1, 3])
        #expect(!sync.revealedBeats().contains(2))
    }

    @Test func pauseRejectsABoundaryAndKeepsThePlayhead() throws {
        var sync = try music(marks: [.init(beat: 1, sample: 4_000, source: .alignment)]).1
        sync.advance(samples: 1_000)
        sync.pause()
        let held = sync.playhead
        #expect(sync.apply(TTSCardBoundary(beat: 1, sample: 4_000, source: .alignment, epoch: sync.epoch)) == false)
        sync.advance(samples: 8_000)
        #expect(sync.playhead == held)
        #expect(sync.revealedBeats() == [0])
    }

    @Test func seekDropsCardsAfterThePlayheadAndRejectsAStaleBoundary() throws {
        var sync = try music(marks: [
            .init(beat: 1, sample: 2_000, source: .sampleCount),
            .init(beat: 2, sample: 6_000, source: .sampleCount),
        ]).1
        sync.advance(samples: 6_000)
        #expect(sync.revealedBeats() == [0, 1, 2])
        let moved = sync.seek(to: 2_000)
        #expect(moved)
        #expect(sync.revealedBeats() == [0, 1])
        let epoch = sync.epoch
        sync.cancel()
        #expect(sync.apply(TTSCardBoundary(beat: 3, sample: 7_000, source: .alignment, epoch: epoch)) == false)
        #expect(sync.playhead == 2_000)
        #expect(sync.revealedBeats() == [0, 1])
    }

    @Test func rateChangeDoesNotMoveThePlayheadOrCueTimes() throws {
        var sync = try music(marks: [.init(beat: 1, sample: 8_000, source: .alignment)]).1
        let doubled = sync.setRate(2)
        #expect(doubled)
        sync.advance(samples: 4_000)
        #expect(sync.playhead == 8_000)
        #expect(sync.mark(for: 1)?.startSample == 8_000)
        #expect(sync.revealedBeats() == [0, 1])
        let rejected = sync.setRate(0)
        #expect(rejected == false)
        #expect(sync.rate == 2)
        #expect(sync.mark(for: 1)?.startSample == 8_000)
    }

    @Test func aBoundaryPastAudibleAudioDoesNotRevealTheCard() throws {
        var sync = try music(marks: [.init(beat: 1, sample: 4_000, source: .sampleCount)], audible: 6_000).1
        #expect(sync.apply(TTSCardBoundary(beat: 2, sample: 9_000, source: .alignment, epoch: sync.epoch)) == false)
        #expect(sync.playhead == 0)
        #expect(sync.mark(for: 2) == nil)
        #expect(sync.revealedBeats() == [0])
        sync.advance(samples: 20_000)
        #expect(sync.playhead == 6_000)
        #expect(sync.revealedBeats() == [0, 1])
    }

    @Test func bargeInDropsAnUnstartedVoiceCardAndKeepsTheOneAlreadyHeard() throws {
        let plan = VoiceChoiceDraw.plan(word: "ElevenLabs")
        var sync = try TTSCardPlayhead(
            kind: .voice,
            spoken: VoiceChoiceAsk.line(word: "ElevenLabs"),
            indexes: plan.schedule.indexes,
            marks: [.init(beat: 1, sample: 5_000, source: .alignment)],
            audibleSamples: 10_000)
        sync.advance(samples: 5_000)
        #expect(plan.playheadCaption(on: sync) == "ElevenLabs")
        let epoch = sync.epoch
        sync.bargeIn()
        #expect(sync.cancelled)
        #expect(plan.playheadCaption(on: sync) == "ElevenLabs")
        #expect(sync.apply(TTSCardBoundary(beat: 1, sample: 9_000, source: .alignment, epoch: epoch)) == false)
        var waiting = try TTSCardPlayhead(
            kind: .voice, spoken: "Zeus speaks with ElevenLabs.",
            indexes: [0, 1],
            marks: [.init(beat: 1, sample: 5_000, source: .alignment)],
            audibleSamples: 10_000)
        waiting.advance(samples: 1_000)
        waiting.bargeIn()
        #expect(waiting.revealedBeats() == [0])
        #expect(waiting.mark(for: 1) != nil)
    }

    @Test func aConflictingMarkAndAReversedSampleAreRefused() throws {
        #expect(throws: TTSCardPlayheadError.conflict) {
            try TTSCardPlayhead(
                kind: .music, spoken: "The music card is art, and nothing is playing.",
                indexes: [0, 1],
                marks: [
                    .init(beat: 1, sample: 100, source: .alignment),
                    .init(beat: 1, sample: 200, source: .alignment),
                ],
                audibleSamples: 1_000)
        }
        #expect(throws: TTSCardPlayheadError.outOfRange("order")) {
            try TTSCardPlayhead(
                kind: .voice, spoken: "Zeus speaks with the automatic voice.",
                indexes: [0, 1, 2],
                marks: [
                    .init(beat: 1, sample: 4_000, source: .sampleCount),
                    .init(beat: 2, sample: 1_000, source: .sampleCount),
                ],
                audibleSamples: 8_000)
        }
    }
}

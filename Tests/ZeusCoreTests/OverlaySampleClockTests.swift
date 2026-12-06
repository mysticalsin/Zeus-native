import Foundation
import Testing
@testable import ZeusCore

@Suite struct OverlaySampleClockTests {
    private let rate = 16_000
    private let audible = 80_000

    private func seed(reduceMotion: Bool = false) throws -> ExplainOverlaySync {
        let plan = try #require(ExplainSceneBuilder.plan(for: "Explain how a seed becomes a tree"))
        return try ExplainOverlaySync(plan: plan, sampleRate: rate, reduceMotion: reduceMotion)
    }

    @Test func providerWordMarksAdmitEachStepOnThatSample() throws {
        var sync = try seed()
        #expect(try sync.scene().objects["step-1"] == nil)
        #expect(ExplainOverlaySync.liveSpeechNote.contains("not a heard"))

        let first = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 8_000, audibleSamples: audible)
        #expect(first.accepted)
        #expect(first.reason == .providerAlignment)
        #expect(sync.clock.playheadSamples == 8_000)
        #expect(sync.clock.sample.presentationTime == 0.5)
        #expect(sync.clock.alignmentWins)
        #expect(sync.clock.source == .providerAlignment)
        #expect(sync.clock.label == "provider-alignment")
        var scene = try sync.scene()
        #expect(scene.objects["step-1"]?.text == "seed")
        #expect(scene.objects["step-2"] == nil)
        let entry = try #require(sync.schedule().first { $0.cueID == "step-1-show" })
        #expect(entry.alignment == .word)
        #expect(entry.onset == 0.5)

        sync.stageWord(beatID: "path", wordIndex: 5, sampleIndex: 16_000)
        let heard = sync.applyHeard(samples: 16_000)
        #expect(heard.accepted == false)
        #expect(sync.clock.playheadSamples == 8_000)
        #expect(try sync.scene().objects["step-2"] == nil)

        let second = sync.applyWord(beatID: "path", wordIndex: 5, sampleIndex: 16_000, audibleSamples: audible)
        #expect(second.accepted)
        scene = try sync.scene()
        #expect(scene.objects["step-2"]?.text == "becomes")
        #expect(scene.objects["step-3"] == nil)

        _ = sync.applyWord(beatID: "path", wordIndex: 7, sampleIndex: 24_000, audibleSamples: audible)
        #expect(try sync.scene().objects["step-3"]?.text == "tree")
    }

    @Test func aTideScriptReplacesTheSeedScriptOnTheSameClock() throws {
        var sync = try seed()
        _ = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 8_000, audibleSamples: audible)
        #expect(try sync.scene().objects["step-1"]?.text == "seed")

        let tide = try #require(ExplainSceneBuilder.plan(for: "What is a tide"))
        sync.replace(plan: tide, generation: 2)
        #expect(sync.clock.generation == 2)
        #expect(sync.clock.playheadSamples == 0)
        #expect(try sync.scene().objects["step-1"] == nil)

        _ = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 4_000, audibleSamples: audible)
        let scene = try sync.scene()
        #expect(scene.objects["step-1"]?.text == "tide")
        #expect(scene.objects.values.contains { $0.text == "seed" } == false)
    }

    @Test func theRoadsterArrowIsOnlyAnExampleOnThatClock() throws {
        var sync = try ExplainOverlaySync(plan: RoadsterFixture.plan, sampleRate: rate)
        let index = RoadsterFixture.tokenIndex(RoadsterFixture.thrustSpeech, "upward")
        _ = sync.applyHeard(samples: 48_000)
        #expect(try sync.scene().objects["thrust"] == nil)
        let word = sync.applyWord(beatID: "thrust", wordIndex: index, sampleIndex: 48_000, audibleSamples: audible)
        #expect(word.reason == .providerAlignment)
        #expect(sync.clock.sample.presentationTime == 3)
        #expect(RoadsterFixture.upwardMark.start != 3)
        let scene = try sync.scene()
        #expect(scene.objects["thrust"] != nil)
        #expect(scene.objects["thrust-label"] != nil)
    }

    @Test func sampleCountsRevealAStagedMarkWhenNoBoundaryHasFired() throws {
        var sync = try seed()
        sync.stageWord(beatID: "path", wordIndex: 3, sampleIndex: 8_000)
        #expect(sync.clock.alignmentWins == false)
        _ = sync.applyHeard(samples: 7_999)
        #expect(sync.clock.playheadSamples == 7_999)
        #expect(try sync.scene().objects["step-1"] == nil)
        let heard = sync.applyHeard(samples: 8_000)
        #expect(heard.reason == .sampleCount)
        #expect(sync.clock.source == .sampleCount)
        #expect(try sync.scene().objects["step-1"]?.text == "seed")
    }

    @Test func aProviderBoundaryBeatsAnEarlierSampleCount() throws {
        var sync = try seed()
        _ = sync.applyHeard(samples: 4_000)
        let word = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 8_000, audibleSamples: audible)
        #expect(word.accepted)
        #expect(sync.clock.playheadSamples == 8_000)
        let later = sync.applyHeard(samples: 4_000)
        #expect(later.accepted == false)
        #expect(later.reason == .ignored)
        #expect(sync.clock.playheadSamples == 8_000)
        #expect(sync.clock.alignmentWins)
    }

    @Test func aBestEffortBoundaryIsLabeledAndDoesNotClaimAlignment() throws {
        var sync = try seed()
        let effort = sync.applyBestEffort(beatID: "subject", sampleIndex: 8_000, audibleSamples: audible)
        #expect(effort.reason == .bestEffortBoundary)
        #expect(sync.clock.source == .boundaryCallback)
        #expect(sync.clock.label == OverlaySampleClock.bestEffortLabel)
        #expect(sync.clock.alignmentWins == false)
        #expect(try sync.scene().objects["subject-card"] != nil)

        let counted = sync.applyHeard(samples: 4_000)
        #expect(counted.reason == .sampleCount)
        #expect(sync.clock.playheadSamples == 4_000)
        #expect(sync.clock.alignmentWins == false)

        let word = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 16_000, audibleSamples: audible)
        #expect(word.reason == .providerAlignment)
        #expect(sync.clock.label == "provider-alignment")
        #expect(sync.clock.alignmentWins)
    }

    @Test func staticFallbackShowsTheDrawingWithoutMovingThePlayhead() throws {
        var sync = try seed()
        let decision = sync.useStaticFallback()
        #expect(decision.reason == .staticFallback)
        #expect(sync.clock.playheadSamples == 0)
        #expect(sync.clock.sample.presentationTime == 0)
        #expect(sync.clock.source == .staticFallback)
        #expect(sync.schedule().allSatisfy { $0.alignment == .staticFallback && $0.onset == 0 })
        let scene = try sync.scene()
        #expect(scene.objects["subject-card"] != nil)
        #expect(scene.objects["step-1"] != nil)
    }

    @Test func aMissingWordMarkDoesNotInventASample() throws {
        var sync = try seed()
        _ = sync.applyPhrase(beatID: "path", sampleIndex: 0, audibleSamples: audible)
        let before = sync.clock.playheadSamples
        let decision = sync.missingWord(beatID: "path", wordIndex: 3)
        #expect(decision.reason == .missingWord)
        #expect(sync.clock.playheadSamples == before)
        let entry = try #require(sync.schedule().first { $0.cueID == "step-1-show" })
        #expect(entry.alignment == .phrase)
        #expect(entry.onset == 0)
        #expect(sync.schedule().contains { $0.cueID == "step-1-show" && $0.alignment == .word } == false)
        let real = sync.applyWord(beatID: "path", wordIndex: 5, sampleIndex: 8_000, audibleSamples: audible)
        #expect(real.reason == .providerAlignment)
        let kept = try #require(sync.schedule().first { $0.cueID == "step-2-show" })
        #expect(kept.alignment == .word)
        #expect(kept.onset == 0.5)
    }

    @Test func pauseRejectsAStaleBoundaryAndKeepsThePlayhead() throws {
        var sync = try seed()
        _ = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 8_000, audibleSamples: audible)
        let epoch = sync.clock.epoch
        sync.pause()
        #expect(sync.clock.sample.paused)
        #expect(sync.clock.epoch != epoch)
        let during = sync.applyWord(beatID: "path", wordIndex: 5, sampleIndex: 16_000, audibleSamples: audible)
        #expect(during.reason == .paused)
        #expect(sync.clock.playheadSamples == 8_000)

        let stale = OverlaySpeechBoundary(kind: .word, source: .providerAlignment, sampleIndex: 16_000,
                                          sampleRate: rate, wordIndex: 5, phraseID: "path",
                                          generation: sync.clock.generation, epoch: epoch)
        sync.resume()
        let rejected = sync.reach(stale, audibleSamples: audible)
        #expect(rejected.reason == .stale)
        #expect(sync.clock.playheadSamples == 8_000)
        #expect(try sync.scene().objects["step-2"] == nil)

        let fresh = sync.applyWord(beatID: "path", wordIndex: 5, sampleIndex: 16_000, audibleSamples: audible)
        #expect(fresh.accepted)
        #expect(try sync.scene().objects["step-2"]?.text == "becomes")
    }

    @Test func aBoundaryPastAudibleSamplesDoesNotRevealTheDrawing() throws {
        var sync = try seed()
        let decision = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 8_000, audibleSamples: 1_000)
        #expect(decision.reason == .buffered)
        #expect(sync.clock.sample.buffering)
        #expect(sync.clock.playheadSamples == 0)
        #expect(try sync.scene().objects["step-1"] == nil)
    }

    @Test func rateChangeDoesNotMoveThePlayheadOrCueOnset() throws {
        var sync = try seed()
        _ = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 8_000, audibleSamples: audible)
        let onset = try #require(sync.schedule().first { $0.cueID == "step-1-show" }).onset
        let time = sync.clock.sample.presentationTime
        sync.setRate(2)
        #expect(sync.clock.sample.rate == 2)
        #expect(sync.clock.sample.presentationTime == time)
        #expect(sync.clock.playheadSamples == 8_000)
        #expect(sync.schedule().first { $0.cueID == "step-1-show" }?.onset == onset)
        sync.setRate(9)
        #expect(sync.clock.sample.rate == 2)
    }

    @Test func seekDropsDrawingsAfterThePlayheadAndRejectsAStaleBoundary() throws {
        var sync = try seed()
        _ = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 8_000, audibleSamples: audible)
        _ = sync.applyWord(beatID: "path", wordIndex: 5, sampleIndex: 16_000, audibleSamples: audible)
        #expect(try sync.scene().objects["step-2"] != nil)
        let epoch = sync.clock.epoch
        let decision = sync.seek(toSample: 8_000)
        #expect(decision.reason == .sampleCount)
        #expect(sync.clock.playheadSamples == 8_000)
        #expect(try sync.scene().objects["step-1"] != nil)
        #expect(try sync.scene().objects["step-2"] == nil)
        let stale = OverlaySpeechBoundary(kind: .word, source: .providerAlignment, sampleIndex: 24_000,
                                          sampleRate: rate, wordIndex: 7, phraseID: "path",
                                          generation: sync.clock.generation, epoch: epoch)
        #expect(sync.reach(stale, audibleSamples: audible).reason == .stale)
        #expect(sync.clock.playheadSamples == 8_000)
    }

    @Test func bargeInRejectsTheOldGenerationUntilTheNextExplanation() throws {
        var sync = try seed()
        _ = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 8_000, audibleSamples: audible)
        let generation = sync.clock.generation
        let epoch = sync.clock.epoch
        sync.bargeIn()
        #expect(sync.clock.generation != generation)
        #expect(try sync.scene().objects["step-1"]?.text == "seed")
        let stale = OverlaySpeechBoundary(kind: .word, source: .providerAlignment, sampleIndex: 16_000,
                                          sampleRate: rate, wordIndex: 5, phraseID: "path",
                                          generation: generation, epoch: epoch)
        #expect(sync.reach(stale, audibleSamples: audible).reason == .stale)
        #expect(sync.clock.playheadSamples == 8_000)

        let tide = try #require(ExplainSceneBuilder.plan(for: "What is a tide"))
        sync.replace(plan: tide, generation: sync.clock.generation)
        #expect(try sync.scene().objects["step-1"] == nil)
        _ = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 4_000, audibleSamples: audible)
        #expect(try sync.scene().objects["step-1"]?.text == "tide")
    }

    @Test func aLeverExplanationDoesNotReuseTheRamp() throws {
        let lever = try #require(ExplainSceneBuilder.plan(for: "Explain how a lever lifts a load"))
        let speech = lever.events.map(\.speech.text).joined(separator: " ")
        #expect(speech.lowercased().contains("ramp") == false)
        #expect(speech.lowercased().contains("roadster") == false)
        var sync = try ExplainOverlaySync(plan: lever, sampleRate: rate)
        _ = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 8_000, audibleSamples: audible)
        let scene = try sync.scene()
        #expect(scene.objects["step-1"]?.text == "lever")
        #expect(scene.objects["ramp"] == nil)
        #expect(scene.objects["thrust"] == nil)
    }

    @Test func reducedMotionStillWaitsForTheWordSample() throws {
        var sync = try seed(reduceMotion: true)
        #expect(try sync.scene().objects["step-1"] == nil)
        _ = sync.applyWord(beatID: "path", wordIndex: 3, sampleIndex: 8_000, audibleSamples: audible)
        #expect(try sync.scene().objects["step-1"]?.text == "seed")
        #expect(try sync.scene().objects["step-2"] == nil)
    }

    @Test func systemMarkersUseSentenceIndexesAndExactSamples() throws {
        let text = "The steps are seed then becomes then tree."
        let markers = [
            try word(text, token: "seed", time: 0.5),
            try word(text, token: "becomes", time: 1),
            try word(text, token: "tree.", time: 1.5),
        ]
        let marks = SystemSpeechMarkerAlignment.sentenceWordMarks(text: text, markers: markers, duration: 2)
        #expect(marks.map(\.wordIndex) == [3, 5, 7])
        let packed = SystemSpeechMarkerAlignment.wordMarks(text: text, markers: markers, duration: 2)
        #expect(packed.map(\.wordIndex) == [0, 1, 2])
        let gapText = "alpha beta gamma"
        let gapMarker = try word(gapText, token: "beta", time: 0.25)
        #expect(SystemSpeechMarkerAlignment.wordMarks(text: gapText, markers: [gapMarker], duration: 1).map(\.wordIndex) == [0])
        #expect(SystemSpeechMarkerAlignment.sentenceWordMarks(text: gapText, markers: [gapMarker], duration: 1).map(\.wordIndex) == [1])

        let boundaries = OverlaySampleAlignment.boundaries(text: text, markers: markers, duration: 2,
                                                           sampleRate: rate, phraseStartSample: 32_000,
                                                           phraseID: "path", generation: 1, epoch: 1)
        #expect(boundaries.map(\.sampleIndex) == [40_000, 48_000, 56_000])
        #expect(boundaries.map(\.wordIndex) == [3, 5, 7])
        #expect(boundaries.allSatisfy { $0.source == .providerAlignment && $0.kind == .word })

        var sync = try seed()
        for boundary in boundaries {
            let index = try #require(boundary.wordIndex)
            let relative = boundary.sampleIndex - 32_000
            _ = sync.applyWord(beatID: "path", wordIndex: index, sampleIndex: relative, audibleSamples: audible)
        }
        let scene = try sync.scene()
        #expect(scene.objects["step-1"]?.text == "seed")
        #expect(scene.objects["step-2"]?.text == "becomes")
        #expect(scene.objects["step-3"]?.text == "tree")
        #expect(sync.clock.playheadSamples == 24_000)
        #expect(sync.clock.sample.presentationTime == 1.5)
    }

    @Test func elevenLabsMarksBecomeTheSameSampleBoundaries() throws {
        let fragment = ExplanationElevenLabsAlignment.Fragment(
            characters: ["s", "e", "e", "d", " ", "t", "r", "e", "e"],
            starts: [0, 0.05, 0.1, 0.15, 0.2, 0.5, 0.55, 0.6, 0.65],
            ends: [0.05, 0.1, 0.15, 0.2, 0.5, 0.55, 0.6, 0.65, 0.7])
        let marks = ExplanationElevenLabsAlignment.marks(from: [fragment], duration: 1)
        #expect(marks.map(\.wordIndex) == [0, 1])
        let boundaries = OverlaySampleAlignment.boundaries(marks: marks, sampleRate: rate, phraseStartSample: 16_000,
                                                           phraseID: "path", generation: 1, epoch: 1)
        #expect(boundaries.map(\.sampleIndex) == [16_000, 24_000])
        #expect(boundaries.map(\.source) == [.providerAlignment, .providerAlignment])
    }

    @Test func anEndBoundaryWaitsForThePhraseEndSample() throws {
        var plan = try #require(ExplainSceneBuilder.plan(for: "Explain how a seed becomes a tree"))
        let path = try #require(plan.events.firstIndex { $0.beatID == "path" })
        plan.events[path].cues[0].anchor = .end
        var sync = try ExplainOverlaySync(plan: plan, sampleRate: rate)
        _ = sync.applyPhrase(beatID: "path", sampleIndex: 0, endSample: 8_000, audibleSamples: audible,
                            source: .sampleCount)
        let phrase = try #require(sync.schedule().first { $0.cueID == "path-show" })
        #expect(phrase.alignment == .phrase)
        #expect(phrase.onset == 0.5)
        #expect(try sync.scene().objects["mechanism-path"] == nil)
        _ = sync.applyHeard(samples: 8_000)
        #expect(try sync.scene().objects["mechanism-path"] != nil)
    }

    private func word(_ text: String, token: String, time: Double) throws -> SystemSpeechMarkerFact {
        let range = try #require(utf16Range(of: token, in: text))
        return SystemSpeechMarkerFact(kind: .word, utf16Location: range.location, utf16Length: range.length, time: time)
    }
}

private struct OverlayUTF16Range {
    var location: Int
    var length: Int
}

private func utf16Range(of token: String, in text: String) -> OverlayUTF16Range? {
    let haystack = Array(text.utf16)
    let needle = Array(token.utf16)
    guard !needle.isEmpty, needle.count <= haystack.count else { return nil }
    var index = 0
    while index + needle.count <= haystack.count {
        if Array(haystack[index..<(index + needle.count)]) == needle {
            let before = index == 0 || haystack[index - 1] == 32
            let after = index + needle.count
            if before, after == haystack.count || haystack[after] == 32 || haystack[after] == 46 {
                return OverlayUTF16Range(location: index, length: needle.count)
            }
        }
        index += 1
    }
    return nil
}

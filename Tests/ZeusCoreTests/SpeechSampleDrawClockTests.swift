import Foundation
import Testing
@testable import ZeusCore

@Suite struct SpeechSampleDrawClockTests {
    private static let tesla = "explain how the Tesla car can fly"
    private static let still = "explain how photosynthesis works"

    @Test func wallTimeCannotOpenTheNextSentenceWhileSpeechIsEngaged() throws {
        let showcase = try #require(ExplainShowcase.plan(for: Self.tesla))
        var clock = SpeechSampleDrawClock()
        #expect(showcase.speechPenFrame(clock) == nil)
        let generation = clock.beginTurn()
        let wall = try #require(showcase.penFrame(at: ExplainBeatSchedule.gap * 4))
        let held = try #require(showcase.speechPenFrame(clock))
        #expect(wall.beat > held.beat)
        #expect(held.beat == 0)
        #expect(held.pointCount == 2)
        #expect(held.finished == false)
        #expect(hasArrow(held.draw) == false)
        #expect(showcase.speechRevealedIndexes(clock) == [0])
        #expect(clock.revealedSentences(count: 3) == [0])

        clock.notePhraseBoundary(0, generation: generation, frameBudget: 48_000)
        clock.acceptPlayedFrames(24_000, sampleRate: 24_000, generation: generation)
        let mid = try #require(showcase.speechPenFrame(clock))
        #expect(mid.beat == 0)
        #expect(mid.pointCount == held.pointCount)
        #expect(mid.finished == false)
        #expect(clock.fraction(for: 0) == 0.5)
        #expect(clock.source == .speechSamples)

        clock.acceptPlayedFrames(24_000, sampleRate: 24_000, generation: generation)
        let heard = try #require(showcase.speechPenFrame(clock))
        #expect(clock.phraseIsComplete(0))
        #expect(heard.pointCount > mid.pointCount)
        #expect(heard.beat == 0)
        #expect(hasArrow(heard.draw) == false)

        clock.notePhraseBoundary(1, generation: generation, frameBudget: 48_000)
        let second = try #require(showcase.speechPenFrame(clock))
        #expect(second.beat == 1)
        #expect(hasArrow(second.draw))
        #expect(hasAskedEnd(second.draw) == false)
        #expect(showcase.speechRevealedIndexes(clock) == [0, 1])
        #expect(clock.revealedSentences(count: 3) == [0, 1])
        clock.notePhraseBoundary(3, generation: generation, frameBudget: 48_000)
        #expect(clock.highestStartedPhrase == 1)
    }

    @Test func aKnownFrameBudgetRevealsTheStillBoxWithoutSkippingAhead() throws {
        let showcase = try #require(ExplainShowcase.plan(for: Self.still))
        var clock = SpeechSampleDrawClock()
        let generation = clock.beginTurn()
        #expect(showcase.speechBuiltInkCount(clock) == 2)
        let opening = try #require(showcase.speechBuiltFrame(clock))
        #expect(hasArrow(opening) == false)
        clock.notePhraseBoundary(0, generation: generation, frameBudget: 16_000)
        clock.acceptPlayedFrames(8_000, sampleRate: 24_000, generation: generation)
        let mid = showcase.speechBuiltInkCount(clock)
        #expect(mid == 4)
        #expect(hasArrow(try #require(showcase.speechBuiltFrame(clock))) == false)
        clock.acceptPlayedFrames(8_000, sampleRate: 24_000, generation: generation)
        #expect(showcase.speechBuiltInkCount(clock) == showcase.stroke.count)
        clock.notePhraseBoundary(1, generation: generation, frameBudget: 8_000)
        let next = try #require(showcase.speechBuiltFrame(clock))
        #expect(hasArrow(next))
        let caption = try #require(showcase.speechBoltCaption(clock))
        #expect(showcase.sentences[1].hasPrefix(caption))
        #expect(caption != showcase.boltCaption(at: 0))
    }

    @Test func pauseAndAStaleGenerationDoNotAdvanceTheDrawing() throws {
        var clock = SpeechSampleDrawClock()
        let generation = clock.beginTurn()
        clock.notePhraseBoundary(0, generation: generation, frameBudget: 48_000)
        clock.acceptPlayedFrames(12_000, sampleRate: 24_000, generation: generation)
        let time = clock.presentationTime
        let fraction = clock.fraction(for: 0)
        clock.pause()
        clock.acceptPlayedFrames(12_000, sampleRate: 24_000, generation: generation)
        clock.notePhraseBoundary(1, generation: generation, frameBudget: 48_000)
        #expect(clock.presentationTime == time)
        #expect(clock.fraction(for: 0) == fraction)
        #expect(clock.highestStartedPhrase == 0)
        clock.resume()
        clock.setBuffering(true)
        clock.acceptPlayedFrames(12_000, sampleRate: 24_000, generation: generation)
        #expect(clock.presentationTime == time)
        clock.setBuffering(false)
        let showcase = try #require(ExplainShowcase.plan(for: Self.tesla))
        clock.retire()
        let frozen = clock.presentationTime
        let phrase = clock.highestStartedPhrase
        clock.acceptPlayedFrames(48_000, sampleRate: 24_000, generation: generation)
        clock.notePhraseBoundary(1, generation: generation, frameBudget: 48_000)
        #expect(clock.engaged == false)
        #expect(clock.presentationTime == frozen)
        #expect(clock.highestStartedPhrase == phrase)
        #expect(showcase.speechPenFrame(clock) == nil)
    }

    @Test func rateDoesNotFinishInkAheadOfHeardFramesAndLeftoversAreKept() throws {
        var clock = SpeechSampleDrawClock()
        let generation = clock.beginTurn()
        clock.setRate(.nan)
        clock.setRate(9)
        #expect(clock.rate == 1)
        clock.setRate(2)
        clock.notePhraseBoundary(0, generation: generation, frameBudget: 48_000)
        clock.acceptPlayedFrames(24_000, sampleRate: 24_000, generation: generation)
        #expect(clock.fraction(for: 0) == 0.5)
        #expect(clock.phraseIsComplete(0) == false)
        #expect(abs(clock.presentationTime - 2) < 0.000_001)

        var slow = SpeechSampleDrawClock()
        let slowGeneration = slow.beginTurn()
        slow.setRate(0.5)
        slow.notePhraseBoundary(0, generation: slowGeneration, frameBudget: 4)
        slow.acceptPlayedFrames(1, sampleRate: 24_000, generation: slowGeneration)
        #expect(slow.presentationTime == 0)
        #expect(slow.heardFrames == 1)
        slow.acceptPlayedFrames(1, sampleRate: 24_000, generation: slowGeneration)
        #expect(slow.presentationTime > 0)
        #expect(slow.heardFrames == 2)
        slow.acceptPlayedFrames(0, sampleRate: 24_000, generation: slowGeneration)
        slow.acceptPlayedFrames(10, sampleRate: 1_000, generation: slowGeneration)
        #expect(slow.heardFrames == 2)
    }

    @Test func theSilentGapScheduleStaysWhenSpeechIsNotEngaged() throws {
        let showcase = try #require(ExplainShowcase.plan(for: Self.tesla))
        let quiet = try #require(showcase.penFrame(at: ExplainBeatSchedule.gap))
        let later = try #require(showcase.penFrame(at: ExplainBeatSchedule.gap * 4))
        #expect(quiet.pointCount == 3)
        #expect(later.beat > quiet.beat)
        var clock = SpeechSampleDrawClock()
        #expect(showcase.speechPenFrame(clock) == nil)
        #expect(showcase.speechRevealedIndexes(clock) == nil)
        #expect(showcase.speechBuiltFrame(clock) == nil)
    }

    private func hasArrow(_ draw: TalkDraw) -> Bool {
        draw.marks.contains { mark in
            if case .arrow = mark.shape { return true }
            return false
        }
    }

    private func hasAskedEnd(_ draw: TalkDraw) -> Bool {
        draw.marks.contains { mark in
            if case .card(_, let text) = mark.shape, mark.at == 2 { return text == "fly?" }
            return false
        }
    }
}

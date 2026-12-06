import Foundation
import Testing
@testable import ZeusCore

@Suite struct ExplainDrawMotionBudgetTests {
    @Test func theBeatBudgetIsTheExplainGapAndTheFrameBudgetIsThePackagedCeiling() {
        #expect(ExplainDrawMotionBudget.beatBudget == ExplainBeatSchedule.gap)
        #expect(ExplainDrawMotionBudget.beatBudgetMs == 700)
        #expect(ExplainDrawMotionBudget.motionBudgetMs == 400)
        #expect(ExplainDrawMotionBudget.turnBudgetMs == 3_500)
        #expect(ExplainDrawMotionBudget.motionBudget < ExplainDrawMotionBudget.beatBudget)
        #expect(ExplainDrawMotionBudget.beatBudget < ExplainDrawMotionBudget.turnBudget)
        let ceiling = Double(DisplayAnimationPolicy.maximumRequestedFramesPerSecond)
        #expect(ceiling == 240)
        #expect(abs(ExplainDrawMotionBudget.frameBudget * ceiling - 1) < 1e-12)
        #expect(ExplainDrawMotionBudget.fitsFrame(0))
        #expect(ExplainDrawMotionBudget.fitsFrame(ExplainDrawMotionBudget.frameBudget))
        #expect(!ExplainDrawMotionBudget.fitsFrame(ExplainDrawMotionBudget.frameBudget + 0.0001))
        #expect(!ExplainDrawMotionBudget.fitsFrame(-0.001))
        #expect(!ExplainDrawMotionBudget.fitsFrame(.nan))
        #expect(!ExplainDrawMotionBudget.fitsFrame(.infinity))
    }

    @Test func aLateCallbackCatchesUpToOnePose() {
        let frame = ExplainDrawMotionBudget.frameBudget
        let opening = ExplainDrawMotionBudget.step(previous: nil, now: 0, reduceMotion: false)
        #expect(opening.disposition == .onBudget)
        #expect(opening.pose == 0)
        #expect(!opening.finished)

        let onTime = ExplainDrawMotionBudget.step(previous: 0, now: frame, reduceMotion: false)
        #expect(onTime.disposition == .onBudget)
        #expect(onTime.pose == frame)

        let late = ExplainDrawMotionBudget.step(previous: 0, now: 0.5, reduceMotion: false)
        #expect(late.disposition == .caughtUp)
        #expect(late.pose == 0.5)
        #expect(!late.finished)

        let times = [0.0, 0.5, 0.5 + frame]
        let poses = ExplainDrawMotionBudget.poses(at: times, reduceMotion: false)
        #expect(poses.count == times.count)
        #expect(poses.map(\.disposition) == [.onBudget, .caughtUp, .onBudget])
        #expect(poses.map(\.pose) == [0, 0.5, 0.5 + frame] as [TimeInterval?])

        let skipped = ExplainDrawMotionBudget.poses(at: [0, .nan, -1, frame], reduceMotion: false)
        #expect(skipped.map(\.disposition) == [.onBudget, .onBudget])
        #expect(skipped.map(\.pose) == [0, frame] as [TimeInterval?])

        let backwards = ExplainDrawMotionBudget.step(previous: 1, now: 0.2, reduceMotion: false)
        #expect(backwards.disposition == .refused)
        #expect(backwards.pose == nil)

        let past = ExplainDrawMotionBudget.step(previous: 0, now: 10, reduceMotion: false)
        #expect(past.disposition == .caughtUp)
        #expect(past.pose == ExplainDrawMotionBudget.turnBudget)
        #expect(past.finished)
        let held = ExplainDrawMotionBudget.step(previous: 10, now: 10 + frame, reduceMotion: false)
        #expect(held.disposition == .onBudget)
        #expect(held.pose == ExplainDrawMotionBudget.turnBudget)
        #expect(held.finished)
    }

    @Test func reduceMotionSettlesThePenImmediately() throws {
        let moving = try #require(ExplainShowcase.plan(for: "explain how the Tesla car can fly"))
        #expect(moving.travels)
        let settled = moving.budgetedDraw(previous: nil, now: .nan, reduceMotion: true)
        #expect(settled.step.disposition == .reduced)
        #expect(settled.step.finished)
        #expect(settled.step.pose == ExplainDrawMotionBudget.turnBudget)
        let full = try #require(moving.penFrame(at: ExplainDrawMotionBudget.turnBudget))
        #expect(full.finished)
        #expect(settled.draw == full.draw)

        let refused = moving.budgetedDraw(previous: 1, now: 0, reduceMotion: false)
        #expect(refused.step.disposition == .refused)
        #expect(refused.draw == nil)

        let still = try #require(ExplainShowcase.plan(for: "explain what a mutex is"))
        #expect(!still.travels)
        let stillSettled = still.budgetedDraw(previous: nil, now: 0, reduceMotion: true)
        #expect(stillSettled.draw == still.builtFrame(at: ExplainDrawMotionBudget.turnBudget))
        let opening = still.budgetedDraw(previous: nil, now: 0, reduceMotion: false)
        #expect(opening.step.disposition == .onBudget)
        #expect(opening.draw == still.builtFrame(at: 0))
    }

    @Test func quietPenTimesStayOnTheBeatUntilTheStrokePassesTheTurnBudget() throws {
        #expect(ExplainDrawMotionBudget.penTime(step: 0, steps: 5) == 0)
        #expect(ExplainDrawMotionBudget.penTime(step: 1, steps: 5) == ExplainBeatSchedule.gap)
        #expect(ExplainDrawMotionBudget.penTime(step: 4, steps: 5) == ExplainBeatSchedule.gap * 4)
        #expect(ExplainDrawMotionBudget.penTime(step: 4, steps: 5) < ExplainDrawMotionBudget.turnBudget)

        let segments = TalkDraw.maxInkPoints - 1
        #expect(ExplainDrawMotionBudget.penTime(step: 0, steps: segments) == 0)
        #expect(ExplainDrawMotionBudget.penTime(step: segments - 1, steps: segments) == ExplainDrawMotionBudget.turnBudget)
        let midpoint = ExplainDrawMotionBudget.penTime(step: (segments - 1) / 2, steps: segments)
        #expect(midpoint > 0)
        #expect(midpoint < ExplainDrawMotionBudget.turnBudget)

        let moving = try #require(ExplainShowcase.plan(for: "how can this Tesla fly"))
        let first = try #require(moving.penFrame(at: 0))
        let next = try #require(moving.penFrame(at: ExplainDrawMotionBudget.penTime(step: 1, steps: 5)))
        #expect(next.pointCount == first.pointCount + 1)
        let caughtUp = moving.budgetedDraw(previous: 0, now: ExplainBeatSchedule.gap * 4, reduceMotion: false)
        #expect(caughtUp.step.disposition == .caughtUp)
        #expect(caughtUp.draw == moving.penFrame(at: ExplainBeatSchedule.gap * 4)?.draw)
    }

    @Test func aCueAndItsMotionAreCutToTheBudget() {
        let kept = ExplainDrawMotionBudget.cue(atMs: 0, durationMs: 300, reduceMotion: false)
        #expect(kept.atMs == 0)
        #expect(kept.durationMs == 300)
        let clipped = ExplainDrawMotionBudget.cue(atMs: 3_200, durationMs: 9_000, reduceMotion: false)
        #expect(clipped.atMs == 3_200)
        #expect(clipped.durationMs == 300)
        #expect(clipped.atMs + clipped.durationMs == ExplainDrawMotionBudget.turnBudgetMs)
        let ended = ExplainDrawMotionBudget.cue(atMs: 8_000, durationMs: 9_000, reduceMotion: false)
        #expect(ended.atMs == ExplainDrawMotionBudget.turnBudgetMs)
        #expect(ended.durationMs == 0)
        let reduced = ExplainDrawMotionBudget.cue(atMs: 500, durationMs: 400, reduceMotion: true)
        #expect(reduced.atMs == 500)
        #expect(reduced.durationMs == 0)
        let negativeOnset = ExplainDrawMotionBudget.cue(atMs: -1, durationMs: 10, reduceMotion: false)
        #expect(negativeOnset.atMs == 0)
        #expect(negativeOnset.durationMs == 0)
        let negativeLength = ExplainDrawMotionBudget.cue(atMs: 0, durationMs: -5, reduceMotion: true)
        #expect(negativeLength.atMs == 0)
        #expect(negativeLength.durationMs == 0)
        #expect(ExplainDrawMotionBudget.motionDuration(milliseconds: 900, cueDurationMs: 400, reduceMotion: false) == 400)
        #expect(ExplainDrawMotionBudget.motionDuration(milliseconds: 300, cueDurationMs: 100, reduceMotion: false) == 100)
        #expect(ExplainDrawMotionBudget.motionDuration(milliseconds: 300, cueDurationMs: 400, reduceMotion: true) == 0)
        #expect(ExplainDrawMotionBudget.reducedElapsed(beatCount: 3) == ExplainDrawMotionBudget.turnBudget)
        #expect(ExplainDrawMotionBudget.reducedElapsed(beatCount: 8) == ExplainDrawMotionBudget.beatBudget * 8)
        #expect(ExplainDrawMotionBudget.reducedElapsed(beatCount: 0) == ExplainDrawMotionBudget.turnBudget)
    }
}

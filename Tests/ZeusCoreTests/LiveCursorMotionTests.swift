import Foundation
import Testing
@testable import ZeusCore

/// Cursor math from docs/zeus-plan/ZEUS-LIVE-DESIGN.md section 3. Pure: no window, no display link.
@Suite("Live cursor motion")
struct LiveCursorMotionTests {
    private let origin = CGPoint(x: 100, y: 100)

    // MARK: Durations per speed

    @Test func watchGlidesFourFiftyToNineHundredScaledByDistance() {
        #expect(LiveCursorSpeed.watch.glideMs(distance: 0) == 450)
        #expect(LiveCursorSpeed.watch.glideMs(distance: 100_000) == 900)
        let near = LiveCursorSpeed.watch.glideMs(distance: 200)
        let far = LiveCursorSpeed.watch.glideMs(distance: 1_000)
        #expect(near >= 450 && far <= 900 && near < far)
    }

    @Test func defaultGlidesOneFortyToTwoForty() {
        #expect(LiveCursorSpeed.standard.glideMs(distance: 0) == 140)
        #expect(LiveCursorSpeed.standard.glideMs(distance: 100_000) == 240)
    }

    @Test func fastestTeleportsInZeroToEightyWithAHundredMillisecondStreak() {
        #expect(LiveCursorSpeed.fastest.glideMs(distance: 0) == 0)
        #expect(LiveCursorSpeed.fastest.glideMs(distance: 100_000) == 80)
        let glide = LiveGlide.plan(from: origin, to: CGPoint(x: 900, y: 500), speed: .fastest, reduceMotion: false)
        #expect(glide.streakMs == 100)
    }

    @Test func glideDurationIsMonotonicInDistance() {
        for speed in LiveCursorSpeed.allCases {
            var last = -1
            for distance in stride(from: 0.0, through: 2_000, by: 50) {
                let ms = speed.glideMs(distance: distance)
                #expect(ms >= last)
                last = ms
            }
        }
    }

    // MARK: Does the action wait for the glide?

    @Test func watchWaitsForTheGlideAndAHundredFiftyMillisecondDwell() {
        let glideMs = LiveCursorSpeed.watch.glideMs(distance: 600)
        #expect(LiveCursorSpeed.watch.actionDelayMs(glideMs: glideMs, reduceMotion: false) == glideMs + 150)
    }

    @Test func defaultAndFastestNeverDelayAnAction() {
        for distance in stride(from: 0.0, through: 3_000, by: 100) {
            for speed in [LiveCursorSpeed.standard, .fastest] {
                let glideMs = speed.glideMs(distance: distance)
                #expect(speed.actionDelayMs(glideMs: glideMs, reduceMotion: false) == 0)
                #expect(speed.actionDelayMs(glideMs: glideMs, reduceMotion: true) == 0)
            }
        }
    }

    @Test func defaultFinishesWithinSixtyMillisecondsOfTheCommit() {
        #expect(LiveCursorSpeed.standard.finishAfterCommitMs == 60)
        #expect(LiveCursorSpeed.fastest.finishAfterCommitMs == 0)
    }

    @Test func watchKeepsItsDwellUnderReduceMotion() {
        #expect(LiveCursorSpeed.watch.actionDelayMs(glideMs: 700, reduceMotion: true) == 150)
    }

    // MARK: Path

    @Test func theBezierBulgesEightPercentOfTheDistanceCappedAtSixtyPoints() {
        let short = LiveGlide.plan(from: .zero, to: CGPoint(x: 500, y: 0), speed: .standard, reduceMotion: false)
        #expect(abs(short.bulge - 40) < 0.001)
        let long = LiveGlide.plan(from: .zero, to: CGPoint(x: 3_000, y: 0), speed: .standard, reduceMotion: false)
        #expect(abs(long.bulge - 60) < 0.001)
    }

    @Test func theGlideStartsAtTheOriginAndEndsExactlyOnTheTargetWithoutOvershoot() {
        let target = CGPoint(x: 700, y: 420)
        let glide = LiveGlide.plan(from: origin, to: target, speed: .watch, reduceMotion: false)
        #expect(glide.sample(atMs: 0).point == origin)
        let end = glide.sample(atMs: Double(glide.durationMs))
        #expect(abs(end.point.x - target.x) < 1e-9 && abs(end.point.y - target.y) < 1e-9)
        // Ease-out cubic never overshoots: the distance to the target only shrinks along the straight line.
        var previous = Double.infinity
        for step in 0...40 {
            let sample = glide.sample(atMs: Double(glide.durationMs) * Double(step) / 40)
            let distance = hypot(target.x - sample.point.x, target.y - sample.point.y)
            #expect(distance <= previous + bulgeAllowance(glide))
            previous = distance
        }
    }

    private func bulgeAllowance(_ glide: LiveGlide) -> Double { glide.bulge * 1.01 }

    @Test func theSampleBeforeTheStartAndAfterTheEndIsClamped() {
        let glide = LiveGlide.plan(from: origin, to: CGPoint(x: 400, y: 400), speed: .standard, reduceMotion: false)
        #expect(glide.sample(atMs: -50).point == origin)
        #expect(glide.sample(atMs: 10_000).point == glide.to)
    }

    // MARK: Retarget continuity

    @Test func retargetKeepsPositionAndVelocityContinuous() {
        let first = LiveGlide.plan(from: origin, to: CGPoint(x: 900, y: 300), speed: .watch, reduceMotion: false)
        let cutMs = Double(first.durationMs) * 0.4
        let before = first.sample(atMs: cutMs)
        let second = first.retargeted(atMs: cutMs, to: CGPoint(x: 200, y: 700), speed: .watch)
        let after = second.sample(atMs: 0)
        #expect(abs(before.point.x - after.point.x) < 1e-6)
        #expect(abs(before.point.y - after.point.y) < 1e-6)
        #expect(abs(before.velocity.x - after.velocity.x) < 1e-6)
        #expect(abs(before.velocity.y - after.velocity.y) < 1e-6)
    }

    @Test func retargetingAtEveryFractionStaysContinuous() {
        let first = LiveGlide.plan(from: origin, to: CGPoint(x: 1_200, y: 800), speed: .standard, reduceMotion: false)
        for fraction in stride(from: 0.0, through: 1.0, by: 0.1) {
            let cut = Double(first.durationMs) * fraction
            let before = first.sample(atMs: cut)
            let second = first.retargeted(atMs: cut, to: CGPoint(x: 50, y: 60), speed: .standard)
            let after = second.sample(atMs: 0)
            #expect(hypot(before.point.x - after.point.x, before.point.y - after.point.y) < 1e-6)
            #expect(hypot(before.velocity.x - after.velocity.x, before.velocity.y - after.velocity.y) < 1e-6)
        }
    }

    // MARK: Reduce Motion

    @Test func reduceMotionYieldsZeroPathSamplesAndACrossFade() {
        let glide = LiveGlide.plan(from: origin, to: CGPoint(x: 800, y: 600), speed: .watch, reduceMotion: true)
        #expect(glide.pathSamples(frameMs: 16).isEmpty)
        #expect(glide.durationMs == 0)
        #expect(glide.crossFadeMs == 100)
        #expect(glide.staticRingMs == 400)
        #expect(glide.sample(atMs: 0).point == glide.to)
    }

    @Test func motionYieldsPathSamples() {
        let glide = LiveGlide.plan(from: origin, to: CGPoint(x: 800, y: 600), speed: .watch, reduceMotion: false)
        #expect(glide.pathSamples(frameMs: 16).count > 10)
        #expect(glide.crossFadeMs == 0)
    }

    @Test func reduceMotionDrawsNoRippleNoPulseAndAStaticRing() {
        let plan = LiveCursorPlanner.plan(cue: .click(at: CGPoint(x: 300, y: 300), kind: .double), from: origin,
                                          speed: .standard, reduceMotion: true)
        #expect(plan.ripples.isEmpty)
        #expect(plan.arrivalPulse == nil)
        #expect(plan.glide.pathSamples(frameMs: 16).isEmpty)
        #expect(plan.staticRing)
    }

    // MARK: Effects

    @Test func arrivalPulseGrowsFromOneToOnePointSixOverOneEightyMilliseconds() {
        let pulse = LiveArrivalPulse()
        #expect(pulse.durationMs == 180)
        #expect(pulse.scale(atMs: 0) == 1.0)
        #expect(abs(pulse.scale(atMs: 180) - 1.6) < 1e-9)
        #expect(pulse.scale(atMs: 90) > 1.0 && pulse.scale(atMs: 90) < 1.6)
    }

    @Test func aClickRippleGrowsFromThirtyPercentToTwentyEightPointsOverOneSixtyMilliseconds() {
        let ripple = LiveRipple(startMs: 0)
        #expect(ripple.durationMs == 160)
        #expect(abs(ripple.diameter(atMs: 0) - 28 * 0.3) < 1e-9)
        #expect(abs(ripple.diameter(atMs: 160) - 28) < 1e-9)
    }

    @Test func aDoubleClickShowsTwoRipplesSeventyMillisecondsApart() {
        let double = LiveRipple.ripples(for: .double)
        #expect(double.map(\.startMs) == [0, 70])
        #expect(LiveRipple.ripples(for: .single).count == 1)
        #expect(LiveRipple.ripples(for: .right).count == 1)
        #expect(LiveRipple.showsCornerTick(for: .right))
        #expect(!LiveRipple.showsCornerTick(for: .single))
    }

    @Test func typingShowsATwoPointCaretOrALockForASecureField() {
        let plain = LiveCursorPlanner.plan(cue: .typing(caret: CGRect(x: 10, y: 10, width: 2, height: 16), secure: false),
                                           from: origin, speed: .standard, reduceMotion: false)
        #expect(plain.caret?.width == 2)
        #expect(plain.lockGlyph == false)
        let secure = LiveCursorPlanner.plan(cue: .typing(caret: CGRect(x: 10, y: 10, width: 2, height: 16), secure: true),
                                            from: origin, speed: .standard, reduceMotion: false)
        #expect(secure.caret == nil)
        #expect(secure.lockGlyph)
    }

    @Test func dragDrawsATwoPointTrailThatFadesTwoHundredMillisecondsAfterTheDrop() {
        let plan = LiveCursorPlanner.plan(cue: .drag(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 300, y: 200)), from: origin,
                                          speed: .standard, reduceMotion: false)
        #expect(plan.dragTrail?.width == 2)
        #expect(plan.dragTrail?.fadeAfterDropMs == 200)
        #expect(plan.dragTrail?.sourceSquare == true)
    }

    @Test func scrollShowsTwoChevronsInTheScrollDirection() {
        // The executor's convention: a positive dy scrolls down.
        let down = LiveCursorPlanner.plan(cue: .scroll(dy: 300), from: origin, speed: .standard, reduceMotion: false)
        let up = LiveCursorPlanner.plan(cue: .scroll(dy: -300), from: origin, speed: .standard, reduceMotion: false)
        #expect(down.scrollChevrons?.count == 2)
        #expect(down.scrollChevrons?.direction == .down)
        #expect(up.scrollChevrons?.direction == .up)
    }

    // MARK: Multi-display

    @Test func sameDisplayNeedsNoCrossing() {
        let displays = [CGRect(x: 0, y: 0, width: 1000, height: 800)]
        #expect(LiveDisplayCrossing.plan(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 900, y: 700), displays: displays) == .sameDisplay)
    }

    @Test func touchingDisplaysCrossAtTheSharedEdge() {
        let displays = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1000, y: 0, width: 1000, height: 800)]
        let crossing = LiveDisplayCrossing.plan(from: CGPoint(x: 900, y: 400), to: CGPoint(x: 1500, y: 400), displays: displays)
        guard case .crossAtSharedEdge(let edge) = crossing else {
            Issue.record("expected an edge crossing, got \(crossing)")
            return
        }
        #expect(abs(edge.x - 1000) < 1)
    }

    @Test func displaysThatDoNotTouchFadeOutThenIn() {
        let displays = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1400, y: 0, width: 1000, height: 800)]
        let crossing = LiveDisplayCrossing.plan(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 2000, y: 100), displays: displays)
        #expect(crossing == .fadeBetween(outMs: 80, inMs: 80))
    }

    @Test func aTargetOffEveryDisplayStaysOnTheCurrentOne() {
        let displays = [CGRect(x: 0, y: 0, width: 1000, height: 800)]
        #expect(LiveDisplayCrossing.plan(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 5_000, y: 5_000), displays: displays) == .sameDisplay)
    }

    // MARK: Settings strings

    @Test func speedsHaveTheTitlesFromTheDesign() {
        #expect(LiveCursorSpeed.allCases.map(\.title) == ["Watch", "Default", "Fastest"])
        #expect(LiveCursorSpeed(storedValue: "nonsense") == .standard)
    }
}

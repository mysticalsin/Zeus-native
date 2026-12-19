import CoreGraphics
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// The seam a HID step waits on before it posts: the cursor glides first, and a stopped run never posts.
@MainActor @Suite("Live step pacing", .serialized)
struct LiveStepPacingTests {
    @Test func withNoSessionTheStepGoesAtOnce() async {
        let pacing = LiveStepPacing()
        #expect(await pacing.beforeStep(at: CGPoint(x: 10, y: 10)))
    }

    @Test func theStepWaitsTheGlideDelayAndThenMayPost() async {
        let pacing = LiveStepPacing()
        var glidesTo: [CGPoint] = []
        var slept: [Int] = []
        pacing.glideAndDelay = { point in glidesTo.append(point); return 450 }
        pacing.sleep = { slept.append($0) }
        pacing.isRunAllowed = { true }
        #expect(await pacing.beforeStep(at: CGPoint(x: 120, y: 340)))
        #expect(glidesTo == [CGPoint(x: 120, y: 340)])
        #expect(slept == [450])
    }

    @Test func noDelayMeansNoSleep() async {
        let pacing = LiveStepPacing()
        var slept = 0
        pacing.glideAndDelay = { _ in 0 }
        pacing.sleep = { _ in slept += 1 }
        #expect(await pacing.beforeStep(at: .zero))
        #expect(slept == 0)
    }

    @Test func aRunStoppedDuringTheWaitDoesNotPost() async {
        let pacing = LiveStepPacing()
        var allowed = true
        pacing.glideAndDelay = { _ in 300 }
        pacing.sleep = { _ in allowed = false }
        pacing.isRunAllowed = { allowed }
        #expect(await pacing.beforeStep(at: .zero) == false)
    }

    @Test func aHostTapPacesWatchByTheGlideAndStopsOnTheKillFlag() async {
        let desk = SyntheticDesktop()
        let sink = RecordingCursorSink()
        let tap = LiveHostTap(inner: desk, cursor: sink, speed: { .watch }, reduceMotion: { false },
                              screenHeight: { 900 }, caretRect: { nil })
        tap.installPacing()
        defer { tap.removePacing() }
        let pacing = LiveStepPacing.shared
        #expect(pacing.glideAndDelay != nil && pacing.isRunAllowed != nil)
        #expect(await pacing.beforeStep(at: CGPoint(x: 800, y: 500)))
        #expect(sink.cues.count == 1, "the cursor glided to the target first")
        #expect(desk.fixedSleepMs > 0, "Watch waits for the glide and a dwell on the host's own sleep")
        tap.kill()
        #expect(await pacing.beforeStep(at: CGPoint(x: 800, y: 500)) == false)
        tap.removePacing()
        #expect(pacing.glideAndDelay == nil && pacing.isRunAllowed == nil && pacing.sleep == nil)
        #expect(await pacing.beforeStep(at: .zero), "with the session gone the step goes at once")
    }
}

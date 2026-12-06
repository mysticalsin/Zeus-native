import Foundation
import Testing
@testable import ZeusCore

@Suite struct TaskChromeClearTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 5_000)

    @Test func playingChromeClearsWhenAlwaysOnIsOffAndSurfacesLeaveAfterThreeSeconds() {
        var gate = TaskChromeGate()
        let generation = gate.begin()
        #expect(gate.accepts(generation))

        let finished = TaskChromeClear.afterFinish(
            mode: .pointing, alwaysOn: false, listening: false, conversationActive: true)
        #expect(finished.clearPointing)
        #expect(finished.mode == .following)
        #expect(!finished.clearCaptionNow)
        #expect(finished.holdCaptionUntilDismiss)
        #expect(finished.dismissSurfaces)
        #expect(finished.seconds == 3)
        #expect(finished.seconds == TaskSurfaceDismiss.seconds)
        #expect(finished.seconds == ChatDismiss.seconds)
        let closed = gate.finish(generation)
        #expect(closed)
        #expect(!gate.accepts(generation))
        let closedAgain = gate.finish(generation)
        #expect(!closedAgain)

        let dismissed = TaskChromeClear.atDismiss(finished, listening: false)
        #expect(dismissed.clearCaptionNow)
        #expect(dismissed.clearPointing)
        #expect(!dismissed.holdCaptionUntilDismiss)
        #expect(!dismissed.dismissSurfaces)
        #expect(dismissed.captionLinger == 0)
        #expect(dismissed.mode == .following)

        var buddy = BuddyVisibility()
        buddy.begin(.pointing)
        buddy.begin(.caption)
        buddy.end(.pointing, at: t0)
        #expect(buddy.isVisible(at: t0.addingTimeInterval(2.9)))
        buddy.end(.caption, at: t0.addingTimeInterval(finished.seconds), linger: dismissed.captionLinger)
        #expect(!buddy.isVisible(at: t0.addingTimeInterval(finished.seconds)))
    }

    @Test func aLateBeatCannotRestorePlayingAfterTheTaskCloses() {
        var gate = TaskChromeGate()
        let first = gate.begin()
        let closedFirst = gate.finish(first)
        #expect(closedFirst)
        let next = gate.begin()
        #expect(gate.accepts(next))
        #expect(!gate.accepts(first))
        let cancelledOld = gate.cancel(first)
        #expect(!cancelledOld)
        let cancelledNext = gate.cancel(next)
        #expect(cancelledNext)
        #expect(!gate.accepts(next))
    }

    @Test func aListeningFollowUpDropsPlayingAndStillDismissesTheNotchAndChat() {
        let decision = TaskChromeClear.afterFinish(
            mode: .pointing, alwaysOn: false, listening: true, conversationActive: true)
        #expect(decision.clearPointing)
        #expect(decision.clearCaptionNow)
        #expect(decision.mode == .listening)
        #expect(decision.dismissSurfaces)
        #expect(!decision.holdCaptionUntilDismiss)
    }

    @Test func alwaysOnKeepsTheBoltAndAHandsFreeGapKeepsPointing() {
        let held = TaskChromeClear.afterFinish(
            mode: .pointing, alwaysOn: true, listening: false, conversationActive: true)
        #expect(!held.clearPointing)
        #expect(held.mode == .pointing)
        #expect(!held.dismissSurfaces)
        #expect(!held.clearCaptionNow)

        let idle = TaskChromeClear.afterFinish(
            mode: .pointing, alwaysOn: true, listening: false, conversationActive: false)
        #expect(idle.clearPointing)
        #expect(idle.mode == .following)
        #expect(!idle.dismissSurfaces)
    }

    @Test func aCancelledTaskDropsPlayingWhenAlwaysOnIsOffAndDoesNotStartDismiss() {
        let dropped = TaskChromeClear.abandoned(alwaysOn: false, listening: false)
        #expect(dropped.clearPointing)
        #expect(dropped.clearCaptionNow)
        #expect(dropped.mode == .following)
        #expect(!dropped.dismissSurfaces)

        let kept = TaskChromeClear.abandoned(alwaysOn: true, listening: true)
        #expect(!kept.clearPointing)
        #expect(!kept.clearCaptionNow)
        #expect(kept.mode == .listening)
        #expect(!kept.dismissSurfaces)
    }
}

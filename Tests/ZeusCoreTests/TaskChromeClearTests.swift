import Foundation
import Testing
@testable import ZeusCore

@Suite struct TaskChromeClearTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 8_000)

    @Test func playingChromeClearsAndTheMessageLeavesThreeSecondsAfterFinish() {
        var gate = TaskChromeGate()
        let generation = gate.begin()
        #expect(gate.accepts(generation))

        let finished = TaskChromeClear.afterFinish(guide: .settled, boltInNotch: false, listening: false)
        #expect(finished.clearPlayingChrome)
        #expect(!finished.keepFlight)
        #expect(finished.scheduleMessageClear)
        #expect(finished.clearMessageAfter == 3)
        #expect(finished.clearMessageAfter == TaskChromeClear.messageSeconds)
        #expect(finished.clearMessageAfter == ChatDismiss.seconds)
        #expect(finished.clearMessageAfter == TaskSurfaceDismiss.seconds)
        #expect(finished.dismissZeusAndChat)
        #expect(finished.captionLinger == 0)
        let closed = gate.finish(generation)
        #expect(closed)
        #expect(!gate.accepts(generation))
        let closedAgain = gate.finish(generation)
        #expect(!closedAgain)

        var buddy = BuddyVisibility()
        buddy.begin(.pointing)
        buddy.begin(.caption)
        buddy.end(.pointing, at: t0)
        #expect(buddy.isVisible(at: t0.addingTimeInterval(2.9)))
        buddy.end(.caption, at: t0.addingTimeInterval(finished.clearMessageAfter), linger: finished.captionLinger)
        #expect(!buddy.isVisible(at: t0.addingTimeInterval(finished.clearMessageAfter)))
        #expect(buddy.nextChange(after: t0.addingTimeInterval(finished.clearMessageAfter)) == nil)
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

    @Test func aHandsFreeGapDoesNotKeepPlayingAndZeusAndChatStillLeave() {
        let gap = TaskChromeClear.afterFinish(guide: .settled, boltInNotch: false, listening: false)
        #expect(gap.clearPlayingChrome)
        #expect(gap.scheduleMessageClear)
        #expect(gap.clearMessageAfter == 3)
        #expect(gap.dismissZeusAndChat)
        #expect(gap.captionLinger == 0)
    }

    @Test func anOpenListenDropsPlayingWithoutDismissingZeus() {
        let listen = TaskChromeClear.afterFinish(guide: .settled, boltInNotch: false, listening: true)
        #expect(listen.clearPlayingChrome)
        #expect(!listen.keepFlight)
        #expect(!listen.scheduleMessageClear)
        #expect(!listen.dismissZeusAndChat)
        #expect(listen.clearMessageAfter == 3)
    }

    @Test func alwaysOnKeepsTheBoltAndStillClearsTheMessageAtThreeSeconds() {
        let held = TaskChromeClear.afterFinish(guide: .settled, boltInNotch: true, listening: false)
        #expect(held.clearPlayingChrome)
        #expect(held.scheduleMessageClear)
        #expect(held.clearMessageAfter == 3)
        #expect(!held.dismissZeusAndChat)
        #expect(held.captionLinger == BuddyVisibility.linger)
    }

    @Test func anInFlightGuideKeepsItsFlightWhileThePlayingWordIsCleared() {
        let flying = TaskChromeClear.afterFinish(guide: .inFlight, boltInNotch: false, listening: false)
        #expect(flying.clearPlayingChrome)
        #expect(flying.keepFlight)
        #expect(flying.scheduleMessageClear)
        #expect(flying.dismissZeusAndChat)
        #expect(flying.captionLinger == 0)

        let flyingListen = TaskChromeClear.afterFinish(guide: .inFlight, boltInNotch: true, listening: true)
        #expect(flyingListen.keepFlight)
        #expect(flyingListen.clearPlayingChrome)
        #expect(!flyingListen.scheduleMessageClear)
        #expect(!flyingListen.dismissZeusAndChat)
    }
}

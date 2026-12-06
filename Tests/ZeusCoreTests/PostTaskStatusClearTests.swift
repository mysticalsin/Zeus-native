import Testing
@testable import ZeusCore

@Suite struct PostTaskStatusClearTests {
    @Test func aFinishedTaskClearsTheCaption() {
        #expect(PostTaskStatusClear.hideCaptionWhenFinished)
    }

    @Test func idleReturnsWhenNoConversationOwnsTheTurn() {
        #expect(PostTaskStatusClear.shouldReturnAvatarToIdle(conversationActive: false, listening: false))
        #expect(!PostTaskStatusClear.shouldReturnAvatarToIdle(conversationActive: true, listening: false))
        #expect(!PostTaskStatusClear.shouldReturnAvatarToIdle(conversationActive: false, listening: true))
        #expect(!PostTaskStatusClear.shouldReturnAvatarToIdle(conversationActive: true, listening: true))
    }

    @Test func aFinishedMessageLeavesAfterAShortDelay() {
        #expect(PostTaskStatusClear.messageSeconds == 3)
        #expect(PostTaskStatusClear.messageSeconds == TaskSurfaceDismiss.seconds)
        #expect(PostTaskStatusClear.messageDelay() == 3)
        let finish = PostTaskStatusClear.explainFinish(
            alwaysOn: false, listening: false, conversationActive: false, activity: .pointing)
        #expect(finish.hideCaptionAfter == 3)
        #expect(!finish.idleNow)
        #expect(finish.stopMicrophoneFlash)
        let stillListening = PostTaskStatusClear.explainFinish(
            alwaysOn: false, listening: true, conversationActive: false, activity: .listening)
        #expect(stillListening.hideCaptionAfter == 3)
        #expect(!stillListening.stopMicrophoneFlash)
    }

    @Test func playingChromeClearsWhenTheMicIsClosed() {
        #expect(PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .pointing))
        #expect(PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: true, listening: false, activity: .pointing))
        #expect(PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .following))
        #expect(PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .listening))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: true, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .flying))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .returning))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .thinking))

        let stuck = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .pointing, notchBusy: false)
        #expect(stuck.hideCaption)
        #expect(stuck.idleCompanion)
        #expect(stuck.dismissNotch)
        #expect(!stuck.waitAgain)

        let closedListen = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .listening, notchBusy: false)
        #expect(closedListen.idleCompanion)
        #expect(closedListen.hideCaption)

        let boltStays = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: true, listening: false, activity: .pointing, notchBusy: false)
        #expect(boltStays.hideCaption)
        #expect(boltStays.idleCompanion)
        #expect(!boltStays.dismissNotch)
        let menuOpen = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .pointing, notchBusy: true)
        #expect(menuOpen.hideCaption)
        #expect(menuOpen.idleCompanion)
        #expect(!menuOpen.dismissNotch)
        #expect(PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: true, activity: .pointing, notchBusy: false) == .stay)
        #expect(PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .thinking, notchBusy: false) == .stay)
        #expect(PostTaskStatusClear.shouldArmStuckChromeDismiss(
            alwaysOn: false, listening: false, conversationActive: false))
        #expect(PostTaskStatusClear.shouldArmStuckChromeDismiss(
            alwaysOn: true, listening: false, conversationActive: false))
        #expect(!PostTaskStatusClear.shouldArmStuckChromeDismiss(
            alwaysOn: false, listening: true, conversationActive: false))
        #expect(!PostTaskStatusClear.shouldArmStuckChromeDismiss(
            alwaysOn: false, listening: false, conversationActive: true))
    }

    @Test func aFlyingGuideWaitsThenClearsPlaying() {
        let flying = PostTaskStatusClear.explainFinish(
            alwaysOn: false, listening: false, conversationActive: false, activity: .flying)
        #expect(flying.hideCaptionAfter == 3)
        #expect(!flying.idleNow)
        #expect(flying.stopMicrophoneFlash)
        #expect(!PostTaskStatusClear.explainFinish(
            alwaysOn: true, listening: false, conversationActive: false, activity: .flying).idleNow)
        #expect(!PostTaskStatusClear.explainFinish(
            alwaysOn: false, listening: false, conversationActive: false, activity: .returning).idleNow)
        #expect(!PostTaskStatusClear.explainFinish(
            alwaysOn: true, listening: false, conversationActive: false, activity: .returning).idleNow)

        let stuckPointing = PostTaskStatusClear.explainFinish(
            alwaysOn: false, listening: false, conversationActive: false, activity: .pointing)
        #expect(!stuckPointing.idleNow)
        #expect(PostTaskStatusClear.explainFinish(
            alwaysOn: true, listening: false, conversationActive: false, activity: .pointing).idleNow)
        #expect(!PostTaskStatusClear.explainFinish(
            alwaysOn: true, listening: false, conversationActive: true, activity: .pointing).idleNow)
        #expect(!PostTaskStatusClear.explainFinish(
            alwaysOn: true, listening: true, conversationActive: false, activity: .following).idleNow)

        let inFlight = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .flying, notchBusy: false)
        #expect(inFlight.waitAgain)
        #expect(!inFlight.idleCompanion)
        #expect(!inFlight.dismissNotch)
        let returning = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .returning, notchBusy: false)
        #expect(returning.waitAgain)
        #expect(!returning.idleCompanion)
        let playing = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .pointing, notchBusy: false)
        #expect(!playing.waitAgain)
        #expect(playing.idleCompanion)
        #expect(playing.hideCaption)
        #expect(!PostTaskStatusClear.forcesClearAfterFlightWaits(1))
        #expect(PostTaskStatusClear.forcesClearAfterFlightWaits(PostTaskStatusClear.flightWaitsBeforeForceClear))
    }
}

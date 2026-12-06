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

    @Test func aFinishedMessageLeavesInThreeSeconds() {
        #expect(PostTaskStatusClear.dismissSeconds == 3)
        #expect(PostTaskStatusClear.hideCaptionWhenFinished)
        let finish = PostTaskStatusClear.explainFinish(
            alwaysOn: false, listening: false, conversationActive: false, activity: .pointing)
        #expect(finish.hideCaptionAfter == 3)
        #expect(!finish.idleNow)
    }

    @Test func playingWithZeusClearsWhenAlwaysOnIsOff() {
        #expect(PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .pointing))
        #expect(PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .following))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: true, listening: false, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: true, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .flying))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .returning))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .thinking))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .listening))

        let stuck = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .pointing, notchBusy: false)
        #expect(stuck.hideCaption)
        #expect(stuck.idleCompanion)
        #expect(stuck.dismissNotch)
        #expect(!stuck.waitAgain)

        let home = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .following, notchBusy: false)
        #expect(home.idleCompanion)
        #expect(home.dismissNotch)

        #expect(PostTaskStatusClear.stuckChromeStep(
            alwaysOn: true, listening: false, activity: .pointing, notchBusy: false) == .stay)
        #expect(PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: true, activity: .pointing, notchBusy: false) == .stay)
        #expect(PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .pointing, notchBusy: true) == .stay)
        #expect(PostTaskStatusClear.shouldArmStuckChromeDismiss(
            alwaysOn: false, listening: false, conversationActive: false))
        #expect(!PostTaskStatusClear.shouldArmStuckChromeDismiss(
            alwaysOn: true, listening: false, conversationActive: false))
        #expect(!PostTaskStatusClear.shouldArmStuckChromeDismiss(
            alwaysOn: false, listening: true, conversationActive: false))
        #expect(!PostTaskStatusClear.shouldArmStuckChromeDismiss(
            alwaysOn: false, listening: false, conversationActive: true))
    }

    @Test func aFlyingOrReturningGuideIsNotIdledWhenExplainFinishes() {
        let flying = PostTaskStatusClear.explainFinish(
            alwaysOn: false, listening: false, conversationActive: false, activity: .flying)
        #expect(flying.hideCaptionAfter == 3)
        #expect(!flying.idleNow)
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
    }

    @Test func stuckChromeWaitsOutAFlightThenClearsPlaying() {
        let flying = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .flying, notchBusy: false)
        #expect(flying.waitAgain)
        #expect(!flying.idleCompanion)
        #expect(!flying.dismissNotch)

        let returning = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .returning, notchBusy: false)
        #expect(returning.waitAgain)
        #expect(!returning.idleCompanion)

        let playing = PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .pointing, notchBusy: false)
        #expect(!playing.waitAgain)
        #expect(playing.idleCompanion)
        #expect(playing.hideCaption)
        #expect(playing.dismissNotch)

        #expect(PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .thinking, notchBusy: false) == .stay)
        #expect(PostTaskStatusClear.stuckChromeStep(
            alwaysOn: false, listening: false, activity: .listening, notchBusy: false) == .stay)
    }
}

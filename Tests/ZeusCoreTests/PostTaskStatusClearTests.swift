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
        #expect(PostTaskStatusClear.dismissSeconds == TaskSurfaceDismiss.seconds)
        #expect(PostTaskStatusClear.dismissSeconds == ChatDismiss.seconds)
        #expect(PostTaskStatusClear.hideCaptionWhenFinished)
    }

    @Test func playingClearsAtThreeSecondsUnlessASecondTurnOwnsIt() {
        let stuck = PostTaskStatusClear.scheduledClear(
            alwaysOn: false, listening: false, turnRunning: false, activity: .pointing, blockedByChrome: false)
        #expect(stuck.hideCaption)
        #expect(stuck.idleCompanion)
        #expect(stuck.dismissNotch)

        let secondListen = PostTaskStatusClear.scheduledClear(
            alwaysOn: false, listening: true, turnRunning: false, activity: .pointing, blockedByChrome: false)
        #expect(!secondListen.hideCaption)
        #expect(!secondListen.idleCompanion)
        #expect(!secondListen.dismissNotch)

        let stillRunning = PostTaskStatusClear.scheduledClear(
            alwaysOn: false, listening: false, turnRunning: true, activity: .following, blockedByChrome: false)
        #expect(!stillRunning.hideCaption)
        #expect(!stillRunning.idleCompanion)
        #expect(!stillRunning.dismissNotch)

        let thinking = PostTaskStatusClear.scheduledClear(
            alwaysOn: false, listening: false, turnRunning: false, activity: .thinking, blockedByChrome: false)
        #expect(!thinking.hideCaption)
        #expect(!thinking.idleCompanion)
        #expect(!thinking.dismissNotch)

        let alwaysOn = PostTaskStatusClear.scheduledClear(
            alwaysOn: true, listening: false, turnRunning: false, activity: .pointing, blockedByChrome: false)
        #expect(alwaysOn.hideCaption)
        #expect(!alwaysOn.idleCompanion)
        #expect(!alwaysOn.dismissNotch)

        let blocked = PostTaskStatusClear.scheduledClear(
            alwaysOn: false, listening: false, turnRunning: false, activity: .following, blockedByChrome: true)
        #expect(blocked.hideCaption)
        #expect(!blocked.idleCompanion)
        #expect(!blocked.dismissNotch)

        for activity in [PostTaskStatusClear.Activity.flying, .returning] {
            let moving = PostTaskStatusClear.scheduledClear(
                alwaysOn: false, listening: false, turnRunning: false, activity: activity, blockedByChrome: false)
            #expect(moving.hideCaption)
            #expect(!moving.idleCompanion)
            #expect(moving.dismissNotch)
        }
    }

    @Test func aFlyingOrReturningGuideIsNotIdledWhenExplainFinishes() {
        for activity in [PostTaskStatusClear.Activity.flying, .returning] {
            #expect(!PostTaskStatusClear.shouldIdleAfterExplain(
                alwaysOn: false, listening: false, conversationActive: false, activity: activity))
            #expect(!PostTaskStatusClear.shouldIdleAfterExplain(
                alwaysOn: true, listening: false, conversationActive: false, activity: activity))
            #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(
                alwaysOn: false, listening: false, activity: activity))
        }
        #expect(PostTaskStatusClear.shouldClearPlayingWithZeus(
            alwaysOn: false, listening: false, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(
            alwaysOn: true, listening: false, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(
            alwaysOn: false, listening: true, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(
            alwaysOn: false, listening: false, activity: .thinking))
        #expect(PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: false, listening: false, conversationActive: false, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: false, listening: true, conversationActive: false, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: false, listening: false, conversationActive: true, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: true, listening: false, conversationActive: true, activity: .pointing))
        #expect(PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: true, listening: false, conversationActive: false, activity: .following))
        #expect(PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: false, listening: false, conversationActive: false, activity: .thinking))
    }
}

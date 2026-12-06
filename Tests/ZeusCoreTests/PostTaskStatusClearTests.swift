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
    }

    @Test func playingWithZeusClearsWhenAlwaysOnIsOff() {
        #expect(PostTaskStatusClear.dismissSeconds == 3)
        #expect(PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .pointing))
        #expect(PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .following))
        #expect(PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .returning))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: true, listening: false, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: true, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .flying))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .thinking))
        #expect(!PostTaskStatusClear.shouldClearPlayingWithZeus(alwaysOn: false, listening: false, activity: .listening))
    }

    @Test func aFlyingGuideIsNotIdledWhenExplainFinishes() {
        #expect(!PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: false, listening: false, conversationActive: false, activity: .flying))
        #expect(!PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: true, listening: false, conversationActive: false, activity: .flying))
        #expect(!PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: false, listening: true, conversationActive: false, activity: .flying))
        #expect(PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: false, listening: false, conversationActive: false, activity: .pointing))
        #expect(PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: true, listening: false, conversationActive: false, activity: .following))
        #expect(!PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: true, listening: false, conversationActive: true, activity: .pointing))
        #expect(!PostTaskStatusClear.shouldIdleAfterExplain(
            alwaysOn: false, listening: true, conversationActive: false, activity: .pointing))
    }
}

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

    @Test func aFinishedTaskClearsPlayingChromeAndStopsTheMicFlash() {
        #expect(PostTaskStatusClear.clearsPointingChromeWhenFinished)
        #expect(PostTaskStatusClear.shouldHideCaption(listening: false))
        #expect(PostTaskStatusClear.shouldHideCaption(listening: true))
        #expect(PostTaskStatusClear.keepsCompanion(conversationActive: true, listening: false))
        #expect(PostTaskStatusClear.keepsCompanion(conversationActive: false, listening: true))
        #expect(!PostTaskStatusClear.keepsCompanion(conversationActive: false, listening: false))
        #expect(PostTaskStatusClear.shouldStopMicrophoneFlash(listening: false))
        #expect(!PostTaskStatusClear.shouldStopMicrophoneFlash(listening: true))
        #expect(!PostTaskStatusClear.microphoneFlashes(listening: false, level: 0.9))
        #expect(!PostTaskStatusClear.microphoneFlashes(listening: true, level: 0))
        #expect(!PostTaskStatusClear.microphoneFlashes(listening: true, level: -0.2))
        #expect(!PostTaskStatusClear.microphoneFlashes(listening: true, level: .nan))
        #expect(!PostTaskStatusClear.microphoneFlashes(listening: true, level: .infinity))
        #expect(!PostTaskStatusClear.microphoneFlashes(listening: true, level: PostTaskStatusClear.microphoneQuiet))
        #expect(PostTaskStatusClear.microphoneFlashes(listening: true, level: 0.2))
        #expect(PostTaskStatusClear.microphoneBarScale(listening: true, level: 0.2) == 0.2)
        #expect(PostTaskStatusClear.microphoneBarScale(listening: true, level: 4) == 1)
        #expect(PostTaskStatusClear.microphoneBarScale(listening: true, level: 0) == nil)
        #expect(PostTaskStatusClear.microphoneBarScale(listening: false, level: 0.8) == nil)
        #expect(PostTaskStatusClear.microphoneBarScale(listening: true, level: .nan) == nil)
    }
}

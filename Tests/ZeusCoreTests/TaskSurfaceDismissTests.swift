import Testing
@testable import ZeusCore

@Suite struct TaskSurfaceDismissTests {
    @Test func boltOffDismissesZeusAndChatAfterThreeSeconds() {
        #expect(TaskSurfaceDismiss.seconds == 3)
        #expect(TaskSurfaceDismiss.seconds == ChatDismiss.seconds)
        #expect(TaskSurfaceDismiss.shouldAutoDismiss(boltInNotch: false))
        #expect(!TaskSurfaceDismiss.shouldAutoDismiss(boltInNotch: true))
        #expect(TaskSurfaceDismiss.captionSeconds(boltInNotch: false) == 3)
        #expect(TaskSurfaceDismiss.captionSeconds(boltInNotch: true) == 4.5)
    }
}

@Suite struct VoiceOutputRestoreTests {
    @Test func aRouteChangeRewiresTheSpokenChain() {
        #expect(VoiceOutputRestore.rewiresAfterConfigurationChange)
    }
}

@Suite struct MurmurHoldCueTests {
    @Test func holdCommandPlaysClassicFilesAndLeavesTheVolumeHUDAlone() {
        #expect(MurmurHoldCue.playsClassicFiles(.holdToSpeak))
        #expect(!MurmurHoldCue.playsPageCue(.holdToSpeak))
        #expect(!MurmurHoldCue.opensVolumeHUD)
        for behavior in DictationBehavior.allCases where behavior != .holdToSpeak {
            #expect(MurmurHoldCue.playsPageCue(behavior))
            #expect(!MurmurHoldCue.playsClassicFiles(behavior))
        }
    }

    @Test func dictationHoldAndPushToTalkShareTheClassicCue() {
        let hold = MurmurHoldCue.Lane.dictation(.holdToSpeak)
        let talk = MurmurHoldCue.Lane.pushToTalk
        #expect(MurmurHoldCue.opening(hold) == [.classicStart])
        #expect(MurmurHoldCue.opening(talk) == MurmurHoldCue.opening(hold))
        #expect(MurmurHoldCue.closing(talk) == [.classicEnd])
        #expect(MurmurHoldCue.closing(hold) == MurmurHoldCue.closing(talk))
        #expect(!MurmurHoldCue.playsPageCue(talk))
        #expect(MurmurHoldCue.playsPageCue(hold) == MurmurHoldCue.playsPageCue(talk))
        #expect(!MurmurHoldCue.opensVolumeHUD)
        #expect(MurmurHoldCue.opening(.dictation(.pressToToggle)).isEmpty)
        #expect(MurmurHoldCue.closing(.dictation(.pressToToggle)).isEmpty)
        #expect(MurmurHoldCue.playsPageCue(.pressToToggle))
    }
}

@Suite struct NotchMorePressTests {
    @Test func aBlockingMenuPressShowsOnTheNextTurn() {
        #expect(NotchMorePress.cannotComplete == -25204)
        #expect(NotchMorePress.showsOnNextTurn())
        #expect(NotchMorePress.showsOnNextTurn(blockingError: -25204))
        #expect(!NotchMorePress.showsOnNextTurn(blockingError: 0))
    }
}

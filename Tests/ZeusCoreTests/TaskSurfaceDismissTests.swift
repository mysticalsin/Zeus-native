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
}

@Suite struct NotchMorePressTests {
    @Test func aBlockingMenuPressShowsOnTheNextTurn() {
        #expect(NotchMorePress.cannotComplete == -25204)
        #expect(NotchMorePress.showsOnNextTurn())
        #expect(NotchMorePress.showsOnNextTurn(blockingError: -25204))
        #expect(!NotchMorePress.showsOnNextTurn(blockingError: 0))
    }
}

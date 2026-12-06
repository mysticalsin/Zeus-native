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

    @Test func holdCommandPlaysSuperwhisperCueWhenListeningStarts() {
        #expect(MurmurHoldCue.sound(commandHold: true, at: .keyDown) == .silent)
        #expect(MurmurHoldCue.sound(commandHold: true, at: .listeningStarts) == .classic(.start))
        #expect(MurmurHoldCue.classicFile(.start) == "StartClassic.m4a")
        #expect(TalkCueFiles.startFileName == "StartClassic.m4a")
        #expect(TalkCueFiles.startPath == "/Applications/superwhisper.app/Contents/Resources/StartClassic.m4a")
        #expect(MurmurHoldCue.sound(commandHold: true, at: .listeningEnds) == .classic(.end))
        #expect(MurmurHoldCue.classicFile(.end) == "StopClassic.m4a")
        #expect(TalkCueFiles.endPath == "/Applications/superwhisper.app/Contents/Resources/StopClassic.m4a")
        #expect(MurmurHoldCue.sound(commandHold: true, at: .cancelledAfterListening) == .classic(.end))
        #expect(MurmurHoldCue.sound(commandHold: true, at: .startRefused) == .silent)
        #expect(MurmurHoldCue.sound(commandHold: false, at: .keyDown) == .silent)
        #expect(MurmurHoldCue.sound(commandHold: false, at: .listeningStarts) == .page)
        #expect(MurmurHoldCue.sound(commandHold: false, at: .listeningEnds) == .page)
        #expect(MurmurHoldCue.sound(commandHold: false, at: .startRefused) == .page)
        #expect(!MurmurHoldCue.opensVolumeHUD)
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

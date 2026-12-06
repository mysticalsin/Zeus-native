import Foundation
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

    @Test func holdCommandListenStartPlaysTheBundledMurmurSound() throws {
        let bundled = TalkCueFiles.productSoundsFile(.start)
        #expect(bundled.hasSuffix("/Sources/Zeus/Sounds/StartClassic.m4a"))
        let stop = TalkCueFiles.productSoundsFile(.end)
        #expect(stop.hasSuffix("/Sources/Zeus/Sounds/StopClassic.m4a"))
        let candidates = TalkCueFiles.candidates(.start)
        #expect(candidates.contains(bundled))
        let bundleIndex = try #require(candidates.firstIndex(of: bundled))
        let installIndex = try #require(candidates.firstIndex(of: TalkCueFiles.startPath))
        #expect(bundleIndex < installIndex)
        let onlyBundled = MurmurHoldCue.listenStartFile { $0 == bundled }
        #expect(onlyBundled == .file(bundled))
        let onDisk = MurmurHoldCue.listenStartFile { FileManager.default.isReadableFile(atPath: $0) }
        guard case .file(let played) = onDisk else {
            Issue.record("listen start did not resolve a file: \(onDisk)")
            return
        }
        #expect(played == bundled || played.hasSuffix("/Sounds/StartClassic.m4a"))
        let bytes = try Data(contentsOf: URL(fileURLWithPath: played))
        #expect(bytes.count > 1000)
        #expect(bytes.prefix(64).range(of: Data("ftyp".utf8)) != nil)
        #expect(MurmurHoldCue.sound(for: .start, classicFiles: true) == .classic(.start))
        #expect(MurmurHoldCue.sound(for: .stop, classicFiles: true) == .classic(.end))
        #expect(MurmurHoldCue.sound(for: .cancel, classicFiles: true) == .classic(.end))
        #expect(MurmurHoldCue.sound(for: .start, classicFiles: false) == .page(.start))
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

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
        let rate = 44_100
        var quiet = [Float](repeating: 0, count: Int(1.16 * Double(rate)))
        writeBlip(into: &quiet, at: 0.04, peak: 0.052, rate: rate)
        writeBlip(into: &quiet, at: 0.18, peak: 0.028, rate: rate)
        let shaped = MurmurHoldPolish.shape(quiet, sampleRate: rate)
        let peak = shaped.map { abs($0) }.max() ?? 0
        #expect(peak >= MurmurHoldPolish.targetPeak - 0.002)
        #expect(peak <= MurmurHoldPolish.targetPeak + 0.002)
        #expect(Double(shaped.count) / Double(rate) < 0.40)
        #expect(Double(shaped.count) / Double(rate) > 0.05)
        #expect(shaped.first == Float(0))
        #expect(shaped.last == Float(0))

        let open = MurmurHoldCue.play(phase: .start, classicFiles: true, dictationSounds: true,
                                       soundsOn: true, meeting: false, muted: false, styleIsNone: false,
                                       volumePercent: 70)
        #expect(open == .classic(.start, volumePercent: 70))
        let released = MurmurHoldCue.play(phase: .stop, classicFiles: true, dictationSounds: true,
                                           soundsOn: true, meeting: false, muted: false, styleIsNone: false,
                                           volumePercent: 140)
        #expect(released == .classic(.end, volumePercent: 100))
        #expect(MurmurHoldCue.audible(released, startAlreadyPlayed: false) == .silent)
        #expect(MurmurHoldCue.audible(released, startAlreadyPlayed: true) == released)
        #expect(MurmurHoldCue.play(phase: .start, classicFiles: false, dictationSounds: true,
                                    soundsOn: true, meeting: false, muted: false, styleIsNone: false,
                                    volumePercent: 70) == .page)
        for silenced in [
            MurmurHoldCue.play(phase: .start, classicFiles: true, dictationSounds: false,
                               soundsOn: true, meeting: false, muted: false, styleIsNone: false, volumePercent: 70),
            MurmurHoldCue.play(phase: .start, classicFiles: true, dictationSounds: true,
                               soundsOn: false, meeting: false, muted: false, styleIsNone: false, volumePercent: 70),
            MurmurHoldCue.play(phase: .start, classicFiles: true, dictationSounds: true,
                               soundsOn: true, meeting: true, muted: false, styleIsNone: false, volumePercent: 70),
            MurmurHoldCue.play(phase: .start, classicFiles: true, dictationSounds: true,
                               soundsOn: true, meeting: false, muted: true, styleIsNone: false, volumePercent: 70),
            MurmurHoldCue.play(phase: .start, classicFiles: true, dictationSounds: true,
                               soundsOn: true, meeting: false, muted: false, styleIsNone: true, volumePercent: 70),
        ] {
            #expect(silenced == .silent)
        }
        #expect(!MurmurHoldCue.opensVolumeHUD)
    }

    @Test func aHotOrNearSilentHoldCueStaysWithinTheLevelCap() {
        let rate = 44_100
        var hot = [Float](repeating: 0, count: 8_000)
        for index in 2_000..<6_000 { hot[index] = 0.2 }
        hot[4_000] = 0.9
        let hotPeak = MurmurHoldPolish.shape(hot, sampleRate: rate).map { abs($0) }.max() ?? 0
        #expect(abs(hotPeak - MurmurHoldPolish.targetPeak) < 0.002)

        var whisper = [Float](repeating: 0, count: rate)
        for index in 8_000..<12_000 { whisper[index] = MurmurHoldPolish.audibleFloor }
        let whisperPeak = MurmurHoldPolish.shape(whisper, sampleRate: rate).map { abs($0) }.max() ?? 0
        let capped = MurmurHoldPolish.audibleFloor * MurmurHoldPolish.maxGain
        #expect(whisperPeak <= capped + 0.002)
        #expect(whisperPeak < MurmurHoldPolish.targetPeak)

        #expect(MurmurHoldPolish.shape([], sampleRate: rate).isEmpty)
        #expect(MurmurHoldPolish.shape([0, 0.001], sampleRate: rate).isEmpty)
        #expect(MurmurHoldPolish.shape([0.2], sampleRate: 0).isEmpty)
        let cleaned = MurmurHoldPolish.shape([.nan, 0.2, .infinity, 0.2], sampleRate: rate)
        let allFinite = cleaned.allSatisfy(\.isFinite)
        #expect(allFinite)
    }

    private func writeBlip(into samples: inout [Float], at seconds: Double, peak: Float, rate: Int) {
        let center = Int(seconds * Double(rate))
        let half = Int(0.02 * Double(rate))
        for index in (center - half)...(center + half) where samples.indices.contains(index) {
            let progress = Double(index - (center - half)) / Double(half * 2)
            samples[index] = Float(sin(progress * Double.pi)) * peak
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

import Foundation
import Testing
@testable import ZeusCore

@Suite struct MurmurHoldPolishTests {
    @Test func holdCommandCuePolishPassTwoClosesAShortPair() throws {
        let bundled = TalkCueFiles.productSoundsFile(.start)
        #expect(bundled.hasSuffix("/Sources/Zeus/Sounds/StartClassic.m4a"))
        let stop = TalkCueFiles.productSoundsFile(.end)
        #expect(stop.hasSuffix("/Sources/Zeus/Sounds/StopClassic.m4a"))
        let candidates = TalkCueFiles.candidates(.start)
        let bundleIndex = try #require(candidates.firstIndex(of: bundled))
        let installIndex = try #require(candidates.firstIndex(of: TalkCueFiles.startPath))
        #expect(bundleIndex < installIndex)
        #expect(MurmurHoldCue.listenStartFile(readable: { $0 == bundled }) == .file(bundled))
        let onDisk = MurmurHoldCue.listenStartFile(readable: { FileManager.default.isReadableFile(atPath: $0) })
        if case .file(let played) = onDisk, played == bundled || played.hasSuffix("/Sounds/StartClassic.m4a") {
            let bytes = try Data(contentsOf: URL(fileURLWithPath: played))
            let marker = Data("ftyp".utf8)
            #expect(bytes.count > 1000)
            #expect(bytes.prefix(64).range(of: marker) != nil)
        }

        let rate = 44_100
        var quiet = [Float](repeating: 0, count: Int(1.16 * Double(rate)))
        writeBlip(into: &quiet, at: 0.03, peak: 0.052, rate: rate)
        writeBlip(into: &quiet, at: 0.16, peak: 0.028, rate: rate)
        let shaped = MurmurHoldPolish.shape(quiet, sampleRate: rate)
        let peak = shaped.map { abs($0) }.max() ?? 0
        #expect(abs(peak - MurmurHoldPolish.targetPeak) < 0.002)
        let seconds = Double(shaped.count) / Double(rate)
        #expect(seconds < MurmurHoldPolish.maxSeconds)
        #expect(seconds > 0.10)
        #expect(shaped.first == Float(0))
        #expect(shaped.last == Float(0))

        var hold = MurmurHoldLatch()
        hold.arm(classicFiles: true)
        let open = hold.resolve(phase: .start, volumePercent: 70, reduceMotion: true)
        #expect(open == .classic(.start, volumePercent: 70, cutsTheOther: true))
        hold.note(open, played: true)
        let again = hold.resolve(phase: .start, volumePercent: 70)
        #expect(again == .silent)
        let released = hold.resolve(phase: .stop, volumePercent: 140, reduceMotion: false)
        #expect(released == .classic(.end, volumePercent: 100, cutsTheOther: true))
        #expect(hold.resolve(phase: .cancel) == .silent)

        var refused = MurmurHoldLatch()
        refused.arm(classicFiles: true)
        let missed = refused.resolve(phase: .start)
        refused.note(missed, played: false)
        #expect(refused.resolve(phase: .stop) == .silent)
        #expect(refused.resolve(phase: .cancel) == .silent)

        var page = MurmurHoldLatch()
        page.arm(classicFiles: false)
        #expect(page.resolve(phase: .start) == .page(.start))
        #expect(page.resolve(phase: .stop) == .page(.stop))

        for silenced in [
            silencedHold(dictationSounds: false),
            silencedHold(soundsOn: false),
            silencedHold(meeting: true),
            silencedHold(muted: true),
            silencedHold(styleIsNone: true),
        ] {
            #expect(silenced == .silent)
        }
        #expect(!MurmurHoldCue.opensVolumeHUD)
        #expect(MurmurHoldCue.playsClassicFiles(.holdToSpeak))
        #expect(MurmurHoldCue.playsPageCue(.pressToToggle))
    }

    @Test func aBiasOrALongTailDoesNotSetTheHoldCue() {
        let rate = 44_100
        let bias = [Float](repeating: 0.02, count: rate)
        #expect(MurmurHoldPolish.shape(bias, sampleRate: rate).isEmpty)

        var lifted = [Float](repeating: 0.02, count: rate / 5)
        writeBlip(into: &lifted, at: 0.04, peak: 0.05, rate: rate)
        let liftedPeak = MurmurHoldPolish.shape(lifted, sampleRate: rate).map { abs($0) }.max() ?? 0
        #expect(abs(liftedPeak - MurmurHoldPolish.targetPeak) < 0.002)

        var long = [Float](repeating: 0, count: rate * 2)
        for index in long.indices {
            long[index] = 0.4 * sin(Float(index) * 2 * .pi * 440 / Float(rate))
        }
        let trimmed = MurmurHoldPolish.shape(long, sampleRate: rate)
        #expect(Double(trimmed.count) / Double(rate) <= MurmurHoldPolish.maxSeconds + 0.001)
        let hotPeak = trimmed.map { abs($0) }.max() ?? 0
        #expect(abs(hotPeak - MurmurHoldPolish.targetPeak) < 0.002)

        var whisper = [Float](repeating: 0, count: rate)
        let whisperLevel = MurmurHoldPolish.audibleFloor * 1.25
        for index in whisper.indices {
            whisper[index] = whisperLevel * sin(Float(index) * 2 * .pi * 880 / Float(rate))
        }
        let whisperPeak = MurmurHoldPolish.shape(whisper, sampleRate: rate).map { abs($0) }.max() ?? 0
        #expect(whisperPeak <= whisperLevel * MurmurHoldPolish.maxGain + 0.004)
        #expect(whisperPeak < MurmurHoldPolish.targetPeak)

        #expect(MurmurHoldPolish.shape([], sampleRate: rate).isEmpty)
        #expect(MurmurHoldPolish.shape([0, 0.001], sampleRate: rate).isEmpty)
        #expect(MurmurHoldPolish.shape([0.2], sampleRate: 0).isEmpty)
        let cleaned = MurmurHoldPolish.shape([.nan, 0.2, .infinity, 0.2], sampleRate: rate)
        #expect(cleaned.allSatisfy { $0.isFinite })
    }

    private func silencedHold(
        dictationSounds: Bool = true,
        soundsOn: Bool = true,
        meeting: Bool = false,
        muted: Bool = false,
        styleIsNone: Bool = false
    ) -> MurmurHoldPlay {
        var hold = MurmurHoldLatch()
        hold.arm(classicFiles: true)
        return hold.resolve(phase: .start, dictationSounds: dictationSounds, soundsOn: soundsOn,
                            meeting: meeting, muted: muted, styleIsNone: styleIsNone)
    }

    private func writeBlip(into samples: inout [Float], at seconds: Double, peak: Float, rate: Int) {
        let center = Int(seconds * Double(rate))
        let half = Int(0.02 * Double(rate))
        for index in (center - half)...(center + half) where samples.indices.contains(index) {
            let progress = Double(index - (center - half)) / Double(max(1, half * 2))
            let tone = Float(sin(progress * Double.pi)) * peak
            samples[index] += tone
        }
    }
}

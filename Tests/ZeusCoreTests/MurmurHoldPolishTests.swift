import Foundation
import Testing
@testable import ZeusCore

@Suite struct MurmurHoldPolishTests {
    @Test func holdCommandKeepsTheSuperwhisperImageWhenListeningStarts() throws {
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
            #expect(bytes.count > 1000)
            #expect(bytes.prefix(64).range(of: Data("ftyp".utf8)) != nil)
            // The checkout file is stereo. A mono mix is not the Superwhisper image.
            #expect(MurmurHoldMedia.channelCount(bytes) == 2)
            let stopBytes = try Data(contentsOf: URL(fileURLWithPath: TalkCueFiles.productSoundsFile(.end)))
            #expect(MurmurHoldMedia.channelCount(stopBytes) == 2)
        }

        let rate = 44_100
        // Opposed onset: the two ears cancel if they are summed. A later note lives on the right only.
        let left = blip(count: rate, at: 0.05, peak: 0.05, rate: rate)
        var right = blip(count: rate, at: 0.05, peak: -0.05, rate: rate)
        add(blip(count: rate, at: 0.15, peak: 0.025, rate: rate), into: &right)
        let image = MurmurHoldPolish.shape(channels: [left, right], sampleRate: rate)
        #expect(image.earsDiffer)
        #expect(abs(image.peak - MurmurHoldPolish.targetPeak) < 0.002)
        let seconds = Double(image.frameCount) / Double(rate)
        #expect(seconds > 0.10)
        #expect(seconds <= MurmurHoldPolish.maxSeconds + 0.001)
        #expect(image.left.first == 0)
        #expect(image.right.first == 0)
        #expect(image.left.last == 0)
        #expect(image.right.last == 0)
        #expect(zip(image.left, image.right).contains { $0 > 0.10 && $1 < -0.10 })
        let leftAt = image.left.enumerated().max { abs($0.element) < abs($1.element) }?.offset ?? 0
        let rightAt = image.right.enumerated().max { $0.element < $1.element }?.offset ?? 0
        #expect(rightAt > leftAt)
        #expect(image.right[rightAt] > 0.08)
        #expect(abs(image.left[rightAt]) < image.right[rightAt] * 0.5)

        let centered = MurmurHoldPolish.shape(channels: [left], sampleRate: rate)
        #expect(!centered.earsDiffer)
        #expect(centered.frameCount == centered.left.count)
        #expect(abs(centered.peak - MurmurHoldPolish.targetPeak) < 0.002)

        let wav = image.wav()
        #expect(wav.count > 44)
        #expect(wav[22] == 2)
        #expect(wav[23] == 0)

        var hold = MurmurHoldLatch()
        hold.arm(classicFiles: true)
        let open = hold.resolve(phase: .start, volumePercent: 70, reduceMotion: true)
        #expect(open == .classic(.start, volumePercent: 70, cutsTheOther: true))
        hold.note(open, played: true)
        #expect(hold.resolve(phase: .start, volumePercent: 70) == .silent)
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

    @Test func aBiasOrALongTailDoesNotSetTheListenCue() {
        let rate = 44_100
        let bias = [Float](repeating: 0.02, count: rate)
        #expect(MurmurHoldPolish.shape(left: bias, right: bias, sampleRate: rate).frameCount == 0)

        var lifted = [Float](repeating: 0.02, count: rate / 5)
        add(blip(count: lifted.count, at: 0.04, peak: 0.05, rate: rate), into: &lifted)
        let liftedFrames = MurmurHoldPolish.shape(left: lifted, right: lifted, sampleRate: rate)
        #expect(abs(liftedFrames.peak - MurmurHoldPolish.targetPeak) < 0.002)

        var long = [Float](repeating: 0, count: rate * 2)
        for index in long.indices {
            long[index] = 0.4 * sin(Float(index) * 2 * .pi * 440 / Float(rate))
        }
        let trimmed = MurmurHoldPolish.shape(channels: [long, long], sampleRate: rate)
        #expect(Double(trimmed.frameCount) / Double(rate) <= MurmurHoldPolish.maxSeconds + 0.001)
        #expect(abs(trimmed.peak - MurmurHoldPolish.targetPeak) < 0.002)
        #expect(!trimmed.earsDiffer)

        let whisperLevel = MurmurHoldPolish.audibleFloor * 1.25
        var whisper = [Float](repeating: 0, count: rate)
        for index in whisper.indices {
            whisper[index] = whisperLevel * sin(Float(index) * 2 * .pi * 880 / Float(rate))
        }
        let whisperPeak = MurmurHoldPolish.shape(left: whisper, right: whisper, sampleRate: rate).peak
        #expect(whisperPeak <= whisperLevel * MurmurHoldPolish.maxGain + 0.004)
        #expect(whisperPeak < MurmurHoldPolish.targetPeak)

        #expect(MurmurHoldPolish.shape(channels: [], sampleRate: rate).frameCount == 0)
        #expect(MurmurHoldPolish.shape(left: [0, 0.001], right: [0, 0.001], sampleRate: rate).frameCount == 0)
        #expect(MurmurHoldPolish.shape(left: [0.2], right: [0.2], sampleRate: 0).frameCount == 0)
        let cleaned = MurmurHoldPolish.shape(left: [.nan, 0.2, .infinity, 0.2], right: [.nan, 0.2, .infinity, 0.2], sampleRate: rate)
        #expect(cleaned.left.allSatisfy { $0.isFinite })
        #expect(cleaned.right.allSatisfy { $0.isFinite })
        #expect(MurmurHoldMedia.channelCount(Data()) == nil)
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

    private func blip(count: Int, at seconds: Double, peak: Float, rate: Int) -> [Float] {
        var samples = [Float](repeating: 0, count: count)
        let center = Int(seconds * Double(rate))
        let half = Int(0.02 * Double(rate))
        for index in (center - half)...(center + half) where samples.indices.contains(index) {
            let progress = Double(index - (center - half)) / Double(max(1, half * 2))
            samples[index] += Float(sin(progress * Double.pi)) * peak
        }
        return samples
    }

    private func add(_ extra: [Float], into samples: inout [Float]) {
        for index in samples.indices where extra.indices.contains(index) {
            samples[index] += extra[index]
        }
    }
}

import Foundation
import Testing
@testable import ZeusCore

@Suite("Murmur hold cue polish, pass 4")
struct MurmurHoldCuePolishTests {
    private let rate = 44_100.0

    @Test func holdCommandCuePolishPassFourPlaysAtTheMicrophone() {
        let hold = request()
        #expect(MurmurHoldCuePolish.keyDown(hold) == .preload)
        #expect(MurmurHoldCuePolish.keyDown(request(behavior: .pressToToggle)) == .silent)
        #expect(MurmurHoldCuePolish.atMicrophone(hold, willOpen: true) == .start)
        #expect(MurmurHoldCuePolish.atMicrophone(hold, willOpen: false) == .silent)
        #expect(MurmurHoldCuePolish.atMicrophone(request(reduceMotion: true), willOpen: true) == .start)
        #expect(MurmurHoldCuePolish.afterListening(hold, startBegan: true) == .stop)
        #expect(MurmurHoldCuePolish.afterListening(hold, startBegan: false) == .silent)
        #expect(MurmurHoldCuePolish.afterListening(request(behavior: .pressToToggle), startBegan: true) == .silent)

        for quiet in [
            request(dictationSounds: false),
            request(soundFeedback: false),
            request(meeting: true),
            request(muted: true),
            request(styleIsNone: true),
        ] {
            #expect(MurmurHoldCuePolish.atMicrophone(quiet, willOpen: true) == .silent)
            #expect(MurmurHoldCuePolish.afterListening(quiet, startBegan: true) == .silent)
        }

        #expect(TalkCueFiles.startFileName == "StartClassic.m4a")
        #expect(TalkCueFiles.endFileName == "StopClassic.m4a")
        #expect(MurmurHoldCue.playsClassicFiles(.holdToSpeak))
        #expect(!MurmurHoldCue.playsPageCue(.holdToSpeak))
        #expect(MurmurHoldCue.playsPageCue(.pressToToggle))
        #expect(!MurmurHoldCue.playsClassicFiles(.pressToToggle))
        #expect(!MurmurHoldCue.opensVolumeHUD)
        #expect(MurmurHoldCuePolish.playbackGain(percent: 70) == Float(0.7))
        #expect(MurmurHoldCuePolish.playbackGain(percent: 0) == 0)
        #expect(MurmurHoldCuePolish.playbackGain(percent: 140) == 1)
    }

    @Test func aQuietOrLongClassicFileStaysShortOfTheCrystalChime() {
        let padded = burst(amplitude: 0.05, seconds: 0.10, lead: 0.50, total: 1.16)
        let shaped = MurmurHoldCuePolish.shape(padded, sampleRate: rate)
        let seconds = Double(shaped.count) / rate
        #expect(seconds < 0.20)
        #expect(seconds <= MurmurHoldCuePolish.crystalSeconds)
        #expect(abs(peak(shaped) - MurmurHoldCuePolish.crystalPeak) < 0.001)
        #expect(shaped.first == 0)
        #expect(shaped.last == 0)

        let quiet = MurmurHoldCuePolish.shape(burst(amplitude: 0.01, seconds: 0.20, lead: 0, total: 0.20), sampleRate: rate)
        let quietPeak = peak(quiet)
        #expect(abs(quietPeak - 0.06) < 0.002)
        #expect(quietPeak < MurmurHoldCuePolish.crystalPeak)

        let long = MurmurHoldCuePolish.shape(burst(amplitude: 0.5, seconds: 1, lead: 0, total: 1), sampleRate: rate)
        #expect(Double(long.count) / rate <= MurmurHoldCuePolish.crystalSeconds + 1 / rate)
        #expect(abs(peak(long) - MurmurHoldCuePolish.crystalPeak) < 0.001)

        #expect(MurmurHoldCuePolish.shape(Array(repeating: 0.2, count: 8_000), sampleRate: rate).isEmpty)
        #expect(MurmurHoldCuePolish.shape([], sampleRate: rate).isEmpty)

        let down = MurmurHoldCuePolish.downmix(planar: [
            Array(repeating: 0.2, count: 8),
            Array(repeating: 0, count: 8),
        ])
        #expect(down.allSatisfy { abs($0 - 0.1) < 0.000_1 })

        let wav = MurmurHoldCuePolish.wav(shaped, sampleRate: rate)
        #expect(wav?.prefix(4) == Data("RIFF".utf8))
        #expect(wav?.count == 44 + shaped.count * 2)
    }

    @Test func aReleaseDuringTheStartCueFadesInsteadOfClicking() {
        let start = [Float](repeating: 0.5, count: 2_000)
        let stop = [Float](repeating: -0.5, count: 2_000)
        let mixed = MurmurHoldCuePolish.handoff(start: start, played: 100, stop: stop, sampleRate: rate)
        #expect(mixed.first == 0.5)
        #expect(mixed.last == -0.5)
        var worst: Float = 0
        for index in 1..<mixed.count {
            worst = max(worst, abs(mixed[index] - mixed[index - 1]))
        }
        #expect(worst < 0.01)
        #expect(MurmurHoldCuePolish.handoff(start: start, played: start.count, stop: stop, sampleRate: rate) == stop)
        let faded = MurmurHoldCuePolish.handoff(start: start, played: 100, stop: [], sampleRate: rate)
        #expect(faded.first == 0.5)
        #expect(faded.last == 0)
    }

    private func request(behavior: DictationBehavior = .holdToSpeak, dictationSounds: Bool = true,
                         soundFeedback: Bool = true, meeting: Bool = false, muted: Bool = false,
                         styleIsNone: Bool = false, reduceMotion: Bool = false) -> MurmurHoldCueRequest {
        MurmurHoldCueRequest(behavior: behavior, dictationSounds: dictationSounds, soundFeedback: soundFeedback,
                             meeting: meeting, muted: muted, styleIsNone: styleIsNone, reduceMotion: reduceMotion)
    }

    /// A full-scale burst with a near-zero mean, so the shaper's bias removal leaves the gesture in place.
    private func burst(amplitude: Float, seconds: Double, lead: Double, total: Double) -> [Float] {
        let count = Int(total * rate)
        let start = Int(lead * rate)
        let body = Int(seconds * rate)
        return (0..<count).map { index in
            guard index >= start, index < start + body else { return 0 }
            return index.isMultiple(of: 2) ? amplitude : -amplitude
        }
    }

    private func peak(_ samples: [Float]) -> Float {
        samples.map { abs($0) }.max() ?? 0
    }
}

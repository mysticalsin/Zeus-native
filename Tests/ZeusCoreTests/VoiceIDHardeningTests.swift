import Foundation
import Testing
@testable import ZeusCore

@Suite("Voice ID hardening")
struct VoiceIDHardeningTests {
    private static let rate = 16_000

    private static func sine(_ seconds: Double, hz: Double = 220, amplitude: Float = 0.08) -> [Float] {
        (0..<Int(seconds * Double(rate))).map { i in
            amplitude * Float(sin(2.0 * Double.pi * hz * Double(i) / Double(rate)))
        }
    }

    private static func axis(_ index: Int) -> [Float] {
        var v = [Float](repeating: 0, count: VoicePrint.dimension)
        v[index] = 1
        return v
    }

    @Test func speechSecondsRejectsDcOffsetAndBadSampleRateAndSurvivesClapSpike() {
        // Pure constant DC offset (broken/biased mic) must count as 0.0 s of speech under AC-RMS.
        let dcBias = [Float](repeating: 0.25, count: Self.rate * 2)
        #expect(SpeechSeconds.seconds(samples: dcBias) == 0)
        #expect(SpeechSeconds.voicedRange(samples: dcBias) == nil)

        // Invalid sample rates fail closed to 0 / nil.
        let speech = Self.sine(1.5)
        #expect(SpeechSeconds.seconds(samples: speech, sampleRate: 0) == 0)
        #expect(SpeechSeconds.seconds(samples: speech, sampleRate: 4_000) == 0)
        #expect(SpeechSeconds.voicedRange(samples: speech, sampleRate: 0) == nil)

        // Two loud 20 ms clap spikes (amplitude 1.0) inside moderate speech (0.06) must not swallow the speech.
        var withClaps = Self.sine(1.4, amplitude: 0.06)
        let frameLen = Int(0.02 * Double(Self.rate))
        for offset in [0, frameLen * 20] {
            for i in 0..<frameLen {
                withClaps[offset + i] = Float(sin(2.0 * Double.pi * 1_000 * Double(i) / Double(Self.rate)))
            }
        }
        #expect(SpeechSeconds.seconds(samples: withClaps) >= 1.2)
    }

    @Test func voiceIDTrimExpandsShortVoicedStretchSymmetricallyAndRejectsBadSampleRate() {
        // 0.4 s voiced stretch surrounded by 1.0 s silence on both sides expands to 1.0 s (16_000 samples).
        let silence = [Float](repeating: 0, count: Self.rate)
        let shortPhrase = Self.sine(0.4, amplitude: 0.2)
        let clip = silence + shortPhrase + silence
        let trimmed = VoiceIDTrim.window(samples: clip, windowStart: nil, sampleRate: Self.rate)
        #expect(trimmed.count == Self.rate)
        #expect(VoiceIDTrim.window(samples: clip, windowStart: nil, sampleRate: 0).isEmpty)
    }

    @Test func voicePrintAndPolicyEnforceThresholdRange() throws {
        // Values outside VoiceIDPolicy.thresholdRange (0.4...0.5) are dropped to default.
        let lowPrint = try #require(VoicePrint(embedding: Self.axis(0), threshold: 0.2))
        let highPrint = try #require(VoicePrint(embedding: Self.axis(0), threshold: 0.85))
        let okPrint = try #require(VoicePrint(embedding: Self.axis(0), threshold: 0.44))
        #expect(lowPrint.threshold == nil)
        #expect(highPrint.threshold == nil)
        #expect(okPrint.threshold == 0.44)

        #expect(VoiceIDPolicy(threshold: 0.2).threshold == VoiceIDPolicy.defaultThreshold)
        #expect(VoiceIDPolicy(threshold: 0.85).threshold == VoiceIDPolicy.defaultThreshold)
        #expect(VoiceIDPolicy(threshold: 0.44).threshold == 0.44)
    }

    @Test func voiceEnrollmentPlanRejectsIdenticalReplayEmbeddings() {
        var replay = VoiceEnrollmentPlan()
        let clip = Self.sine(1.5, amplitude: 0.2)
        let identical = Self.axis(0)
        for _ in 0..<3 {
            #expect(replay.offer(samples: clip, embedding: identical) == .accepted)
        }
        #expect(replay.outcome == .inconsistent)
        #expect(replay.finish() == nil)

        // Even two identical embeddings plus one distinct neighbor must be rejected as a replay.
        var partialReplay = VoiceEnrollmentPlan()
        var distinct = Self.axis(0)
        distinct[0] = 0.9
        distinct[1] = 0.4358899
        #expect(partialReplay.offer(samples: clip, embedding: identical) == .accepted)
        #expect(partialReplay.offer(samples: clip, embedding: identical) == .accepted)
        #expect(partialReplay.offer(samples: clip, embedding: distinct) == .accepted)
        #expect(partialReplay.outcome == .inconsistent)
        #expect(partialReplay.finish() == nil)
    }
}

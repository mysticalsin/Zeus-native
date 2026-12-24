import Foundation
import Testing
@testable import ZeusCore

@Suite("Voice effect spec")
struct VoiceEffectSpecTests {
    private func decode(_ json: String) throws -> VoiceEffectSpec {
        try JSONDecoder().decode(VoiceEffectSpec.self, from: Data(json.utf8))
    }

    @Test func voiceEffectSpecClampsToSafeRanges() throws {
        let wild = try decode(#"""
        {"pitchCents":99999,"formantRatio":-3,"pace":50,
         "eq":[{"kind":"peak","frequencyHz":1,"gainDB":80,"q":0}],
         "compressor":{"thresholdDB":-500,"ratio":1000,"attackMs":0,"releaseMs":1e9,"makeupDB":90},
         "ringModulation":{"frequencyHz":1e9,"mix":1},
         "chorus":{"rateHz":0,"depthMs":900,"mix":1},
         "comb":{"delayMs":0,"feedback":5,"mix":1},
         "reverb":{"roomSize":9,"damping":-1,"mix":1},
         "limiter":{"ceilingDB":20}}
        """#)
        #expect(wild.pitchCents == 600 && wild.formantRatio == 0.7 && wild.pace == 1.3)
        #expect(wild.eq == [VoiceEQBand(kind: .peak, frequencyHz: 20, gainDB: 12, q: 0.1)])
        #expect(wild.compressor == VoiceCompressor(thresholdDB: -60, ratio: 20, attackMs: 0.1, releaseMs: 1000, makeupDB: 12))
        #expect(wild.ringModulation == VoiceRingModulation(frequencyHz: 2000, mix: 0.5))
        #expect(wild.chorus == VoiceChorus(rateHz: 0.05, depthMs: 10, mix: 0.5))
        #expect(wild.comb == VoiceComb(delayMs: 0.5, feedback: 0.7, mix: 0.5))
        #expect(wild.reverb == VoiceReverb(roomSize: 1, damping: 0, mix: 0.4))
        #expect(wild.limiter == VoiceLimiter(ceilingDB: -1))
    }

    @Test func voiceEffectSpecNeverKeepsNonFiniteOrTooManyBands() throws {
        let spec = VoiceEffectSpec(pitchCents: .nan, formantRatio: .infinity, pace: .nan,
                                   eq: Array(repeating: VoiceEQBand(kind: .peak, frequencyHz: .nan), count: 40))
        #expect(spec.pitchCents == 0 && spec.formantRatio == 1 && spec.pace == 1)
        #expect(spec.eq.count == VoiceEffectSpec.maximumEQBands)
        #expect(spec.eq[0].frequencyHz.isFinite)
        let band = #"{"kind":"peak","frequencyHz":100}"#
        let many = try decode(#"{"eq":[\#(Array(repeating: band, count: 40).joined(separator: ","))]}"#)
        #expect(many.eq.count == VoiceEffectSpec.maximumEQBands)
        #expect(throws: DecodingError.self) { try decode(#"{"pitchCents":"high"}"#) }
    }

    @Test func neutralEffectIsNeutral() throws {
        let neutral = VoiceEffectSpec.neutral
        #expect(neutral.isNeutral)
        #expect(neutral.pitchCents == 0 && neutral.formantRatio == 1 && neutral.pace == 1 && neutral.eq.isEmpty)
        #expect(neutral.compressor == nil && neutral.ringModulation == nil && neutral.chorus == nil)
        #expect(neutral.comb == nil && neutral.reverb == nil && neutral.limiter == nil)
        #expect(try decode("{}") == neutral)
        #expect(try JSONDecoder().decode(VoiceEffectSpec.self, from: JSONEncoder().encode(neutral)) == neutral)
        #expect(!VoiceEffectSpec(pitchCents: -100).isNeutral)
    }
}

import Foundation
import Testing
@testable import ZeusCore

@Suite("Scribe diarizer and voiceprint DSP hardening")
struct ScribeDiarizerHardeningTests {
    private struct SplitMix64 {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func nextUnitFloat() -> Float {
            let bits = next() >> 40
            return Float(bits) / Float(1 << 24)
        }
    }

    private func syntheticVoice(hz: Double, seconds: Double = 1.1, amplitude: Float = 0.2) -> [Float] {
        let count = Int(seconds * Double(ScribePCM.sampleRate))
        return (0..<count).map { index in
            let t = Double(index) / Double(ScribePCM.sampleRate)
            let fundamental = sin(2 * Double.pi * hz * t)
            let harmonic = 0.35 * sin(2 * Double.pi * hz * 2.0 * t)
            return Float(fundamental + harmonic) * amplitude
        }
    }

    private func basisVector(index: Int, scale: Float = 1) -> [Float] {
        var values = [Float](repeating: 0, count: ScribeVoiceEmbedding.wespeakerDimension)
        values[index % values.count] = scale
        return values
    }

    @Test func embeddingDistanceAndCentroidRejectNonFiniteAndLargeScaleOverflow() throws {
        // Large finite WeSpeaker vectors (~1e25) previously overflowed Float norm/dot to Inf/Inf = NaN,
        // causing max(0, 1 - NaN) == 0 and merging orthogonal speakers.
        let largeA = ScribeVoiceEmbedding(kind: .wespeaker, vector: basisVector(index: 0, scale: 1e25))
        let largeB = ScribeVoiceEmbedding(kind: .wespeaker, vector: basisVector(index: 1, scale: 1e25))
        let sameDistance = largeA.distance(to: largeA)
        let orthoDistance = largeA.distance(to: largeB)
        #expect(sameDistance.isFinite && sameDistance < 0.001)
        #expect(orthoDistance.isFinite && abs(orthoDistance - 1.0) < 0.001)

        // Non-finite vectors must never return NaN or false 0 distance.
        var poisoned = basisVector(index: 0, scale: 1)
        poisoned[7] = .nan
        let nanEmbedding = ScribeVoiceEmbedding(kind: .wespeaker, vector: poisoned)
        #expect(nanEmbedding.distance(to: largeA) == 1)
        #expect(largeA.distance(to: nanEmbedding) == 1)
        #expect(ScribeVoiceEmbedding.wespeaker(poisoned) == nil)

        var infVector = basisVector(index: 0, scale: 1)
        infVector[3] = .infinity
        let infEmbedding = ScribeVoiceEmbedding(kind: .wespeaker, vector: infVector)
        #expect(infEmbedding.distance(to: largeA) == 1)

        // Centroid rejects NaN/Inf weights, NaN/Inf vector components, and overflowing weight sums.
        let unitA = try #require(ScribeVoiceEmbedding.wespeaker(basisVector(index: 0, scale: 1)))
        let unitB = try #require(ScribeVoiceEmbedding.wespeaker(basisVector(index: 1, scale: 1)))
        #expect(ScribeEmbeddingMath.centroid(of: [(unitA, .nan), (unitB, 1.0)]) == nil)
        #expect(ScribeEmbeddingMath.centroid(of: [(unitA, .infinity), (unitB, 1.0)]) == nil)
        #expect(ScribeEmbeddingMath.centroid(of: [(nanEmbedding, 1.0), (unitB, 1.0)]) == nil)
        #expect(ScribeEmbeddingMath.centroid(of: [(unitA, Double.greatestFiniteMagnitude), (unitB, Double.greatestFiniteMagnitude)]) == nil)

        let validCentroid = try #require(ScribeEmbeddingMath.centroid(of: [(unitA, 1.0), (unitB, 1.0)]))
        #expect(validCentroid.vector.allSatisfy { $0.isFinite })
        #expect(abs(validCentroid.vector[0] - 0.5) < 0.001)
        #expect(abs(validCentroid.vector[1] - 0.5) < 0.001)
    }

    @Test func voiceprintAndDiarizerSurviveGlitchAudioAndPoisonedEmbeddings() throws {
        // Inject NaN and +/-Infinity glitches into voiced audio; ScribeVoiceprint.make must stay finite.
        var glitched = syntheticVoice(hz: 150)
        glitched[10] = .nan
        glitched[400] = .infinity
        glitched[1_200] = -.infinity
        glitched[2_000] = 1e30
        let printFromGlitched = try #require(ScribeVoiceprint.make(samples: glitched))
        #expect(printFromGlitched.vector.allSatisfy { $0.isFinite })
        #expect(printFromGlitched.distance(to: printFromGlitched) < 0.001)

        // All-non-finite audio must yield nil rather than a NaN voiceprint.
        let allNaN = [Float](repeating: .nan, count: ScribePCM.sampleRate)
        #expect(ScribeVoiceprint.make(samples: allNaN) == nil)
        let allInf = [Float](repeating: .infinity, count: ScribePCM.sampleRate)
        #expect(ScribeVoiceprint.make(samples: allInf) == nil)

        // Hand-built voiceprint distance rejects NaN vectors cleanly.
        let nanPrint = ScribeVoiceprint(vector: [Float](repeating: .nan, count: 31))
        #expect(nanPrint.distance(to: printFromGlitched) == 1)
        #expect(printFromGlitched.distance(to: nanPrint) == 1)

        // Diarizer sanitizes non-finite/non-positive thresholds and rejects poisoned embeddings in seed/assign/classify.
        var diarizer = ScribeDiarizer(threshold: .nan, maxSpeakers: 0, wespeakerThreshold: -.infinity)
        #expect(diarizer.threshold == ScribeDiarizer.defaultThreshold)
        #expect(diarizer.wespeakerThreshold == ScribeVoiceEmbedding.defaultThreshold(for: .wespeaker))
        #expect(diarizer.maxSpeakers == 1)

        let badWespeaker = ScribeVoiceEmbedding(kind: .wespeaker, vector: [Float](repeating: .nan, count: 256))
        let wrongDimWespeaker = ScribeVoiceEmbedding(kind: .wespeaker, vector: [1, 0, 0])
        let zeroWespeaker = ScribeVoiceEmbedding(kind: .wespeaker, vector: [Float](repeating: 0, count: 256))
        diarizer.seed(name: "Poison", embedding: badWespeaker)
        diarizer.seed(name: "Short", embedding: wrongDimWespeaker)
        diarizer.seed(name: "Silent", embedding: zeroWespeaker)
        #expect(diarizer.speakerCount == 0)
        #expect(diarizer.classify(source: .system, embedding: badWespeaker) == nil)
        #expect(diarizer.assign(source: .system, embedding: badWespeaker) == .participant("Speaker 1"))
        #expect(diarizer.speakerCount == 0)

        let clean = try #require(ScribeVoiceEmbedding.wespeaker(basisVector(index: 2, scale: 1)))
        let assigned = diarizer.assign(source: .microphone, embedding: clean)
        #expect(assigned == .you)
        #expect(diarizer.speakerCount == 1)
        #expect(diarizer.classify(source: .microphone, embedding: clean) == .you)
        #expect(diarizer.assign(source: .microphone, embedding: wrongDimWespeaker) == .you)
    }

    @Test func diarizerFuzzAcross500SeedsPreservesFiniteBoundedClusters() {
        var rng = SplitMix64(state: 0x5C1B_E001_5EED_CAFE)
        var diarizer = ScribeDiarizer(threshold: 0.25, maxSpeakers: 4, wespeakerThreshold: 0.5)

        var seededCount = 0
        for step in 0..<500 {
            let source: ScribeAudioSource = (rng.next() & 1) == 0 ? .microphone : .system
            let kindRoll = rng.next() % 5
            let embedding: ScribeVoiceEmbedding?
            switch kindRoll {
            case 0:
                // Valid WeSpeaker vector with wildly varying finite scale (1e-5 .. 1e24).
                let axis = Int(rng.next() % UInt64(ScribeVoiceEmbedding.wespeakerDimension))
                let expRoll = Int(rng.next() % 30) - 5
                let scale = Float(pow(10.0, Double(expRoll)))
                embedding = ScribeVoiceEmbedding(kind: .wespeaker, vector: basisVector(index: axis, scale: scale))
            case 1:
                // Poisoned WeSpeaker vector (NaN / Inf / wrong size).
                var vec = basisVector(index: step, scale: 1)
                if (rng.next() & 1) == 0 {
                    vec[Int(rng.next() % 256)] = (rng.next() & 2) == 0 ? .nan : .infinity
                } else {
                    vec = [1, 2, 3]
                }
                embedding = ScribeVoiceEmbedding(kind: .wespeaker, vector: vec)
            case 2:
                // Valid 31-dim hand-built voiceprint vector.
                let vec = (0..<31).map { _ in (rng.nextUnitFloat() - 0.5) * 2.0 }
                embedding = ScribeVoiceEmbedding(kind: .handBuilt, vector: vec)
            case 3:
                // Poisoned hand-built vector (NaN or empty).
                let vec: [Float] = (rng.next() & 1) == 0 ? [] : [Float](repeating: .nan, count: 31)
                embedding = ScribeVoiceEmbedding(kind: .handBuilt, vector: vec)
            default:
                embedding = nil
            }

            if step % 29 == 0, let embedding {
                diarizer.seed(name: "Saved\(step)", embedding: embedding)
                seededCount += 1
            }
            _ = diarizer.assign(source: source, embedding: embedding)
            _ = diarizer.classify(source: source, embedding: embedding)
            // Unseeded clusters cap once each (source, kind) has an active cluster; seeds may also activate.
            #expect(diarizer.speakerCount <= diarizer.maxSpeakers + 4 + seededCount)
        }

        // Single-kind unseeded system stream must strictly obey maxSpeakers.
        var capped = ScribeDiarizer(maxSpeakers: 3)
        for axis in 0..<12 {
            let vector = ScribeVoiceEmbedding(kind: .wespeaker, vector: basisVector(index: axis, scale: 1e12))
            _ = capped.assign(source: .system, embedding: vector)
        }
        #expect(capped.speakerCount == 3)

        // After 500 adversarial steps, a clean embedding still produces finite self-distance and classifies cleanly.
        let probe = ScribeVoiceEmbedding(kind: .wespeaker, vector: basisVector(index: 0, scale: 1))
        #expect(probe.distance(to: probe).isFinite)
        #expect(probe.distance(to: probe) < 0.001)
    }
}

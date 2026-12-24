import Foundation
import Testing
@testable import ZeusCore

/// Synthetic vowels only: harmonics of one pitch shaped by fixed resonances. No recordings.
enum SyntheticVoice {
    static func vowel(f0: Double = 120, formants: [(Double, Double)] = [(700, 90), (1220, 110), (2600, 160)],
                      seconds: Double = 1, sampleRate: Double = 24_000, peak: Float = 0.3) -> [Float] {
        let count = Int(seconds * sampleRate)
        var out = [Double](repeating: 0, count: count)
        var harmonic = 1.0
        while harmonic * f0 < min(sampleRate * 0.45, 5_000) {
            let f = harmonic * f0
            var gain = 1 / harmonic
            for (centre, width) in formants {
                gain *= centre * centre / ((centre * centre - f * f) * (centre * centre - f * f) + (f * width) * (f * width)).squareRoot()
            }
            let step = 2 * Double.pi * f / sampleRate
            let offset = harmonic * harmonic * 0.7
            for n in 0..<count { out[n] += gain * sin(step * Double(n) + offset) }
            harmonic += 1
        }
        let top = out.reduce(0) { max($0, abs($1)) }
        return out.map { Float($0 / max(top, 1e-12)) * peak }
    }

    static func sine(_ frequency: Double, seconds: Double = 1, sampleRate: Double = 24_000, amplitude: Float = 0.3) -> [Float] {
        (0..<Int(seconds * sampleRate)).map { amplitude * Float(sin(2 * .pi * frequency * Double($0) / sampleRate)) }
    }

    /// Deterministic white noise: stands in for an unvoiced consonant.
    static func noise(_ count: Int, amplitude: Float = 0.2) -> [Float] {
        var state: UInt64 = 0x9E3779B97F4A7C15
        return (0..<count).map { _ in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return amplitude * (Float(state >> 40) / Float(1 << 23) - 1)
        }
    }

    /// Amplitude of one frequency (Goertzel).
    static func amplitude(of frequency: Double, in samples: ArraySlice<Float>, sampleRate: Double = 24_000) -> Double {
        var real = 0.0, imaginary = 0.0
        for (n, sample) in samples.enumerated() {
            let angle = 2 * Double.pi * frequency * Double(n) / sampleRate
            real += Double(sample) * cos(angle)
            imaginary += Double(sample) * sin(angle)
        }
        return 2 * (real * real + imaginary * imaginary).squareRoot() / Double(max(samples.count, 1))
    }

    /// Runs a whole signal through the chain in streaming blocks.
    static func run(_ input: [Float], _ spec: VoiceEffectSpec, sampleRate: Double = 24_000, block: Int = 1_200,
                    tail: Double = 0) -> [Float] {
        var chain = VoiceEffectProcessor(spec: spec, sampleRate: sampleRate)
        var out: [Float] = []
        var start = 0
        while start < input.count {
            let end = min(start + block, input.count)
            out += chain.process(Array(input[start..<end]))
            start = end
        }
        out += chain.finish(tailSeconds: tail)
        return out
    }
}

private func close(_ value: Double?, _ target: Double, within: Double) -> Bool {
    guard let value else { return false }
    return abs(value - target) <= target * within
}

private func measured(_ samples: [Float], sampleRate: Double = 24_000) -> VoiceMetrics {
    // Skip the onset and the end so both measurements look at steady sound.
    let edge = Int(sampleRate * 0.1)
    guard samples.count > edge * 3 else { return VoiceMetrics.measure(samples, sampleRate: sampleRate) }
    return VoiceMetrics.measure(Array(samples[edge..<(samples.count - edge)]), sampleRate: sampleRate)
}

/// What the estimator reads on a vowel synthesised directly at the target: the ground truth for that pitch.
/// Harmonics sample a resonance only every `f0` hertz, so the reading itself sits up to a few percent off
/// the nominal number; comparing like with like takes that out.
private func reference(f0: Double, scale: Double) -> VoiceMetrics {
    measured(SyntheticVoice.vowel(f0: f0, formants: [(700 * scale, 90 * scale), (1220 * scale, 110 * scale),
                                                     (2600 * scale, 160 * scale)]))
}

@Suite struct VoiceDSPTests {
    @Test func metricsReadASyntheticVowel() {
        let m = measured(SyntheticVoice.vowel())
        #expect(close(m.f0Hz, 120, within: 0.01), "f0 \(String(describing: m.f0Hz))")
        #expect(close(m.formant1Hz, 700, within: 0.05), "F1 \(String(describing: m.formant1Hz))")
        #expect(close(m.formant2Hz, 1220, within: 0.05), "F2 \(String(describing: m.formant2Hz))")
    }

    @Test func metricsReadLevels() {
        let m = VoiceMetrics.measure(SyntheticVoice.sine(997, seconds: 2, amplitude: 0.5), sampleRate: 24_000)
        #expect(abs(m.truePeakDBTP - -6.02) < 0.2)
        #expect(abs(m.crestFactorDB - 3.01) < 0.2)
        #expect(abs(m.loudnessLUFS - -9.03) < 0.5)
        #expect(abs(m.spectralCentroidHz - 997) < 40)
    }

    @Test(arguments: [0.8, 0.9, 1.2])
    func formantMovesWhilePitchStays(ratio: Double) {
        let out = SyntheticVoice.run(SyntheticVoice.vowel(), VoiceEffectSpec(formantRatio: ratio))
        let m = measured(out), truth = reference(f0: 120, scale: ratio)
        #expect(close(m.f0Hz, 120, within: 0.01), "f0 \(String(describing: m.f0Hz))")
        #expect(close(m.formant1Hz, truth.formant1Hz ?? 0, within: 0.05), "F1 \(String(describing: m.formant1Hz))")
        #expect(close(m.formant2Hz, truth.formant2Hz ?? 0, within: 0.05), "F2 \(String(describing: m.formant2Hz))")
    }

    /// The character settings are also held to the nominal numbers.
    @Test func monolithSizeAndPitchShiftsHitTheNominalFormants() {
        let smaller = measured(SyntheticVoice.run(SyntheticVoice.vowel(), VoiceEffectSpec(formantRatio: 0.9)))
        #expect(close(smaller.formant1Hz, 630, within: 0.05), "F1 \(String(describing: smaller.formant1Hz))")
        #expect(close(smaller.formant2Hz, 1098, within: 0.05), "F2 \(String(describing: smaller.formant2Hz))")
        for cents in [-300.0, -60] {
            let m = measured(SyntheticVoice.run(SyntheticVoice.vowel(), VoiceEffectSpec(pitchCents: cents)))
            #expect(close(m.formant1Hz, 700, within: 0.05), "F1 \(String(describing: m.formant1Hz))")
            #expect(close(m.formant2Hz, 1220, within: 0.05), "F2 \(String(describing: m.formant2Hz))")
        }
    }

    @Test(arguments: [-300.0, -60.0, 400.0])
    func pitchMovesWhileFormantStays(cents: Double) {
        let out = SyntheticVoice.run(SyntheticVoice.vowel(), VoiceEffectSpec(pitchCents: cents))
        let pitch = 120 * pow(2, cents / 1200)
        let m = measured(out), truth = reference(f0: pitch, scale: 1)
        #expect(close(m.f0Hz, pitch, within: 0.01), "f0 \(String(describing: m.f0Hz))")
        #expect(close(m.formant1Hz, truth.formant1Hz ?? 0, within: 0.05), "F1 \(String(describing: m.formant1Hz))")
        #expect(close(m.formant2Hz, truth.formant2Hz ?? 0, within: 0.05), "F2 \(String(describing: m.formant2Hz))")
    }

    @Test func pitchAndFormantMoveTogetherButIndependently() {
        let out = SyntheticVoice.run(SyntheticVoice.vowel(f0: 140), VoiceEffectSpec(pitchCents: -300, formantRatio: 0.9))
        let m = measured(out)
        #expect(close(m.f0Hz, 140 * pow(2, -0.25), within: 0.01), "f0 \(String(describing: m.f0Hz))")
        #expect(close(m.formant1Hz, 630, within: 0.05), "F1 \(String(describing: m.formant1Hz))")
        #expect(close(m.formant2Hz, 1098, within: 0.05), "F2 \(String(describing: m.formant2Hz))")
    }

    @Test func ringModulationIsParallel() {
        let input = SyntheticVoice.sine(500)
        let out = SyntheticVoice.run(input, VoiceEffectSpec(ringModulation: VoiceRingModulation(frequencyHz: 42, mix: 0.12)))
        #expect(out.count == input.count)
        let steady = out[2_400..<min(out.count, 14_400)]
        #expect(abs(SyntheticVoice.amplitude(of: 500, in: steady) - 0.3) < 0.01, "the dry voice keeps its level")
        for side in [458.0, 542.0] {
            #expect(abs(SyntheticVoice.amplitude(of: side, in: steady) - 0.018) < 0.004, "sideband at \(side)")
        }
    }

    @Test(arguments: [8_000.0, 24_000, 48_000])
    func chainNeverClips(sampleRate: Double) {
        let hot = SyntheticVoice.vowel(seconds: 0.6, sampleRate: sampleRate, peak: 1)
        let loud = VoiceEffectSpec(
            pitchCents: -300, formantRatio: 0.9,
            eq: [VoiceEQBand(kind: .lowShelf, frequencyHz: 200, gainDB: 12), VoiceEQBand(kind: .peak, frequencyHz: 1200, gainDB: 12, q: 1)],
            compressor: VoiceCompressor(thresholdDB: -30, ratio: 2, attackMs: 100, releaseMs: 200, makeupDB: 12),
            ringModulation: VoiceRingModulation(frequencyHz: 42, mix: 0.5),
            comb: VoiceComb(delayMs: 6.5, feedback: 0.7, mix: 0.5),
            reverb: VoiceReverb(roomSize: 1, damping: 0, mix: 0.4))
        for spec in [loud, VoiceEffectPresets.monolith, VoiceEffectPresets.steward] {
            let out = SyntheticVoice.run(hot, spec, sampleRate: sampleRate, tail: 0.3)
            let ceiling = Float(pow(10, (spec.limiter?.ceilingDB ?? -1) / 20))
            #expect(out.count >= hot.count)
            #expect(out.allSatisfy { $0.isFinite && abs($0) <= ceiling + 1e-6 })
            #expect(out.contains { abs($0) > 0.2 })
            #expect(VoiceMetrics.measure(out, sampleRate: sampleRate).truePeakDBTP < 0)
        }
    }

    @Test func neutralIsBitExact() {
        var input = SyntheticVoice.noise(5_000, amplitude: 1.2)
        input += [0, -0.0, 1, -1, 4, .leastNonzeroMagnitude, .greatestFiniteMagnitude, .nan, .infinity]
        var chain = VoiceEffectProcessor(spec: .neutral, sampleRate: 24_000)
        let out = chain.process(input)
        #expect(out.map(\.bitPattern) == input.map(\.bitPattern))
        #expect(chain.finish(tailSeconds: 0.6).isEmpty)
        #expect(chain.latencySamples == 0)
    }

    @Test(arguments: [8_000.0, 16_000, 22_050, 24_000, 44_100, 48_000, 96_000])
    func latencyIsUnder60Milliseconds(sampleRate: Double) {
        for spec in [VoiceEffectPresets.monolith, VoiceEffectPresets.steward] {
            var chain = VoiceEffectProcessor(spec: spec, sampleRate: sampleRate)
            let stated = chain.latencySamples
            #expect(stated > 0)
            #expect(Double(stated) / sampleRate < 0.060, "\(stated) samples at \(sampleRate)")
            var fed = 0, got = 0, worst = 0
            while fed < Int(sampleRate * 0.5) {
                got += chain.process(SyntheticVoice.noise(97)).count
                fed += 97
                worst = max(worst, fed - got)
            }
            #expect(worst <= stated, "held \(worst), stated \(stated)")
            got += chain.finish(tailSeconds: 0).count
            #expect(got == fed, "nothing is lost or added at the end of a line")
        }
    }

    @Test func outputIsAlignedWithInput() {
        var input = [Float](repeating: 0, count: 12_000)
        for n in 6_000..<6_240 { input[n] = SyntheticVoice.noise(240)[n - 6_000] }
        let out = SyntheticVoice.run(input, VoiceEffectSpec(formantRatio: 0.9))
        #expect(out.count == input.count)
        let loudest = out.indices.max { abs(out[$0]) < abs(out[$1]) } ?? 0
        #expect((5_900...6_340).contains(loudest), "peak at \(loudest)")
    }

    /// Unvoiced sound has no pitch to move: a consonant keeps its high band and its level.
    @Test func consonantsStayIntelligible() {
        let input = SyntheticVoice.noise(12_000)
        let out = SyntheticVoice.run(input, VoiceEffectSpec(pitchCents: -300, formantRatio: 0.9))
        let before = VoiceMetrics.measure(input, sampleRate: 24_000)
        let after = VoiceMetrics.measure(out, sampleRate: 24_000)
        #expect(after.spectralCentroidHz > before.spectralCentroidHz * 0.8, "\(after.spectralCentroidHz)")
        #expect(abs(after.loudnessLUFS - before.loudnessLUFS) < 3)
    }

    @Test func badSamplesNeverReachTheOutput() {
        var input = SyntheticVoice.vowel(seconds: 0.3)
        for n in stride(from: 100, to: input.count, by: 301) { input[n] = n.isMultiple(of: 2) ? .nan : .infinity }
        input[50] = -.infinity
        input[51] = .greatestFiniteMagnitude
        let out = SyntheticVoice.run(input, VoiceEffectPresets.monolith, tail: 0.2)
        #expect(out.allSatisfy { $0.isFinite && abs($0) <= 1 })
        #expect(out.contains { abs($0) > 0.01 })
    }

    @Test func silenceStaysSilent() {
        let out = SyntheticVoice.run([Float](repeating: 0, count: 12_000), VoiceEffectPresets.monolith, tail: 0.5)
        #expect(out.count == 24_000)
        #expect(out.allSatisfy { $0 == 0 })
    }

    @Test(arguments: [0, 1, 2, 7, 100, 1_023])
    func veryShortInputKeepsItsLength(count: Int) {
        let out = SyntheticVoice.run(SyntheticVoice.noise(count), VoiceEffectPresets.monolith, block: 3)
        #expect(out.count == count)
        let finite = out.allSatisfy { $0.isFinite }
        #expect(finite)
        _ = VoiceMetrics.measure(SyntheticVoice.noise(count), sampleRate: 24_000)
    }

    @Test func blockSizeDoesNotChangeTheSound() {
        let input = SyntheticVoice.vowel(seconds: 0.4)
        let small = SyntheticVoice.run(input, VoiceEffectPresets.monolith, block: 113, tail: 0.1)
        let large = SyntheticVoice.run(input, VoiceEffectPresets.monolith, block: 100_000, tail: 0.1)
        #expect(small == large)
        #expect(small.count == input.count + 2_400)
    }

    @Test(arguments: [8_000.0, 16_000, 22_050, 44_100, 48_000])
    func otherSampleRatesKeepPitchAndFormant(sampleRate: Double) {
        let out = SyntheticVoice.run(SyntheticVoice.vowel(sampleRate: sampleRate),
                                     VoiceEffectSpec(pitchCents: -200, formantRatio: 0.9), sampleRate: sampleRate)
        let m = measured(out, sampleRate: sampleRate)
        #expect(close(m.f0Hz, 120 * pow(2, -200.0 / 1200), within: 0.01), "f0 \(String(describing: m.f0Hz))")
        #expect(close(m.formant1Hz, 630, within: 0.06), "F1 \(String(describing: m.formant1Hz))")
    }

    @Test func nonsenseSampleRatesDoNotCrash() {
        for rate in [0.0, -1, .nan, .infinity, 1e12] {
            var chain = VoiceEffectProcessor(spec: VoiceEffectPresets.monolith, sampleRate: rate)
            let out = chain.process(SyntheticVoice.noise(20_000)) + chain.finish(tailSeconds: .infinity)
            #expect(out.count >= 20_000 && out.count < 20_000 + 600_000)
            _ = VoiceMetrics.measure(out, sampleRate: rate)
        }
    }

    @Test func resetForgetsTheLastLine() {
        var chain = VoiceEffectProcessor(spec: VoiceEffectPresets.monolith, sampleRate: 24_000)
        let line = SyntheticVoice.vowel(seconds: 0.2)
        let first = chain.process(line) + chain.finish(tailSeconds: 0.1)
        _ = chain.process(SyntheticVoice.noise(3_000))
        chain.reset()
        let second = chain.process(line) + chain.finish(tailSeconds: 0.1)
        #expect(first == second)
    }

    @Test func theTwoCharactersAreDifferentAndOriginal() {
        #expect(VoiceEffectPresets.steward.formantRatio == 1)
        #expect(VoiceEffectPresets.steward.ringModulation == nil)
        #expect(VoiceEffectPresets.monolith.formantRatio < 1)
        #expect(VoiceEffectPresets.monolith.pitchCents < VoiceEffectPresets.steward.pitchCents)
        #expect(VoiceEffectPresets.monolith.ringModulation != nil)
        #expect(VoiceEffectPresets.steward.limiter != nil && VoiceEffectPresets.monolith.limiter != nil)
    }

    /// Turning a character on must not make Zeus noticeably quieter or louder.
    @Test func theCharactersKeepRoughlyTheSameLoudness() {
        // A speech-like level: about -16 LUFS, what the Mac voices come out at.
        var line = SyntheticVoice.vowel(seconds: 2, peak: 1)
        let gain = Float(pow(10, (-16 - VoiceMetrics.measure(line, sampleRate: 24_000).loudnessLUFS) / 20))
        line = line.map { $0 * gain }
        for spec in [VoiceEffectPresets.steward, VoiceEffectPresets.monolith] {
            let after = VoiceMetrics.measure(SyntheticVoice.run(line, spec), sampleRate: 24_000)
            #expect(abs(after.loudnessLUFS - -16) < 2.5, "\(after.loudnessLUFS)")
        }
    }

    @Test func theSliderScalesMonolith() {
        #expect(VoiceEffectPresets.ultron(.neutral) == .neutral)
        #expect(VoiceEffectPresets.ultron(.make(percent: 0)) == .neutral)
        #expect(VoiceEffectPresets.ultron(.make(percent: 75)) == VoiceEffectPresets.monolith)
        var previous = 0.0
        for percent in [10.0, 25, 50, 75, 100] {
            let spec = VoiceEffectPresets.ultron(.make(percent: percent))
            #expect(spec.pitchCents < previous)
            #expect(spec.formantRatio < 1)
            previous = spec.pitchCents
        }
    }
}

/// Collects what the worker delivers, from its queue.
private final class Delivered: @unchecked Sendable {
    private let lock = NSLock()
    private var pieces: [[Float]] = []
    var all: [[Float]] { lock.withLock { pieces } }
    var take: @Sendable ([Float]) -> Void { { piece in self.lock.withLock { self.pieces.append(piece) } } }
}

@Suite struct VoiceEffectWorkerTests {
    private let spec = VoiceEffectPresets.monolith

    private func settle(_ done: Delivered, count: Int) async throws {
        let deadline = Date().addingTimeInterval(60)
        while done.all.count < count, Date() < deadline { try await Task.sleep(nanoseconds: 5_000_000) }
    }

    @Test func slicesAreAQuarterSecondAndKeepEverySample() {
        let input = SyntheticVoice.noise(60_100)
        let slices = VoiceEffectWorker.slices(input, sampleRate: 24_000)
        #expect(slices.map(\.count) == Array(repeating: 6_000, count: 10) + [100])
        #expect(slices.flatMap { $0 } == input)
        #expect(VoiceEffectWorker.slices([], sampleRate: 24_000).isEmpty)
    }

    @Test func theWorkerKeepsOrderThroughTheEndOfALine() async throws {
        let worker = VoiceEffectWorker(sampleRate: 24_000)
        let done = Delivered()
        let input = SyntheticVoice.vowel(seconds: 1)
        let slices = VoiceEffectWorker.slices(input, sampleRate: 24_000)
        for slice in slices { worker.process(slice, spec: spec, generation: 0, then: done.take) }
        worker.finish(spec: spec, generation: 0, tailSeconds: 0.1, then: done.take)
        try await settle(done, count: slices.count + 1)
        #expect(done.all.flatMap { $0 } == SyntheticVoice.run(input, spec, block: 6_000, tail: 0.1))
    }

    @Test func aDiscardedGenerationDeliversNothingAndLeavesNoTrace() async throws {
        let worker = VoiceEffectWorker(sampleRate: 24_000)
        let stale = Delivered(), fresh = Delivered()
        worker.process(SyntheticVoice.noise(6_000), spec: spec, generation: 0, then: { _ in })
        worker.discard(before: 1)
        for _ in 0..<20 { worker.process(SyntheticVoice.noise(6_000), spec: spec, generation: 0, then: stale.take) }
        let line = SyntheticVoice.vowel(seconds: 0.25)
        worker.process(line, spec: spec, generation: 1, then: fresh.take)
        worker.finish(spec: spec, generation: 1, tailSeconds: 0.1, then: fresh.take)
        try await settle(fresh, count: 2)
        #expect(stale.all.isEmpty)
        #expect(fresh.all.flatMap { $0 } == SyntheticVoice.run(line, spec, block: 6_000, tail: 0.1))
    }
}

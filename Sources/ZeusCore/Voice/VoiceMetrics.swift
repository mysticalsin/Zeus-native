import Foundation

/// Offline measurements of a piece of speech, for tests and voice checks. Estimates, not ground truth:
/// formants in particular can be off when the pitch is high or the sound is not a steady vowel.
public struct VoiceMetrics: Equatable, Sendable {
    /// Median pitch of the voiced parts. Nil when nothing is voiced.
    public var f0Hz: Double?
    /// The two lowest resonances of the long-term envelope. Nil when they cannot be found.
    public var formant1Hz: Double?
    public var formant2Hz: Double?
    /// Power-weighted mean frequency.
    public var spectralCentroidHz: Double = 0
    /// Peak between samples too (4 times oversampled), in dB relative to full scale. -200 for silence.
    public var truePeakDBTP: Double = -200
    /// Integrated loudness after ITU-R BS.1770 (K weighting and gating), mono. -200 for silence.
    public var loudnessLUFS: Double = -200
    /// Sample peak over RMS, in dB.
    public var crestFactorDB: Double = 0

    /// At most the first ten minutes are read. Non-finite samples count as silence.
    public static func measure(_ samples: [Float], sampleRate: Double) -> VoiceMetrics {
        let rate = SpectralEnvelopeShifter.safe(sampleRate)
        let signal: [Double] = samples.prefix(Int(rate) * 600).map(SpectralEnvelopeShifter.clean)
        var result = VoiceMetrics()
        guard !signal.isEmpty else { return result }
        var peak = 0.0, energy = 0.0
        for sample in signal {
            peak = max(peak, abs(sample))
            energy += sample * sample
        }
        guard peak > 1e-9 else { return result }
        var truePeak = peak
        var history = [Float](repeating: 0, count: TruePeak.taps)
        for index in 0..<(signal.count + TruePeak.taps) {
            history.removeFirst()
            history.append(index < signal.count ? Float(signal[index]) : 0)
            truePeak = max(truePeak, Double(TruePeak.between(history, newest: TruePeak.taps - 1)))
        }
        result.truePeakDBTP = 20 * log10(truePeak)
        result.crestFactorDB = 20 * log10(peak / (energy / Double(signal.count)).squareRoot())
        result.loudnessLUFS = loudness(signal, rate)
        result.spectralCentroidHz = centroid(signal, rate)
        result.f0Hz = pitch(signal, rate)
        let resonances = formants(signal, rate)
        if resonances.count >= 1 { result.formant1Hz = resonances[0] }
        if resonances.count >= 2 { result.formant2Hz = resonances[1] }
        return result
    }

    private static func loudness(_ signal: [Double], _ rate: Double) -> Double {
        // The two K-weighting stages, derived for any sample rate.
        var k = tan(Double.pi * 1681.974450955533 / rate)
        let q = 0.7071752369554196
        let high = pow(10, 3.999843853973347 / 20)
        let band = pow(high, 0.4996667741545416)
        var a0 = 1 + k / q + k * k
        var shelf = Biquad(b0: (high + band * k / q + k * k) / a0, b1: 2 * (k * k - high) / a0,
                           b2: (high - band * k / q + k * k) / a0, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
        k = tan(Double.pi * 38.13547087602444 / rate)
        let q2 = 0.5003270373238773
        a0 = 1 + k / q2 + k * k
        var highPass = Biquad(b0: 1, b1: -2, b2: 1, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q2 + k * k) / a0)
        let weighted: [Double] = signal.map { highPass.run(shelf.run($0)) }

        let block = max(1, Int(rate * 0.4)), step = max(1, Int(rate * 0.1))
        var powers: [Double] = []
        var start = 0
        while start + block <= weighted.count {
            var sum = 0.0
            for index in start..<(start + block) { sum += weighted[index] * weighted[index] }
            powers.append(sum / Double(block))
            start += step
        }
        if powers.isEmpty { powers = [weighted.reduce(0) { $0 + $1 * $1 } / Double(weighted.count)] }
        let lufs: (Double) -> Double = { -0.691 + 10 * log10(max($0, 1e-20)) }
        let audible = powers.filter { lufs($0) > -70 }
        guard !audible.isEmpty else { return -200 }
        let gate = lufs(audible.reduce(0, +) / Double(audible.count)) - 10
        let kept = audible.filter { lufs($0) > gate }
        return lufs(kept.reduce(0, +) / Double(max(kept.count, 1)))
    }

    private static func centroid(_ signal: [Double], _ rate: Double) -> Double {
        let size = 2_048
        let fft = FFTPlan(size: size)
        var weighted = 0.0, total = 0.0
        var start = 0
        repeat {
            var real = [Double](repeating: 0, count: size)
            var imaginary = [Double](repeating: 0, count: size)
            for index in 0..<size where start + index < signal.count {
                real[index] = signal[start + index] * (0.5 - 0.5 * cos(2 * Double.pi * Double(index) / Double(size)))
            }
            fft.transform(&real, &imaginary, inverse: false)
            for k in 1...size / 2 {
                let power = real[k] * real[k] + imaginary[k] * imaginary[k]
                weighted += power * Double(k) * rate / Double(size)
                total += power
            }
            start += size / 2
        } while start + size <= signal.count
        return total > 0 ? weighted / total : 0
    }

    private static func pitch(_ signal: [Double], _ rate: Double) -> Double? {
        let shortest = max(2, Int(rate / 500)), longest = Int(rate / 50)
        let width = Int(rate * 0.03), step = max(1, Int(rate * 0.02))
        guard signal.count >= width + longest + 2, shortest < longest else { return nil }
        let loudest = signal.reduce(0) { max($0, abs($1)) }
        var found: [Double] = []
        var start = 0
        // A bounded number of frames keeps a long recording quick.
        let stride = max(step, (signal.count - width - longest) / 400)
        while start + width + longest + 1 < signal.count {
            defer { start += stride }
            var own = 0.0
            for index in 0..<width { own += signal[start + index] * signal[start + index] }
            guard (own / Double(width)).squareRoot() > loudest * 0.03 else { continue }
            var score = [Double](repeating: 0, count: longest + 2)
            for lag in (shortest - 1)...(longest + 1) {
                var cross = 0.0, other = 0.0
                for index in 0..<width {
                    let later = signal[start + index + lag]
                    cross += signal[start + index] * later
                    other += later * later
                }
                score[lag] = other > 0 ? cross / (own * other).squareRoot() : 0
            }
            let best = score[shortest...longest].max() ?? 0
            guard best > 0.6 else { continue }
            // The first strong repeat is the period; later ones are its multiples.
            for lag in shortest...longest where score[lag] >= best * 0.93 && score[lag] >= score[lag - 1] && score[lag] >= score[lag + 1] {
                let bend = score[lag - 1] - 2 * score[lag] + score[lag + 1]
                let nudge = bend < 0 ? 0.5 * (score[lag - 1] - score[lag + 1]) / bend : 0
                found.append(rate / (Double(lag) + nudge))
                break
            }
        }
        guard !found.isEmpty else { return nil }
        found.sort()
        return found[found.count / 2]
    }

    private static func formants(_ signal: [Double], _ rate: Double) -> [Double] {
        // Formants live below 5 kHz, so work near 12 kHz: fewer spare poles to mistake for a resonance.
        let factor = max(1, Int(rate / 11_000))
        let low = factor == 1 ? signal : decimate(signal, by: factor)
        let newRate = rate / Double(factor)
        let order = 2 + Int(newRate / 1_000)
        let width = Int(newRate * 0.03), step = max(1, width / 2)
        guard low.count > width, width > order else { return [] }
        var sum = [Double](repeating: 0, count: order + 1)
        var start = 0
        while start + width <= low.count {
            var frame = [Double](repeating: 0, count: width)
            for index in 0..<width {
                let shape = 0.54 - 0.46 * cos(2 * Double.pi * Double(index) / Double(width - 1))
                let previous = start + index > 0 ? low[start + index - 1] : 0
                frame[index] = (low[start + index] - 0.97 * previous) * shape
            }
            for lag in 0...order {
                var value = 0.0
                for index in lag..<width { value += frame[index] * frame[index - lag] }
                sum[lag] += value
            }
            start += step
        }
        guard sum[0] > 0 else { return [] }
        sum[0] *= 1.000_001
        let filter = SpectralEnvelopeShifter.levinson(sum)
        let level: (Double) -> Double = { frequency in
            var real = 0.0, imaginary = 0.0
            for (index, coefficient) in filter.enumerated() {
                let angle = 2 * Double.pi * frequency * Double(index) / newRate
                real += coefficient * cos(angle)
                imaginary -= coefficient * sin(angle)
            }
            return -10 * log10(max(real * real + imaginary * imaginary, 1e-30))
        }
        var peaks: [Double] = []
        let top = min(5_000, newRate / 2 - 4)
        var frequency = 150.0
        var before = level(frequency - 2), here = level(frequency)
        while frequency < top, peaks.count < 2 {
            let after = level(frequency + 2)
            if here > before, here >= after { peaks.append(frequency) }
            before = here
            here = after
            frequency += 2
        }
        return peaks
    }

    private static func decimate(_ signal: [Double], by factor: Int) -> [Double] {
        let reach = 8 * factor
        let cutoff = 0.45 / Double(factor)
        let taps: [Double] = (-reach...reach).map { n in
            let ideal = n == 0 ? 2 * cutoff : sin(2 * Double.pi * cutoff * Double(n)) / (Double.pi * Double(n))
            return ideal * (0.54 + 0.46 * cos(Double.pi * Double(n) / Double(reach)))
        }
        return stride(from: 0, to: signal.count, by: factor).map { centre in
            var value = 0.0
            for n in -reach...reach where centre + n >= 0 && centre + n < signal.count {
                value += signal[centre + n] * taps[n + reach]
            }
            return value
        }
    }
}

/// A second-order filter section.
struct Biquad: Sendable {
    let b0: Double, b1: Double, b2: Double, a1: Double, a2: Double
    private var z1 = 0.0
    private var z2 = 0.0

    init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
        self.b0 = b0
        self.b1 = b1
        self.b2 = b2
        self.a1 = a1
        self.a2 = a2
    }

    mutating func run(_ x: Double) -> Double {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }

    mutating func reset() {
        z1 = 0
        z2 = 0
    }
}

/// The signal between samples, by windowed-sinc interpolation at quarter steps.
enum TruePeak {
    static let taps = 12
    private static let phases: [[Float]] = [0.25, 0.5, 0.75].map { fraction in
        (0..<taps).map { index in
            let x = Double(index - (taps / 2 - 1)) - fraction
            let sinc = sin(Double.pi * x) / (Double.pi * x)
            return Float(sinc * (0.5 + 0.5 * cos(Double.pi * x / Double(taps / 2))))
        }
    }

    /// The largest magnitude between the two middle samples of the last `taps` values in a ring.
    static func between(_ ring: [Float], newest: Int) -> Float {
        var top: Float = 0
        let count = ring.count
        var first = newest - (taps - 1)
        if first < 0 { first += count }
        for phase in phases {
            var value: Float = 0
            var index = first
            for tap in 0..<taps {
                value += ring[index] * phase[tap]
                index += 1
                if index == count { index = 0 }
            }
            top = max(top, abs(value))
        }
        return top
    }
}

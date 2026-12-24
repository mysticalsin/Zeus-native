import Foundation
#if canImport(Accelerate)
import Accelerate
#endif

/// Moves a voice's pitch and its formants separately, on any engine's audio.
///
/// Each frame of a short-time Fourier transform is split into a spectral envelope (linear prediction, which
/// carries the formants, the size of the speaker) and the partials under it (which carry the pitch). The
/// partials are moved by the pitch ratio with their phases kept coherent (Laroche and Dolson, peak shifting),
/// then each takes the level the envelope, stretched by the formant ratio, has at its new place. Frames with
/// no pitch (consonants, breath) keep their phases and take only the new envelope, so they stay crisp.
///
/// Output sample `i` belongs to input sample `i`: nothing is padded or dropped. To manage that, output lags
/// input by up to `latencySamples` (one frame, 43 ms at 24 kHz) until `finish()` hands over the rest.
/// Memory is bounded by one frame plus the block in hand. Not for a realtime audio thread: it allocates.
public struct SpectralEnvelopeShifter: Sendable {
    public static let pitchRange: ClosedRange<Double> = -1_200...1_200
    public static let formantRange: ClosedRange<Double> = 0.5...2
    /// The longest frame the delay budget allows.
    public static let maximumFrameSeconds = 0.048

    public let latencySamples: Int
    private let sampleRate: Double
    private let pitchRatio: Double
    private let formantRatio: Double
    private let size: Int
    private let hop: Int
    private let order: Int
    private let fft: FFTPlan
    private let window: [Double]
    /// The window's own autocorrelation, to judge how periodic a windowed frame is.
    private let windowCorrelation: [Double]

    private var input: [Double]
    private var head = 0
    private var overlap: [Double]
    private var previousPhase: [Double]
    private var rotation: [Double]
    private var skip: Int
    private var received = 0
    private var emitted = 0

    public init(sampleRate: Double, pitchCents: Double, formantRatio: Double) {
        let rate = Self.safe(sampleRate)
        self.sampleRate = rate
        let cents = pitchCents.isFinite ? pitchCents : 0
        pitchRatio = pow(2, min(Self.pitchRange.upperBound, max(Self.pitchRange.lowerBound, cents)) / 1_200)
        let formant = formantRatio.isFinite ? formantRatio : 1
        self.formantRatio = min(Self.formantRange.upperBound, max(Self.formantRange.lowerBound, formant))
        var frame = 256
        while Double(frame * 2) <= rate * Self.maximumFrameSeconds { frame *= 2 }
        size = frame
        hop = frame / 8
        order = min(40, 4 + Int(rate / 1_000))
        latencySamples = frame
        fft = FFTPlan(size: frame)
        let shape: [Double] = (0..<frame).map { 0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(frame)) }
        window = shape
        var real: [Double] = shape
        var imaginary = [Double](repeating: 0, count: frame)
        fft.transform(&real, &imaginary, inverse: false)
        for k in 0..<frame {
            real[k] = real[k] * real[k] + imaginary[k] * imaginary[k]
            imaginary[k] = 0
        }
        fft.transform(&real, &imaginary, inverse: true)
        windowCorrelation = real.map { $0 / max(real[0], 1e-30) }
        input = [Double](repeating: 0, count: frame - frame / 8)
        overlap = [Double](repeating: 0, count: frame)
        previousPhase = [Double](repeating: 0, count: frame / 2 + 1)
        rotation = [Double](repeating: 0, count: frame / 2 + 1)
        skip = frame - frame / 8
    }

    /// A rate the transform can work with: 8 to 192 kHz, 24 kHz when the value is not a number.
    static func safe(_ sampleRate: Double) -> Double {
        sampleRate.isFinite ? min(192_000, max(8_000, sampleRate)) : 24_000
    }

    /// Takes the next block and returns whatever is now complete. Non-finite samples become silence.
    public mutating func process(_ block: [Float]) -> [Float] {
        var out: [Float] = []
        out.reserveCapacity(block.count + hop)
        var start = 0
        while start < block.count {
            let end = min(start + size, block.count)
            for index in start..<end { input.append(Self.clean(block[index])) }
            received += end - start
            drain(into: &out)
            start = end
        }
        return out
    }

    /// The rest of the line. The total returned equals the total taken in; the state starts over.
    public mutating func finish() -> [Float] {
        var out: [Float] = []
        let wanted = received - emitted
        while out.count < wanted {
            input.append(contentsOf: repeatElement(0, count: hop))
            drain(into: &out)
        }
        out.removeLast(out.count - wanted)
        reset()
        return out
    }

    public mutating func reset() {
        input = [Double](repeating: 0, count: size - hop)
        head = 0
        overlap = [Double](repeating: 0, count: size)
        previousPhase = [Double](repeating: 0, count: size / 2 + 1)
        rotation = [Double](repeating: 0, count: size / 2 + 1)
        skip = size - hop
        received = 0
        emitted = 0
    }

    static func clean(_ sample: Float) -> Double {
        sample.isFinite ? Double(min(8, max(-8, sample))) : 0
    }

    private mutating func drain(into out: inout [Float]) {
        // Hann analysis and Hann synthesis windows at an eighth of a frame sum to exactly 3.
        let scale = 1.0 / 3
        while input.count - head >= size {
            frame()
            for index in 0..<hop {
                if skip > 0 {
                    skip -= 1
                } else {
                    out.append(Float(overlap[index] * scale))
                    emitted += 1
                }
            }
            overlap.removeFirst(hop)
            overlap.append(contentsOf: repeatElement(0, count: hop))
            head += hop
        }
        if head > 0 {
            input.removeFirst(head)
            head = 0
        }
    }

    private mutating func frame() {
        let half = size / 2
        var real = [Double](repeating: 0, count: size)
        var imaginary = [Double](repeating: 0, count: size)
        for index in 0..<size { real[index] = input[head + index] * window[index] }
        fft.transform(&real, &imaginary, inverse: false)

        var power = [Double](repeating: 0, count: size)
        for k in 0..<size { power[k] = real[k] * real[k] + imaginary[k] * imaginary[k] }
        var correlation: [Double] = power
        var zero = [Double](repeating: 0, count: size)
        fft.transform(&correlation, &zero, inverse: true)
        // Silence in, silence out.
        guard correlation[0] > 1e-12 else {
            rotation = [Double](repeating: 0, count: half + 1)
            previousPhase = rotation
            return
        }

        let envelope = logEnvelope(correlation)
        var magnitude = [Double](repeating: 0, count: half + 1)
        var phase = [Double](repeating: 0, count: half + 1)
        for k in 0...half {
            magnitude[k] = power[k].squareRoot()
            phase[k] = atan2(imaginary[k], real[k])
        }
        var newReal = [Double](repeating: 0, count: size)
        var newImaginary = [Double](repeating: 0, count: size)
        let peaks = isPitched(correlation) ? Self.peaks(magnitude) : []
        if peaks.isEmpty {
            for k in 0...half {
                let gain = gain(envelope, from: Double(k), to: Double(k))
                newReal[k] = real[k] * gain
                newImaginary[k] = imaginary[k] * gain
            }
            rotation = [Double](repeating: 0, count: half + 1)
        } else {
            var turned = [Double](repeating: 0, count: half + 1)
            var low = 0
            for (position, peak) in peaks.enumerated() {
                var high = half
                if position + 1 < peaks.count {
                    var valley = peak
                    for k in peak...peaks[position + 1] where magnitude[k] < magnitude[valley] { valley = k }
                    high = valley
                }
                move(peak: peak, region: low...max(low, high), envelope: envelope, phase: phase,
                     real: real, imaginary: imaginary, newReal: &newReal, newImaginary: &newImaginary, turned: &turned)
                low = max(low, high) + 1
                if low > half { break }
            }
            rotation = turned
        }
        previousPhase = phase

        // The new spectrum keeps the frame's loudness: stretching an envelope must not turn the volume up.
        var before = 0.0, after = 0.0
        for k in 0...half {
            before += power[k]
            after += newReal[k] * newReal[k] + newImaginary[k] * newImaginary[k]
        }
        let level = after > 1e-20 ? min(4, max(0.25, (before / after).squareRoot())) : 1
        newImaginary[0] = 0
        newImaginary[half] = 0
        for k in 0...half {
            newReal[k] *= level
            newImaginary[k] *= level
        }
        for k in 1..<half {
            newReal[size - k] = newReal[k]
            newImaginary[size - k] = -newImaginary[k]
        }
        fft.transform(&newReal, &newImaginary, inverse: true)
        for index in 0..<size { overlap[index] += newReal[index] * window[index] }
    }

    /// Shifts one partial and the bins that belong to it, adding into the new spectrum.
    private func move(peak: Int, region: ClosedRange<Int>, envelope: [Double], phase: [Double], real: [Double],
                      imaginary: [Double], newReal: inout [Double], newImaginary: inout [Double], turned: inout [Double]) {
        let half = size / 2
        // The partial's true frequency, in bins, from how far its phase moved since the last frame.
        let expected = 2 * Double.pi * Double(peak * hop) / Double(size)
        var deviation = phase[peak] - previousPhase[peak] - expected
        deviation -= 2 * Double.pi * (deviation / (2 * Double.pi)).rounded()
        let offset = deviation * Double(size) / (2 * Double.pi * Double(hop))
        let source = Double(peak) + min(2, max(-2, offset))
        let target = source * pitchRatio
        let shift = Int((target - source).rounded())
        var angle = rotation[peak] + 2 * Double.pi * (target - source) * Double(hop) / Double(size)
        angle -= 2 * Double.pi * (angle / (2 * Double.pi)).rounded()
        let level = gain(envelope, from: source, to: target)
        let turnReal = cos(angle) * level
        let turnImaginary = sin(angle) * level
        for k in region {
            turned[k] = angle
            let destination = k + shift
            guard destination >= 0, destination <= half else { continue }
            newReal[destination] += real[k] * turnReal - imaginary[k] * turnImaginary
            newImaginary[destination] += real[k] * turnImaginary + imaginary[k] * turnReal
        }
    }

    /// What a partial moving from bin `from` to bin `to` must be scaled by to sit on the stretched envelope.
    private func gain(_ envelope: [Double], from: Double, to: Double) -> Double {
        let wanted = Self.value(envelope, at: to / formantRatio)
        let held = Self.value(envelope, at: from)
        return exp(min(4, max(-4, wanted - held)))
    }

    private static func value(_ envelope: [Double], at position: Double) -> Double {
        let top = envelope.count - 1
        let clamped = min(Double(top), max(0, position))
        let low = Int(clamped)
        let high = min(top, low + 1)
        let fraction = clamped - Double(low)
        return envelope[low] * (1 - fraction) + envelope[high] * fraction
    }

    /// Natural log of the linear-prediction envelope at each bin.
    private func logEnvelope(_ correlation: [Double]) -> [Double] {
        var lags = [Double](repeating: 0, count: order + 1)
        for lag in 0...order {
            // A little lag smoothing and a noise floor keep the predictor stable on pure tones.
            let width = 2 * Double.pi * 40 * Double(lag) / sampleRate
            lags[lag] = correlation[lag] * exp(-0.5 * width * width)
        }
        lags[0] *= 1.000_01
        let predictor = Self.levinson(lags)
        var real = [Double](repeating: 0, count: size)
        var imaginary = [Double](repeating: 0, count: size)
        for index in predictor.indices { real[index] = predictor[index] }
        fft.transform(&real, &imaginary, inverse: false)
        return (0...size / 2).map { -0.5 * log(max(1e-20, real[$0] * real[$0] + imaginary[$0] * imaginary[$0])) }
    }

    /// Levinson-Durbin: the prediction filter `[1, a1, ... ap]` for these autocorrelation lags.
    static func levinson(_ lags: [Double]) -> [Double] {
        var filter = [Double](repeating: 0, count: lags.count)
        filter[0] = 1
        var error = lags[0]
        for step in 1..<lags.count {
            guard error > 1e-30 else { break }
            var sum = lags[step]
            for index in 1..<step { sum += filter[index] * lags[step - index] }
            let reflection = -sum / error
            let previous = filter
            for index in 1..<step { filter[index] = previous[index] + reflection * previous[step - index] }
            filter[step] = reflection
            error *= 1 - reflection * reflection
        }
        return filter
    }

    /// A voice pitch between 60 and 400 Hz shows as a strong repeat in the frame.
    private func isPitched(_ correlation: [Double]) -> Bool {
        let first = max(1, Int(sampleRate / 400))
        let last = min(size / 2, Int(sampleRate / 60))
        guard first <= last else { return false }
        for lag in first...last where correlation[lag] / correlation[0] > 0.4 * windowCorrelation[lag] {
            if correlation[lag] >= correlation[lag - 1], correlation[lag] >= correlation[lag + 1] { return true }
        }
        return false
    }

    private static func peaks(_ magnitude: [Double]) -> [Int] {
        guard magnitude.count > 4, let top = magnitude.max(), top > 0 else { return [] }
        let floor = top * 1e-4
        var found: [Int] = []
        for k in 2..<(magnitude.count - 2) where magnitude[k] > floor {
            let value = magnitude[k]
            if value > magnitude[k - 1], value >= magnitude[k + 1], value > magnitude[k - 2], value >= magnitude[k + 2] {
                found.append(k)
            }
        }
        return found
    }
}

/// A complex FFT of one power-of-two size. Accelerate where there is one, plain Swift elsewhere.
/// The setup is made once and only read afterwards, so sharing it between copies is safe.
final class FFTPlan: @unchecked Sendable {
    let size: Int
    #if canImport(Accelerate)
    private let setup: FFTSetupD?
    private let log2Size: vDSP_Length
    #endif

    init(size: Int) {
        precondition(size > 1 && size & (size - 1) == 0, "FFT size must be a power of two")
        self.size = size
        #if canImport(Accelerate)
        log2Size = vDSP_Length(size.trailingZeroBitCount)
        setup = vDSP_create_fftsetupD(vDSP_Length(size.trailingZeroBitCount), FFTRadix(kFFTRadix2))
        #endif
    }

    #if canImport(Accelerate)
    deinit {
        if let setup { vDSP_destroy_fftsetupD(setup) }
    }
    #endif

    /// In place. The inverse is scaled by 1/size, so a round trip returns the input.
    func transform(_ real: inout [Double], _ imaginary: inout [Double], inverse: Bool) {
        guard real.count == size, imaginary.count == size else { return }
        #if canImport(Accelerate)
        if let setup {
            real.withUnsafeMutableBufferPointer { realPointer in
                imaginary.withUnsafeMutableBufferPointer { imaginaryPointer in
                    guard let realBase = realPointer.baseAddress, let imaginaryBase = imaginaryPointer.baseAddress else { return }
                    var split = DSPDoubleSplitComplex(realp: realBase, imagp: imaginaryBase)
                    vDSP_fft_zipD(setup, &split, 1, log2Size,
                                  FFTDirection(inverse ? kFFTDirection_Inverse : kFFTDirection_Forward))
                }
            }
        } else {
            Self.radix2(&real, &imaginary, inverse: inverse)
        }
        #else
        Self.radix2(&real, &imaginary, inverse: inverse)
        #endif
        if inverse {
            let scale = 1 / Double(size)
            for index in 0..<size {
                real[index] *= scale
                imaginary[index] *= scale
            }
        }
    }

    /// The textbook iterative radix-2 transform, unscaled.
    static func radix2(_ real: inout [Double], _ imaginary: inout [Double], inverse: Bool) {
        let count = real.count
        var j = 0
        for i in 1..<count {
            var bit = count >> 1
            while j & bit != 0 {
                j ^= bit
                bit >>= 1
            }
            j |= bit
            if i < j {
                real.swapAt(i, j)
                imaginary.swapAt(i, j)
            }
        }
        var length = 2
        while length <= count {
            let angle = (inverse ? 2.0 : -2.0) * Double.pi / Double(length)
            let stepReal = cos(angle), stepImaginary = sin(angle)
            var start = 0
            while start < count {
                var wReal = 1.0, wImaginary = 0.0
                for offset in 0..<length / 2 {
                    let a = start + offset, b = a + length / 2
                    let tReal = real[b] * wReal - imaginary[b] * wImaginary
                    let tImaginary = real[b] * wImaginary + imaginary[b] * wReal
                    real[b] = real[a] - tReal
                    imaginary[b] = imaginary[a] - tImaginary
                    real[a] += tReal
                    imaginary[a] += tImaginary
                    let next = wReal * stepReal - wImaginary * stepImaginary
                    wImaginary = wReal * stepImaginary + wImaginary * stepReal
                    wReal = next
                }
                start += length
            }
            length *= 2
        }
    }
}

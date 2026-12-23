import Foundation

/// The whole voice chain for one `VoiceEffectSpec`, on mono float audio, in streaming blocks:
/// formant and pitch shift, ring modulation, chorus, comb, EQ, compressor, room, limiter.
///
/// Every added effect is parallel to the voice (dry at full level, wet added on top), so words stay clear.
/// A neutral spec returns its input untouched, bit for bit. Otherwise output is aligned with input but lags
/// it by up to `latencySamples` until `finish` hands over the rest of the line. `pace` is not applied here:
/// speaking speed belongs to the engine that makes the speech.
///
/// Not for a realtime audio thread (it allocates). The app runs it before a buffer is queued for playback.
public struct VoiceEffectProcessor: Sendable {
    public static let maximumTailSeconds = 2.0
    private static let lookaheadSeconds = 0.0015

    public let spec: VoiceEffectSpec
    public let sampleRate: Double
    /// The most audio the chain ever holds back.
    public let latencySamples: Int

    private var shifter: SpectralEnvelopeShifter?
    private var ringPhase = 0.0
    private var chorusLine: [Double]
    private var chorusIndex = 0
    private var chorusPhase = 0.0
    private var combLine: [Double]
    private var combIndex = 0
    private var equaliser: [Biquad]
    private var envelope = 0.0
    private var room: Room?
    private var limiter: Limiter

    public init(spec: VoiceEffectSpec, sampleRate: Double) {
        self.spec = spec
        let rate = SpectralEnvelopeShifter.safe(sampleRate)
        self.sampleRate = rate
        if spec.pitchCents != 0 || spec.formantRatio != 1 {
            shifter = SpectralEnvelopeShifter(sampleRate: rate, pitchCents: spec.pitchCents, formantRatio: spec.formantRatio)
        }
        chorusLine = [Double](repeating: 0, count: Int(rate * 0.025) + 4)
        combLine = [Double](repeating: 0, count: max(1, Int(rate * (spec.comb?.delayMs ?? 5) / 1_000)))
        equaliser = spec.eq.map { Self.filter($0, rate) }
        if let reverb = spec.reverb, reverb.mix > 0 { room = Room(reverb, rate) }
        let ahead = max(TruePeak.taps, Int(rate * Self.lookaheadSeconds))
        limiter = Limiter(ceiling: pow(10, (spec.limiter?.ceilingDB ?? -1) / 20), lookahead: ahead, sampleRate: rate)
        latencySamples = spec.isNeutral ? 0 : (shifter?.latencySamples ?? 0) + ahead
    }

    public var isNeutral: Bool { spec.isNeutral }

    /// Processes the next block. The result may be shorter than the input: the rest comes later.
    public mutating func process(_ input: [Float]) -> [Float] {
        guard !isNeutral else { return input }
        let moved = shifter?.process(input) ?? input
        return shape(moved)
    }

    /// Ends the line: everything still held, then `tailSeconds` of ring-out, faded to nothing. Starts over.
    /// A neutral chain holds nothing and returns nothing.
    public mutating func finish(tailSeconds: Double = 0.6) -> [Float] {
        guard !isNeutral else { return [] }
        let seconds = tailSeconds.isNaN ? 0 : min(Self.maximumTailSeconds, max(0, tailSeconds))
        let tail = Int(seconds * sampleRate)
        var out: [Float] = []
        if var held = shifter {
            out = shape(held.finish())
            shifter = held
        }
        out += shape([Float](repeating: 0, count: tail))
        out += limiter.drain()
        let fade = min(tail, Int(sampleRate * 0.02), out.count)
        for index in 0..<fade { out[out.count - 1 - index] *= Float(index) / Float(fade) }
        reset()
        return out
    }

    /// Forgets the line in progress (barge-in, stop, device change).
    public mutating func reset() {
        self = VoiceEffectProcessor(spec: spec, sampleRate: sampleRate)
    }

    private mutating func shape(_ input: [Float]) -> [Float] {
        var out: [Float] = []
        out.reserveCapacity(input.count)
        let turn = 2 * Double.pi
        for sample in input {
            var x = SpectralEnvelopeShifter.clean(sample)
            if let ring = spec.ringModulation, ring.mix > 0 {
                x += ring.mix * x * sin(ringPhase)
                ringPhase = (ringPhase + turn * ring.frequencyHz / sampleRate).truncatingRemainder(dividingBy: turn)
            }
            if let chorus = spec.chorus, chorus.mix > 0 {
                chorusLine[chorusIndex] = x
                let delay = (0.011 + chorus.depthMs / 1_000 * sin(chorusPhase)) * sampleRate
                var position = Double(chorusIndex) - min(Double(chorusLine.count - 2), max(1, delay))
                if position < 0 { position += Double(chorusLine.count) }
                let low = Int(position) % chorusLine.count
                let fraction = position - position.rounded(.down)
                let wet = chorusLine[low] * (1 - fraction) + chorusLine[(low + 1) % chorusLine.count] * fraction
                x += chorus.mix * wet
                chorusIndex = (chorusIndex + 1) % chorusLine.count
                chorusPhase = (chorusPhase + turn * chorus.rateHz / sampleRate).truncatingRemainder(dividingBy: turn)
            }
            if let comb = spec.comb, comb.mix > 0 {
                let echo = combLine[combIndex]
                combLine[combIndex] = x + comb.feedback * echo
                combIndex = (combIndex + 1) % combLine.count
                x += comb.mix * echo
            }
            for index in equaliser.indices { x = equaliser[index].run(x) }
            if let compressor = spec.compressor { x *= gain(compressor, for: x) }
            if var space = room {
                room = nil
                x += space.run(x)
                room = space
            }
            if let value = limiter.run(Float(x)) { out.append(value) }
        }
        return out
    }

    private mutating func gain(_ compressor: VoiceCompressor, for x: Double) -> Double {
        let level = abs(x)
        let seconds = (level > envelope ? compressor.attackMs : compressor.releaseMs) / 1_000
        envelope = level + (envelope - level) * exp(-1 / (seconds * sampleRate))
        let over = 20 * log10(max(envelope, 1e-9)) - compressor.thresholdDB
        let reduction = over > 0 ? over * (1 - 1 / compressor.ratio) : 0
        return pow(10, (compressor.makeupDB - reduction) / 20)
    }

    /// The standard audio EQ cookbook filters.
    private static func filter(_ band: VoiceEQBand, _ rate: Double) -> Biquad {
        let frequency = min(band.frequencyHz, rate * 0.45)
        let w = 2 * Double.pi * frequency / rate
        let cosine = cos(w), alpha = sin(w) / (2 * band.q)
        let a = pow(10, band.gainDB / 40)
        let slope = 2 * a.squareRoot() * alpha
        let b0, b1, b2, a0, a1, a2: Double
        switch band.kind {
        case .highPass:
            (b0, b1, b2) = ((1 + cosine) / 2, -(1 + cosine), (1 + cosine) / 2)
            (a0, a1, a2) = (1 + alpha, -2 * cosine, 1 - alpha)
        case .lowPass:
            (b0, b1, b2) = ((1 - cosine) / 2, 1 - cosine, (1 - cosine) / 2)
            (a0, a1, a2) = (1 + alpha, -2 * cosine, 1 - alpha)
        case .peak:
            (b0, b1, b2) = (1 + alpha * a, -2 * cosine, 1 - alpha * a)
            (a0, a1, a2) = (1 + alpha / a, -2 * cosine, 1 - alpha / a)
        case .lowShelf:
            b0 = a * ((a + 1) - (a - 1) * cosine + slope)
            b1 = 2 * a * ((a - 1) - (a + 1) * cosine)
            b2 = a * ((a + 1) - (a - 1) * cosine - slope)
            a0 = (a + 1) + (a - 1) * cosine + slope
            a1 = -2 * ((a - 1) + (a + 1) * cosine)
            a2 = (a + 1) + (a - 1) * cosine - slope
        case .highShelf:
            b0 = a * ((a + 1) + (a - 1) * cosine + slope)
            b1 = -2 * a * ((a - 1) + (a + 1) * cosine)
            b2 = a * ((a + 1) + (a - 1) * cosine - slope)
            a0 = (a + 1) - (a - 1) * cosine + slope
            a1 = 2 * ((a - 1) - (a + 1) * cosine)
            a2 = (a + 1) - (a - 1) * cosine - slope
        }
        return Biquad(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
    }
}

/// A small dark room: four damped combs and two all-passes (the Schroeder arrangement), made from
/// numbers, not from a recording of any space.
private struct Room: Sendable {
    private struct Line: Sendable {
        var buffer: [Double]
        var index = 0
        var low = 0.0

        init(_ seconds: Double, _ rate: Double) {
            buffer = [Double](repeating: 0, count: max(1, Int(seconds * rate)))
        }

        mutating func advance() { index = (index + 1) % buffer.count }
    }

    private var combs: [Line]
    private var passes: [Line]
    private let feedback: Double
    private let damping: Double
    private let mix: Double

    init(_ reverb: VoiceReverb, _ rate: Double) {
        combs = [0.0297, 0.0371, 0.0411, 0.0437].map { Line($0, rate) }
        passes = [0.005, 0.0017].map { Line($0, rate) }
        feedback = 0.6 + 0.28 * reverb.roomSize
        damping = 0.7 * reverb.damping
        mix = reverb.mix
    }

    /// The wet signal only.
    mutating func run(_ x: Double) -> Double {
        var sum = 0.0
        for index in combs.indices {
            let echo = combs[index].buffer[combs[index].index]
            combs[index].low = echo * (1 - damping) + combs[index].low * damping
            combs[index].buffer[combs[index].index] = x + combs[index].low * feedback
            combs[index].advance()
            sum += echo
        }
        var out = sum / 4
        for index in passes.indices {
            let held = passes[index].buffer[passes[index].index]
            passes[index].buffer[passes[index].index] = out + held * 0.5
            passes[index].advance()
            out = held - out * 0.5
        }
        // Keep a long silence from decaying into very slow denormal numbers.
        if abs(out) < 1e-12 { out = 0 }
        return mix * out
    }
}

/// A look-ahead peak limiter that also watches the signal between samples. The gain is the smallest
/// needed anywhere in the look-ahead window, averaged over the same window, so it is down before a peak
/// arrives and no sample can pass the ceiling.
private struct Limiter: Sendable {
    private let ceiling: Double
    private let release: Double
    private var audio: [Float]
    private var needed: [Double]
    private var smallest: [Double]
    private var recent = [Float](repeating: 0, count: TruePeak.taps)
    private var recentIndex = 0
    private var index = 0
    private var sum: Double
    private var held = 1.0
    private var waiting = 0

    init(ceiling: Double, lookahead: Int, sampleRate: Double) {
        self.ceiling = ceiling
        release = 1 - exp(-1 / (0.06 * sampleRate))
        audio = [Float](repeating: 0, count: lookahead + 1)
        needed = [Double](repeating: 1, count: lookahead + 1)
        smallest = needed
        sum = Double(lookahead + 1)
    }

    /// The next limited sample, once the look-ahead has filled.
    mutating func run(_ x: Float) -> Float? {
        let size = audio.count
        audio[index] = x
        recent[recentIndex] = x
        let peak = Double(max(abs(x), TruePeak.between(recent, newest: recentIndex)))
        recentIndex = (recentIndex + 1) % recent.count
        // A little under the ceiling leaves room for what the interpolation does not see.
        needed[index] = peak > ceiling * 0.97 ? ceiling * 0.97 / peak : 1
        var low = 1.0
        for value in needed where value < low { low = value }
        held = min(low, held + (1 - held) * release)
        sum += held - smallest[index]
        smallest[index] = held
        index = (index + 1) % size
        if index == 0 { sum = smallest.reduce(0, +) }
        if waiting < size - 1 {
            waiting += 1
            return nil
        }
        let limit = Float(ceiling)
        return min(limit, max(-limit, audio[index] * Float(sum / Double(size))))
    }

    /// The samples still inside the look-ahead.
    mutating func drain() -> [Float] {
        var out: [Float] = []
        let count = waiting
        while out.count < count {
            if let value = run(0) { out.append(value) }
        }
        return out
    }
}

/// The two original characters, as numbers. Synthetic: no actor, film or reference clip is behind them.
public enum VoiceEffectPresets {
    /// A calm butler: the speaker's own size, a touch lower, clear and close.
    public static let steward = VoiceEffectSpec(
        pitchCents: -60, pace: 0.98,
        eq: [VoiceEQBand(kind: .highPass, frequencyHz: 75),
             VoiceEQBand(kind: .peak, frequencyHz: 300, gainDB: -2, q: 1),
             VoiceEQBand(kind: .peak, frequencyHz: 2_800, gainDB: 2.5, q: 0.9),
             VoiceEQBand(kind: .highShelf, frequencyHz: 8_000, gainDB: 2)],
        compressor: VoiceCompressor(thresholdDB: -20, ratio: 3, attackMs: 5, releaseMs: 80, makeupDB: 6.5),
        chorus: VoiceChorus(rateHz: 0.25, depthMs: 0.6, mix: 0.08),
        reverb: VoiceReverb(roomSize: 0.2, damping: 0.6, mix: 0.05),
        limiter: VoiceLimiter(ceilingDB: -1))

    /// A huge machine: a bigger body (lower formants), a lower voice, a slow metallic edge and a dark hall.
    public static let monolith = scaledMonolith(1)

    /// The Settings effect slider: 75 percent is Monolith as designed, less is closer to the plain voice.
    public static func ultron(_ parameters: UltronEffectParameters) -> VoiceEffectSpec {
        guard !parameters.isNeutral else { return .neutral }
        // `make` sets the distortion mix to a tenth of the slider's fraction: the slider read back.
        let percent = (Double(parameters.distortionWetPercent) * 10).rounded()
        return percent > 0 ? scaledMonolith(percent / Double(UltronEffectParameters.defaultPercent)) : .neutral
    }

    private static func scaledMonolith(_ s: Double) -> VoiceEffectSpec {
        VoiceEffectSpec(
            pitchCents: -300 * s, formantRatio: 1 - 0.1 * s, pace: 0.9,
            eq: [VoiceEQBand(kind: .lowShelf, frequencyHz: 120, gainDB: 4 * s),
                 VoiceEQBand(kind: .peak, frequencyHz: 350, gainDB: -3 * s, q: 1),
                 VoiceEQBand(kind: .peak, frequencyHz: 3_200, gainDB: 3.5 * s, q: 0.9)],
            compressor: VoiceCompressor(thresholdDB: -22, ratio: 1 + 3 * s, attackMs: 3, releaseMs: 120, makeupDB: 9 * s),
            ringModulation: VoiceRingModulation(frequencyHz: 42, mix: 0.12 * s),
            chorus: VoiceChorus(rateHz: 0.4, depthMs: 1.2, mix: 0.22 * s),
            comb: VoiceComb(delayMs: 6.5, feedback: 0.3, mix: 0.12 * s),
            reverb: VoiceReverb(roomSize: 0.75, damping: 0.8, mix: 0.1 * s),
            limiter: VoiceLimiter(ceilingDB: -1))
    }
}

import Foundation

/// A persona's voice processing, as data. Every value is clamped to a safe range by both the
/// initialisers and the decoder, and a non-finite value becomes the field's default, so a spec can
/// always be handed to the audio chain. Wrong types and unknown EQ kinds still throw.
///
/// An absent effect (nil) is off. `neutral` has everything off, including the limiter, so that the
/// chain can pass audio through bit for bit; the chain decides what protection a processed voice needs.

private func clamped(_ value: Double, _ range: ClosedRange<Double>, or fallback: Double) -> Double {
    value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : fallback
}

public struct VoiceEQBand: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case highPass, lowShelf, peak, highShelf, lowPass }

    public let kind: Kind
    /// 20 to 20 000 Hz.
    public let frequencyHz: Double
    /// -12 to 12 dB.
    public let gainDB: Double
    /// 0.1 to 10.
    public let q: Double

    public init(kind: Kind, frequencyHz: Double, gainDB: Double = 0, q: Double = 0.707) {
        self.kind = kind
        self.frequencyHz = clamped(frequencyHz, 20...20_000, or: 1000)
        self.gainDB = clamped(gainDB, -12...12, or: 0)
        self.q = clamped(q, 0.1...10, or: 0.707)
    }

    private enum CodingKeys: String, CodingKey { case kind, frequencyHz, gainDB, q }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try c.decode(Kind.self, forKey: .kind),
                  frequencyHz: try c.decode(Double.self, forKey: .frequencyHz),
                  gainDB: try c.decodeIfPresent(Double.self, forKey: .gainDB) ?? 0,
                  q: try c.decodeIfPresent(Double.self, forKey: .q) ?? 0.707)
    }
}

public struct VoiceCompressor: Codable, Equatable, Sendable {
    public let thresholdDB: Double
    public let ratio: Double
    public let attackMs: Double
    public let releaseMs: Double
    public let makeupDB: Double

    public init(thresholdDB: Double = -18, ratio: Double = 2, attackMs: Double = 10,
                releaseMs: Double = 120, makeupDB: Double = 0) {
        self.thresholdDB = clamped(thresholdDB, -60...0, or: -18)
        self.ratio = clamped(ratio, 1...20, or: 2)
        self.attackMs = clamped(attackMs, 0.1...200, or: 10)
        self.releaseMs = clamped(releaseMs, 10...1000, or: 120)
        self.makeupDB = clamped(makeupDB, 0...12, or: 0)
    }

    private enum CodingKeys: String, CodingKey { case thresholdDB, ratio, attackMs, releaseMs, makeupDB }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(thresholdDB: try c.decodeIfPresent(Double.self, forKey: .thresholdDB) ?? -18,
                  ratio: try c.decodeIfPresent(Double.self, forKey: .ratio) ?? 2,
                  attackMs: try c.decodeIfPresent(Double.self, forKey: .attackMs) ?? 10,
                  releaseMs: try c.decodeIfPresent(Double.self, forKey: .releaseMs) ?? 120,
                  makeupDB: try c.decodeIfPresent(Double.self, forKey: .makeupDB) ?? 0)
    }
}

/// Ring modulation mixed in parallel with the dry voice; the dry signal is never replaced.
public struct VoiceRingModulation: Codable, Equatable, Sendable {
    public let frequencyHz: Double
    /// Wet level, 0 to 0.5.
    public let mix: Double

    public init(frequencyHz: Double, mix: Double) {
        self.frequencyHz = clamped(frequencyHz, 20...2000, or: 50)
        self.mix = clamped(mix, 0...0.5, or: 0)
    }

    private enum CodingKeys: String, CodingKey { case frequencyHz, mix }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(frequencyHz: try c.decode(Double.self, forKey: .frequencyHz),
                  mix: try c.decodeIfPresent(Double.self, forKey: .mix) ?? 0)
    }
}

public struct VoiceChorus: Codable, Equatable, Sendable {
    public let rateHz: Double
    public let depthMs: Double
    public let mix: Double

    public init(rateHz: Double, depthMs: Double, mix: Double) {
        self.rateHz = clamped(rateHz, 0.05...5, or: 0.8)
        self.depthMs = clamped(depthMs, 0...10, or: 0)
        self.mix = clamped(mix, 0...0.5, or: 0)
    }

    private enum CodingKeys: String, CodingKey { case rateHz, depthMs, mix }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(rateHz: try c.decodeIfPresent(Double.self, forKey: .rateHz) ?? 0.8,
                  depthMs: try c.decodeIfPresent(Double.self, forKey: .depthMs) ?? 0,
                  mix: try c.decodeIfPresent(Double.self, forKey: .mix) ?? 0)
    }
}

public struct VoiceComb: Codable, Equatable, Sendable {
    public let delayMs: Double
    /// Capped at 0.7 so the filter cannot run away.
    public let feedback: Double
    public let mix: Double

    public init(delayMs: Double, feedback: Double, mix: Double) {
        self.delayMs = clamped(delayMs, 0.5...30, or: 5)
        self.feedback = clamped(feedback, 0...0.7, or: 0)
        self.mix = clamped(mix, 0...0.5, or: 0)
    }

    private enum CodingKeys: String, CodingKey { case delayMs, feedback, mix }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(delayMs: try c.decodeIfPresent(Double.self, forKey: .delayMs) ?? 5,
                  feedback: try c.decodeIfPresent(Double.self, forKey: .feedback) ?? 0,
                  mix: try c.decodeIfPresent(Double.self, forKey: .mix) ?? 0)
    }
}

public struct VoiceReverb: Codable, Equatable, Sendable {
    public let roomSize: Double
    public let damping: Double
    /// Capped at 0.4 to keep speech clear.
    public let mix: Double

    public init(roomSize: Double, damping: Double, mix: Double) {
        self.roomSize = clamped(roomSize, 0...1, or: 0)
        self.damping = clamped(damping, 0...1, or: 0.5)
        self.mix = clamped(mix, 0...0.4, or: 0)
    }

    private enum CodingKeys: String, CodingKey { case roomSize, damping, mix }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(roomSize: try c.decodeIfPresent(Double.self, forKey: .roomSize) ?? 0,
                  damping: try c.decodeIfPresent(Double.self, forKey: .damping) ?? 0.5,
                  mix: try c.decodeIfPresent(Double.self, forKey: .mix) ?? 0)
    }
}

public struct VoiceLimiter: Codable, Equatable, Sendable {
    /// -12 to -1 dBFS.
    public let ceilingDB: Double

    public init(ceilingDB: Double = -1) {
        self.ceilingDB = clamped(ceilingDB, -12 ... -1, or: -1)
    }

    private enum CodingKeys: String, CodingKey { case ceilingDB }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(ceilingDB: try c.decodeIfPresent(Double.self, forKey: .ceilingDB) ?? -1)
    }
}

public struct VoiceEffectSpec: Codable, Equatable, Sendable {
    /// Extra bands are dropped.
    public static let maximumEQBands = 8

    /// -600 to 600 cents; 0 is unchanged.
    public let pitchCents: Double
    /// Spectral envelope scale, 0.7 to 1.4; 1 is unchanged.
    public let formantRatio: Double
    /// Speaking speed, 0.7 to 1.3; 1 is unchanged.
    public let pace: Double
    public let eq: [VoiceEQBand]
    public let compressor: VoiceCompressor?
    public let ringModulation: VoiceRingModulation?
    public let chorus: VoiceChorus?
    public let comb: VoiceComb?
    public let reverb: VoiceReverb?
    public let limiter: VoiceLimiter?

    public static let neutral = VoiceEffectSpec()

    public var isNeutral: Bool { self == .neutral }

    public init(pitchCents: Double = 0, formantRatio: Double = 1, pace: Double = 1, eq: [VoiceEQBand] = [],
                compressor: VoiceCompressor? = nil, ringModulation: VoiceRingModulation? = nil,
                chorus: VoiceChorus? = nil, comb: VoiceComb? = nil, reverb: VoiceReverb? = nil,
                limiter: VoiceLimiter? = nil) {
        self.pitchCents = clamped(pitchCents, -600...600, or: 0)
        self.formantRatio = clamped(formantRatio, 0.7...1.4, or: 1)
        self.pace = clamped(pace, 0.7...1.3, or: 1)
        self.eq = Array(eq.prefix(Self.maximumEQBands))
        self.compressor = compressor
        self.ringModulation = ringModulation
        self.chorus = chorus
        self.comb = comb
        self.reverb = reverb
        self.limiter = limiter
    }

    private enum CodingKeys: String, CodingKey {
        case pitchCents, formantRatio, pace, eq, compressor, ringModulation, chorus, comb, reverb, limiter
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var bands: [VoiceEQBand] = []
        if c.contains(.eq), try !c.decodeNil(forKey: .eq) {
            var list = try c.nestedUnkeyedContainer(forKey: .eq)
            // Stop at the limit: the rest of a hostile list is never built.
            while !list.isAtEnd, bands.count < Self.maximumEQBands {
                bands.append(try list.decode(VoiceEQBand.self))
            }
        }
        self.init(pitchCents: try c.decodeIfPresent(Double.self, forKey: .pitchCents) ?? 0,
                  formantRatio: try c.decodeIfPresent(Double.self, forKey: .formantRatio) ?? 1,
                  pace: try c.decodeIfPresent(Double.self, forKey: .pace) ?? 1,
                  eq: bands,
                  compressor: try c.decodeIfPresent(VoiceCompressor.self, forKey: .compressor),
                  ringModulation: try c.decodeIfPresent(VoiceRingModulation.self, forKey: .ringModulation),
                  chorus: try c.decodeIfPresent(VoiceChorus.self, forKey: .chorus),
                  comb: try c.decodeIfPresent(VoiceComb.self, forKey: .comb),
                  reverb: try c.decodeIfPresent(VoiceReverb.self, forKey: .reverb),
                  limiter: try c.decodeIfPresent(VoiceLimiter.self, forKey: .limiter))
    }
}

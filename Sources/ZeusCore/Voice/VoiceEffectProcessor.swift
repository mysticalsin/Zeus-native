import Foundation

/// Stub: replaced by the real chain after the failing tests are committed.
public struct VoiceEffectProcessor: Sendable {
    public let spec: VoiceEffectSpec
    public let sampleRate: Double
    public let latencySamples: Int

    public init(spec: VoiceEffectSpec, sampleRate: Double) {
        self.spec = spec
        self.sampleRate = sampleRate
        latencySamples = Int(sampleRate.isFinite ? min(sampleRate, 192_000) : 24_000)
    }

    public mutating func process(_ input: [Float]) -> [Float] { [Float](repeating: 0, count: input.count) }
    public mutating func finish(tailSeconds: Double = 0.6) -> [Float] { [] }
    public mutating func reset() {}
}

public enum VoiceEffectPresets {
    public static let steward = VoiceEffectSpec.neutral
    public static let monolith = VoiceEffectSpec.neutral

    public static func ultron(_ parameters: UltronEffectParameters) -> VoiceEffectSpec { .neutral }
}

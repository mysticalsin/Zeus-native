import Foundation

/// Stub: replaced by the real shifter after the failing tests are committed.
public struct SpectralEnvelopeShifter: Sendable {
    public let latencySamples: Int

    public init(sampleRate: Double, pitchCents: Double, formantRatio: Double) {
        latencySamples = 0
    }

    public mutating func process(_ input: [Float]) -> [Float] { [Float](repeating: 0, count: input.count) }
    public mutating func finish() -> [Float] { [] }
}

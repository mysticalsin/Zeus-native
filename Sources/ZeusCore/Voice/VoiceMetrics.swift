import Foundation

/// Stub: replaced by the real measurements after the failing tests are committed.
public struct VoiceMetrics: Equatable, Sendable {
    public var f0Hz: Double?
    public var formant1Hz: Double?
    public var formant2Hz: Double?
    public var spectralCentroidHz: Double = 0
    public var truePeakDBTP: Double = -200
    public var loudnessLUFS: Double = -200
    public var crestFactorDB: Double = 0

    public static func measure(_ samples: [Float], sampleRate: Double) -> VoiceMetrics { VoiceMetrics() }
}

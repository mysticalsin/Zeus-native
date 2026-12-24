import Foundation

/// Stub: replaced by the serial worker after the failing tests are committed.
public final class VoiceEffectWorker: Sendable {
    public static let sliceSeconds = 0.25

    public init(sampleRate: Double) {}

    public static func slices(_ samples: [Float], sampleRate: Double) -> [[Float]] { [samples] }
    public func discard(before generation: Int) {}
    public func process(_ samples: [Float], spec: VoiceEffectSpec, generation: Int,
                        then deliver: @escaping @Sendable ([Float]) -> Void) {}
    public func finish(spec: VoiceEffectSpec, generation: Int, tailSeconds: Double,
                       then deliver: @escaping @Sendable ([Float]) -> Void) {}
}

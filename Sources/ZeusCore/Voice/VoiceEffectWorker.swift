import Foundation

/// Runs `VoiceEffectProcessor` on one serial queue, off the main actor, so results come back in the
/// order the audio went in. A job belongs to a generation: `discard(before:)` drops every job of an
/// older one that has not started, and a new generation starts from an empty processor.
/// `processor` and `held` are touched only on `queue`; `oldest` only under `lock`.
public final class VoiceEffectWorker: @unchecked Sendable {
    /// Long audio is processed in pieces of this length, so its start can play before the rest is done.
    public static let sliceSeconds = 0.25

    private let queue = DispatchQueue(label: "zeus.voice-effect", qos: .userInitiated)
    private let lock = NSLock()
    private let sampleRate: Double
    private var oldest = 0
    private var held = 0
    private var processor: VoiceEffectProcessor

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        processor = VoiceEffectProcessor(spec: .neutral, sampleRate: sampleRate)
    }

    public static func slices(_ samples: [Float], sampleRate: Double) -> [[Float]] {
        let size = max(1, Int(sampleRate * sliceSeconds))
        return stride(from: 0, to: samples.count, by: size).map { Array(samples[$0..<min(samples.count, $0 + size)]) }
    }

    public func discard(before generation: Int) {
        lock.withLock { oldest = max(oldest, generation) }
    }

    /// `deliver` runs on the worker's queue, and not at all for a discarded generation.
    public func process(_ samples: [Float], spec: VoiceEffectSpec, generation: Int,
                        then deliver: @escaping @Sendable ([Float]) -> Void) {
        run(spec: spec, generation: generation, then: deliver) { $0.process(samples) }
    }

    /// The end of a line: what the processor still holds, then the ring-out.
    public func finish(spec: VoiceEffectSpec, generation: Int, tailSeconds: Double,
                       then deliver: @escaping @Sendable ([Float]) -> Void) {
        run(spec: spec, generation: generation, then: deliver) { $0.finish(tailSeconds: tailSeconds) }
    }

    private func run(spec: VoiceEffectSpec, generation: Int, then deliver: @escaping @Sendable ([Float]) -> Void,
                     _ work: @escaping @Sendable (inout VoiceEffectProcessor) -> [Float]) {
        queue.async { [self] in
            guard generation >= lock.withLock({ oldest }) else { return }
            if spec != processor.spec {
                processor = VoiceEffectProcessor(spec: spec, sampleRate: sampleRate)
            } else if generation != held {
                processor.reset()
            }
            held = generation
            deliver(work(&processor))
        }
    }
}

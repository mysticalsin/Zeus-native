import Foundation

/// Where the desktop agent's speed has to land. Targets only: each number is the "Zeus p50 / p95" column of
/// the Desktop speed plan's latency table (Apple Silicon, warm, push-to-talk), and the lane that moves it is
/// named beside it. None of them is a measurement. `DesktopBench` measures today's counts against the
/// synthetic desktop, and the `target_*` tests turn green lane by lane as each one is met.
public enum DesktopLatencyBudget {
    /// A p50 and a p95 target in milliseconds.
    public struct Target: Sendable, Equatable {
        public let p50Ms: Double
        public let p95Ms: Double

        public init(p50Ms: Double, p95Ms: Double) {
            self.p50Ms = p50Ms
            self.p95Ms = p95Ms
        }

        /// A measured sample meets the target when it is at or under the p50.
        public func isMet(by valueMs: Double) -> Bool { valueMs <= p50Ms }
    }

    /// Key-up to transcript (L5, early transcription).
    public static let keyUpToTranscript = Target(p50Ms: 80, p95Ms: 200)
    /// Transcript to a tier decision (L4, tiered router). Sub-millisecond.
    public static let route = Target(p50Ms: 0.3, p95Ms: 1)
    /// Transcript to the first visible action on a local path (L1, L2, L4).
    public static let localTranscriptToAction = Target(p50Ms: 30, p95Ms: 70)
    /// Key-up to the first visible action on a local path.
    public static let localKeyUpToAction = Target(p50Ms: 120, p95Ms: 280)
    /// Key-up to the first action on a cloud model path (L6).
    public static let modelKeyUpToFirstAction = Target(p50Ms: 900, p95Ms: 1_500)
    /// Key-up to the first action with a local decider (L9).
    public static let localDeciderKeyUpToFirstAction = Target(p50Ms: 250, p95Ms: 500)
    /// One frame read (L1, persistent single-display stream). Encoding is off the action path.
    public static let frameRead = Target(p50Ms: 2, p95Ms: 17)
    /// An Accessibility read served from the element cache (L2).
    public static let axCached = Target(p50Ms: 1, p95Ms: 3)
    /// A cold Accessibility walk (L2).
    public static let axCold = Target(p50Ms: 40, p95Ms: 120)
    /// Post-action verification after a keyboard action (L1, settle by quiet).
    public static let verifyKeyboard = Target(p50Ms: 60, p95Ms: 250)
    /// Post-action verification after a pointer action (L1).
    public static let verifyPointer = Target(p50Ms: 120, p95Ms: 400)
    /// Stop or takeover to acknowledged (L3, event-based monitor).
    public static let stopAck = Target(p50Ms: 4, p95Ms: 10)

    /// Frame reads per mutating step: one (L1). Observe, patch recheck and verify share the stream.
    public static let capturesPerStep = 1
    /// JPEG decodes per step on the action path: none (L1). A frame stays a `CGImage` until a model needs a JPEG.
    public static let jpegDecodesPerStep = 0
    /// Fixed sleeps per step: none (L1 settle by quiet, L3 event input).
    public static let fixedSleepMsPerStep = 0
}

import Foundation

/// What one desktop turn cost, counted at the `DesktopHost` seam and in the model call sites. Plain integers:
/// bumping one is an add, so the executor and agent can count on the action path. No text, names or paths.
public struct DesktopRunCounters: Equatable, Sendable {
    /// Frame reads from the host: a read of the frame stream, or a one-shot capture on the fallback path.
    /// A cached frame is not a read.
    public var screenshots = 0
    /// The reads in `screenshots` that were made inside a step (the post-review recheck, verification, a
    /// screenshot copy), as opposed to the observation a round starts from.
    public var actionPathFrameReads = 0
    public var jpegEncodes = 0
    public var jpegDecodes = 0
    /// Requests sent to a model (one per round trip, a JSON retry counts again).
    public var modelCalls = 0
    /// Request body bytes handed to a model: prompt, history and every attached JPEG.
    public var bytesUploaded = 0
    /// Synthetic pointer moves and clicks posted (an AXPress moves nothing).
    public var pointerMoves = 0
    /// Times the frontmost app changed because of an action (opening an app).
    public var focusChanges = 0
    /// Every input event posted to the system: moves, clicks, scrolls, chords, text chunks.
    public var hidPosts = 0
    /// Action steps the executor ran, and how many of them took no screenshot.
    public var steps = 0
    public var screenlessSteps = 0
    /// Steps whose "done" was backed by a checked predicate. Zero today: verification compares frames.
    public var predicateBackedSteps = 0

    /// Event timestamps the taps could not trust, so a stop or takeover was timed from "now" instead of from the
    /// event. Should stay 0; a count here means the stop latency it reports is a lower bound.
    public var eventTimeFallbacks = 0

    public init() {}

    /// M2: share of steps with no screenshot and no model call. A step in a turn that called a model follows
    /// that call, so only a model-free turn can count a step as free.
    public var steplessShare: Double {
        guard steps > 0, modelCalls == 0 else { return 0 }
        return Double(screenlessSteps) / Double(steps)
    }

    /// M2: the turn sent no bytes to any network model.
    public var zeroNetworkBytes: Bool { bytesUploaded == 0 && modelCalls == 0 }
}

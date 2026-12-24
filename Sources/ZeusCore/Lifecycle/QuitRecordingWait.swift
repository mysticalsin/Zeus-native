import Foundation

/// What quitting (or logging out, or restarting) must wait for, so a live recording is never lost.
public struct QuitRecordingWait: Equatable, Sendable {
    public let meeting: Bool
    public let screen: Bool

    public init(scribe: ScribePhase, scribeSaveFailed: Bool, screenRecording: Bool) {
        switch scribe {
        case .recording, .ending: meeting = true
        // A save that already failed cannot finish by waiting.
        case .processing: meeting = !scribeSaveFailed
        case .idle, .starting, .complete, .failed: meeting = false
        }
        screen = screenRecording
    }

    public var isEmpty: Bool { !meeting && !screen }

    /// Why Zeus is still open, in plain words; nil when there is nothing to wait for.
    public var reason: String? {
        guard !isEmpty else { return nil }
        let what = [meeting ? "meeting" : nil, screen ? "screen recording" : nil].compactMap { $0 }
        return "Zeus is saving your \(what.joined(separator: " and ")) before it quits. This can take up to a minute."
    }

    /// Polls until `done`, for at most `limit` seconds. False when time ran out.
    @MainActor
    public static func wait(limit: Double, step: Double, sleep: (Double) async -> Void, done: () -> Bool) async -> Bool {
        var waited = 0.0
        while !done() {
            guard waited < limit else { return false }
            await sleep(step)
            waited += step
        }
        return true
    }
}

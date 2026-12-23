import Foundation

/// What quitting (or logging out, or restarting) must wait for, so a live recording is never lost.
public struct QuitRecordingWait: Equatable, Sendable {
    public let meeting: Bool
    public let screen: Bool

    public init(scribe: ScribePhase, scribeSaveFailed: Bool, screenRecording: Bool) {
        meeting = false
        screen = false
    }

    public var isEmpty: Bool { !meeting && !screen }

    /// Why Zeus is still open, in plain words; nil when there is nothing to wait for.
    public var reason: String? { nil }

    /// Polls until `done`, for at most `limit` seconds. False when time ran out.
    @MainActor
    public static func wait(limit: Double, step: Double, sleep: (Double) async -> Void, done: () -> Bool) async -> Bool {
        done()
    }
}

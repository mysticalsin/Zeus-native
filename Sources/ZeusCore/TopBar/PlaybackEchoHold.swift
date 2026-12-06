import Foundation

/// After a play or pause press, the bar shows the new state at once. A sample that still has the
/// old state inside this window is the echo of that press: a probe that started too early, or a
/// notification that left before the player applied the command. It is dropped. A matching sample,
/// a different source, a removal, and anything after the window are kept.
public struct PlaybackEchoHold: Equatable, Sendable {
    public var source: NowPlayingSource
    public var expectsPlaying: Bool
    public var until: Date

    /// Covers the player script's 3 second bound. The read scheduled after that script can still
    /// correct a press the player refused.
    public static let window: TimeInterval = 3.5

    public init(source: NowPlayingSource, expectsPlaying: Bool, now: Date) {
        self.source = source
        self.expectsPlaying = expectsPlaying
        until = now.addingTimeInterval(Self.window)
    }

    public func keeps(source: NowPlayingSource, isPlaying: Bool?, now: Date) -> Bool {
        guard now < until, source == self.source, let isPlaying else { return true }
        return isPlaying == expectsPlaying
    }
}

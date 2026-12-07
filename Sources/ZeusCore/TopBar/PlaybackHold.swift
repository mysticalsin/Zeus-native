import Foundation

/// Keeps the music bar's play/pause guess steady until the player agrees.
///
/// A play or pause is shown at once. The next sample from the player often still
/// has the old state and an older position. That sample must not flip the button
/// or rewind the bar. A sample that matches the guess, a different track, another
/// source, or a sample after the hold, wins and the hold ends.
public enum PlaybackHold {
    /// How long a contradicting sample is ignored. Long enough for the player's
    /// own notification, short enough that a failed command can show again.
    public static let seconds: TimeInterval = 1.6

    public struct Latch: Equatable, Sendable {
        public var source: NowPlayingSource
        public var title: String
        public var trackID: String?
        public var isPlaying: Bool
        public var position: Double
        public var positionAt: Date
        public var until: Date

        public init(source: NowPlayingSource, title: String, trackID: String?, isPlaying: Bool,
                    position: Double, positionAt: Date, until: Date) {
            self.source = source
            self.title = title
            self.trackID = trackID
            self.isPlaying = isPlaying
            self.position = position
            self.positionAt = positionAt
            self.until = until
        }
    }

    public static func begin(_ item: NowPlaying, now: Date) -> Latch {
        Latch(source: item.source, title: item.title, trackID: item.trackID, isPlaying: item.isPlaying,
              position: item.position, positionAt: item.positionAt, until: now.addingTimeInterval(seconds))
    }

    /// The sample to store, and the latch that remains.
    /// A different source leaves the latch as it was and returns the sample unchanged.
    public static func reconcile(sample: NowPlaying, latch: Latch?, now: Date) -> (sample: NowPlaying, latch: Latch?) {
        guard let latch else { return (sample, nil) }
        guard sample.source == latch.source else { return (sample, latch) }
        guard now < latch.until, sample.title == latch.title, sample.trackID == latch.trackID else {
            return (sample, nil)
        }
        if sample.isPlaying == latch.isPlaying { return (sample, nil) }
        var held = sample
        held.isPlaying = latch.isPlaying
        let rawRate = sample.rate.isFinite ? max(sample.rate, 0) : 0
        let rate = latch.isPlaying ? (rawRate > 0 ? rawRate : 1) : rawRate
        let elapsed = max(0, now.timeIntervalSince(latch.positionAt))
        let basePosition = latch.position.isFinite ? max(0, latch.position) : 0
        let advanced = latch.isPlaying ? basePosition + elapsed * rate : basePosition
        let finite = advanced.isFinite ? max(0, advanced) : 0
        held.position = (sample.duration.isFinite && sample.duration > 0) ? min(finite, sample.duration) : finite
        held.positionAt = now
        return (held, latch)
    }
}

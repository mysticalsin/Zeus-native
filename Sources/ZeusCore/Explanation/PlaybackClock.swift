import Foundation

/// Playback clock for speech-synced visuals.
///
/// Scene clock for speech-synced drawings.
///
/// PR #947 schedules TalkDraw with `ExplainBeatSchedule` and sentence-start wall
/// timestamps. PR #948 owns Speech `PlaybackClock` and `CueScheduler`; those names stay
/// there. This scene uses `FixturePlaybackClock` and `ExplainCueScheduler`. Pass 2
/// (`PlaybackClockLiveAlignment`) places this playhead from a caller-supplied media
/// position and retimes word cues from caller-supplied marks. Neither the clock nor
/// that pass reads an AVAudioEngine timeline or calls a provider. A measurement on
/// this clock is not a hardware percentile.
public enum PlaybackClockStub {
    public static let source = "stub-pending-voice-clock"
    public static let note = """
    PlaybackClock advances only when a test calls advance, seek, or align. \
    Align takes a caller-supplied media position and does not read a player. \
    Pass 2 applies caller-supplied word marks. A partial mark set falls that \
    chunk back to the phrase start. Live provider playback was not run.
    """
}

/// A media position the caller already measured.
/// Constructing one does not read a player, a wall clock, or a provider.
public struct PlaybackClockObservation: Equatable, Sendable {
    public var mediaPosition: Double
    public var rate: Double
    public var paused: Bool
    public var buffering: Bool

    public init(mediaPosition: Double, rate: Double = 1, paused: Bool = false, buffering: Bool = false) {
        self.mediaPosition = mediaPosition
        self.rate = rate
        self.paused = paused
        self.buffering = buffering
    }
}

public struct PlaybackClockSample: Equatable, Sendable {
    public var presentationTime: Double
    public var rate: Double
    /// Frozen playhead. Seek and advance do nothing while paused.
    public var paused: Bool
    /// Audible time is not moving. Advance does nothing, so visuals cannot run ahead.
    public var buffering: Bool

    public init(presentationTime: Double = 0, rate: Double = 1, paused: Bool = false, buffering: Bool = false) {
        self.presentationTime = presentationTime
        self.rate = rate
        self.paused = paused
        self.buffering = buffering
    }
}

public struct FixturePlaybackClock: Equatable, Sendable {
    public static let stubNote = PlaybackClockStub.note
    public private(set) var sample: PlaybackClockSample

    public init(presentationTime: Double = 0, rate: Double = 1) {
        sample = PlaybackClockSample(presentationTime: presentationTime, rate: rate)
    }

    public mutating func seek(to time: Double) {
        guard !sample.paused, !sample.buffering, time.isFinite, time >= 0 else { return }
        sample.presentationTime = time
    }

    public mutating func pause() { sample.paused = true }
    public mutating func resume() { sample.paused = false }

    public mutating func setBuffering(_ buffering: Bool) { sample.buffering = buffering }

    /// Places the playhead at `origin + mediaPosition`.
    /// A clock that is already paused or buffering ignores another held observation,
    /// so a queued sample cannot run ahead. A playing observation releases the hold
    /// and takes the new time. A non-finite or negative position leaves the clock unchanged.
    public mutating func align(to observation: PlaybackClockObservation, origin: Double) {
        guard observation.mediaPosition.isFinite, observation.mediaPosition >= 0,
              origin.isFinite, origin >= 0 else { return }
        let next = origin + observation.mediaPosition
        guard next.isFinite else { return }
        let holding = sample.paused || sample.buffering
        let nextHolding = observation.paused || observation.buffering
        if holding && nextHolding {
            sample.paused = observation.paused
            sample.buffering = observation.buffering
            return
        }
        sample.presentationTime = next
        if observation.rate.isFinite, observation.rate > 0, observation.rate <= 4 {
            sample.rate = observation.rate
        }
        sample.paused = observation.paused
        sample.buffering = observation.buffering
    }

    /// Ignores a non-finite, non-positive, or above-4 rate and keeps the previous rate.
    public mutating func setRate(_ rate: Double) {
        guard rate.isFinite, rate > 0, rate <= 4 else { return }
        sample.rate = rate
    }

    /// Media time moves by `wallSeconds * rate`. Pause and buffering hold the playhead.
    public mutating func advance(by wallSeconds: Double) {
        guard !sample.paused, !sample.buffering else { return }
        guard wallSeconds.isFinite, wallSeconds >= 0, sample.rate.isFinite, sample.rate > 0 else { return }
        let next = sample.presentationTime + wallSeconds * sample.rate
        guard next.isFinite else { return }
        sample.presentationTime = next
    }
}

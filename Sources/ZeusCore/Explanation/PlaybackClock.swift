import Foundation

/// Playback clock for speech-synced visuals.
///
/// Scene clock for speech-synced drawings.
///
/// PR #947 schedules TalkDraw with `ExplainBeatSchedule` and sentence-start wall
/// timestamps. PR #948 owns Speech `PlaybackClock` and `CueScheduler`; those names stay
/// there. The golden fixture still uses `FixturePlaybackClock` and `ExplainCueScheduler`.
/// Live provider samples use `OverlaySampleClock`: a word or phrase boundary moves that
/// clock, and `ExplainScenePlayer` admits any explanation from it. Neither clock is an
/// AVAudioEngine timeline, and a measurement here is not a hardware percentile.
public enum PlaybackClockStub {
    public static let source = "stub-pending-voice-clock"
    public static let note = """
    PlaybackClock is stubbed. PR #947 does not provide one; it uses ExplainBeatSchedule \
    and wall-clock sentence starts for the six-mark TalkDraw overlay. This clock advances \
    only when a test calls advance or seek. Live provider playback was not run.
    """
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

    /// Replaces the sample outright. `OverlaySampleClock` uses this so the player
    /// admits drawings at a provider sample time. Pause and buffering are kept.
    public mutating func install(_ sample: PlaybackClockSample) {
        guard sample.presentationTime.isFinite, sample.presentationTime >= 0,
              sample.rate.isFinite, sample.rate > 0, sample.rate <= 4 else { return }
        self.sample = sample
    }
}

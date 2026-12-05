import Foundation

/// Transport for one spoken generation. Visuals read this clock; they do not advance it.
public enum PlaybackTransportState: String, Equatable, Sendable {
    case waiting
    case buffering
    case playing
    case paused
    case interrupted
    case canceled
    case completed
    case failed
    case outputUnavailable
}

/// One playback attempt. A barge-in or cancel invalidates the previous value.
public struct PlaybackGeneration: Hashable, Sendable {
    public let raw: UInt64
    public init(raw: UInt64) { self.raw = raw }
    public static let idle = PlaybackGeneration(raw: 0)
}

/// What a display tick is allowed to see. `playhead` is media time, in seconds.
public struct PlaybackSample: Equatable, Sendable {
    public var generation: PlaybackGeneration
    public var playhead: Double
    public var audibleThrough: Double
    public var rate: Double
    public var state: PlaybackTransportState
    public var timingAvailable: Bool
    public var failure: String?

    public init(generation: PlaybackGeneration, playhead: Double, audibleThrough: Double, rate: Double,
                state: PlaybackTransportState, timingAvailable: Bool, failure: String? = nil) {
        self.generation = generation
        self.playhead = playhead
        self.audibleThrough = audibleThrough
        self.rate = rate
        self.state = state
        self.timingAvailable = timingAvailable
        self.failure = failure
    }
}

/// Master media clock. Tests inject `ManualPlaybackClock`. The app pushes `AVAudioPlayerNode` time into one.
/// Wall-clock timers and words-per-minute are not a source of playhead movement.
public protocol PlaybackClock: AnyObject {
    var sample: PlaybackSample { get }
    func begin() -> PlaybackSample
    func setAudibleThrough(_ seconds: Double)
    func advance(to playhead: Double) -> PlaybackSample
    func pause() -> PlaybackSample
    func resume() -> PlaybackSample
    func seek(to playhead: Double) -> PlaybackSample
    func setRate(_ rate: Double) -> Bool
    func noteTimingUnavailable() -> PlaybackSample
    func noteTimingAvailable() -> PlaybackSample
    func complete() -> PlaybackSample
    func fail(_ reason: String) -> PlaybackSample
    func outputUnavailable(_ reason: String) -> PlaybackSample
    func cancel() -> PlaybackSample
    /// Invalidates this generation and opens the next one at playhead zero.
    func bargeIn() -> PlaybackSample
}

/// Deterministic clock. `advance(to:)` is the only way playhead moves, and it never passes audible audio.
public final class ManualPlaybackClock: PlaybackClock {
    public private(set) var sample: PlaybackSample
    /// Set after a device change. The next sample is added to the frozen playhead instead of replacing it.
    private var restartPending = false

    public init() {
        sample = PlaybackSample(generation: .idle, playhead: 0, audibleThrough: 0, rate: 1,
                                 state: .waiting, timingAvailable: true, failure: nil)
    }

    public var acceptsMedia: Bool {
        switch sample.state {
        case .waiting, .buffering, .playing, .paused: true
        case .interrupted, .canceled, .completed, .failed, .outputUnavailable: false
        }
    }

    @discardableResult
    public func begin() -> PlaybackSample {
        let next = sample.generation.raw &+ 1
        restartPending = false
        sample = PlaybackSample(generation: PlaybackGeneration(raw: next == 0 ? 1 : next), playhead: 0,
                                 audibleThrough: 0, rate: sample.rate, state: .waiting, timingAvailable: true, failure: nil)
        return sample
    }

    public func setAudibleThrough(_ seconds: Double) {
        guard acceptsMedia, seconds.isFinite, seconds >= 0 else { return }
        sample.audibleThrough = max(sample.audibleThrough, seconds)
        if sample.state == .buffering, sample.playhead < sample.audibleThrough {
            sample.state = .playing
        }
    }

    /// Moves the playhead forward to `playhead`, clamped to audio that is actually buffered.
    /// A jump lands on the new time. It does not synthesize the frames in between.
    @discardableResult
    public func advance(to playhead: Double) -> PlaybackSample {
        guard acceptsMedia, sample.state != .paused, sample.timingAvailable,
              playhead.isFinite, playhead >= 0 else { return sample }
        var content = playhead
        if restartPending {
            // The player timeline went back to zero. Content that already played stays put.
            content = sample.playhead + playhead
            restartPending = false
        }
        if content + 0.000_001 < sample.playhead { return sample }
        let target = min(content, sample.audibleThrough)
        if content > sample.audibleThrough + 0.000_001 {
            sample.state = .buffering
        } else if sample.state == .waiting || sample.state == .buffering {
            sample.state = .playing
        }
        sample.playhead = target
        return sample
    }

    @discardableResult
    public func pause() -> PlaybackSample {
        guard sample.state == .playing || sample.state == .buffering || sample.state == .waiting else { return sample }
        sample.state = .paused
        return sample
    }

    @discardableResult
    public func resume() -> PlaybackSample {
        guard sample.state == .paused else { return sample }
        sample.state = sample.playhead < sample.audibleThrough ? .playing : .waiting
        return sample
    }

    /// Restores the playhead. The caller replays cue state from the returned sample.
    @discardableResult
    public func seek(to playhead: Double) -> PlaybackSample {
        guard acceptsMedia, playhead.isFinite, playhead >= 0 else { return sample }
        let target = min(playhead, sample.audibleThrough)
        sample.playhead = target
        if sample.state != .paused {
            sample.state = target < sample.audibleThrough ? .playing : .waiting
        }
        return sample
    }

    @discardableResult
    public func setRate(_ rate: Double) -> Bool {
        guard acceptsMedia, rate.isFinite, (0.5...2).contains(rate) else { return false }
        sample.rate = rate
        return true
    }

    /// The output device changed. Timing is unavailable until the next render sample, which continues after the frozen playhead.
    @discardableResult
    public func noteDeviceChange() -> PlaybackSample {
        guard acceptsMedia else { return sample }
        restartPending = true
        sample.timingAvailable = false
        return sample
    }

    @discardableResult
    public func noteTimingUnavailable() -> PlaybackSample {
        guard acceptsMedia else { return sample }
        sample.timingAvailable = false
        return sample
    }

    @discardableResult
    public func noteTimingAvailable() -> PlaybackSample {
        guard acceptsMedia else { return sample }
        sample.timingAvailable = true
        return sample
    }

    @discardableResult
    public func complete() -> PlaybackSample {
        guard acceptsMedia else { return sample }
        sample.state = .completed
        return sample
    }

    @discardableResult
    public func fail(_ reason: String) -> PlaybackSample {
        sample.state = .failed
        sample.failure = String(reason.prefix(160))
        sample.timingAvailable = false
        return sample
    }

    @discardableResult
    public func outputUnavailable(_ reason: String) -> PlaybackSample {
        sample.state = .outputUnavailable
        sample.failure = String(reason.prefix(160))
        sample.timingAvailable = false
        return sample
    }

    @discardableResult
    public func cancel() -> PlaybackSample {
        sample.state = .canceled
        sample.timingAvailable = false
        return sample
    }

    @discardableResult
    public func bargeIn() -> PlaybackSample {
        let next = sample.generation.raw &+ 1
        restartPending = false
        let rate = sample.rate
        sample = PlaybackSample(generation: PlaybackGeneration(raw: next == 0 ? 1 : next), playhead: 0,
                                 audibleThrough: 0, rate: rate, state: .waiting, timingAvailable: true, failure: nil)
        return sample
    }
}

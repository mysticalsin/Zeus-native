import Foundation

/// One linked or unlinked clock the delivery harness can see.
///
/// `linked` means this harness selects that clock. Open sibling clocks stay
/// unlinked. PR #947's fake clock landed on main and stays unlinked here
/// because this harness does not call it.
public struct AssistantClockCandidate: Equatable, Sendable {
    public var source: String
    public var linked: Bool

    public init(source: String, linked: Bool) {
        self.source = source
        self.linked = linked
    }
}

/// Which clock may drive fixture cues. `authoritative` is for that fixture only.
/// It is not a device percentile and it is not reference parity.
public struct AssistantClockSelection: Equatable, Sendable {
    public var source: String
    public var authoritative: Bool
    public var reason: String

    public init(source: String, authoritative: Bool, reason: String) {
        self.source = source
        self.authoritative = authoritative
        self.reason = reason
    }
}

/// Chooses a delivery clock without copying sibling clock implementations.
///
/// PR #950 landed `PlaybackClockStub.source` on main at f808aa66. The value is
/// `stub-pending-voice-clock`. That source never wins while another linked clock
/// exists, and it is not authoritative on its own. `FixturePlaybackClock` is the
/// same stub and is not selected here. PR #948's manual clock is preferred when
/// linked. PR #947's sample clock landed on main at 634a75d1. This harness does
/// not call `VoiceVisualFakeClock`, so the adapter fixture clock stays the linked
/// delivery clock.
public enum AssistantClockBridge {
    public static let stubSource = PlaybackClockStub.source
    public static let speechSource = "speech-manual-playback-clock"
    public static let voiceVisualSource = "voice-visual-fake-clock"
    public static let adapterSource = AssistantFixtureClock.source

    public static func select(_ candidates: [AssistantClockCandidate]) -> AssistantClockSelection {
        let linked = candidates.filter(\.linked)
        if linked.contains(where: { $0.source == speechSource }) {
            return AssistantClockSelection(source: speechSource, authoritative: true,
                                           reason: "PR 948 speech clock is linked. A Roadster stub does not override it.")
        }
        if linked.contains(where: { $0.source == voiceVisualSource }) {
            return AssistantClockSelection(source: voiceVisualSource, authoritative: true,
                                           reason: "PR 947 sample clock is linked. This is not a device percentile.")
        }
        if linked.contains(where: { $0.source == adapterSource }) {
            return AssistantClockSelection(source: adapterSource, authoritative: true,
                                           reason: "Fixture clock on this branch. Sibling clocks are not linked. This is not a device percentile.")
        }
        if linked.contains(where: { $0.source == stubSource }) {
            return AssistantClockSelection(source: stubSource, authoritative: false,
                                           reason: "Roadster stub is not a delivery clock.")
        }
        return AssistantClockSelection(source: "none", authoritative: false, reason: "No clock is linked.")
    }

    /// Sources known to this harness. PR #947's fake clock and PR #950's stub are
    /// on main and are not selected here. Only the adapter fixture is linked.
    public static func thisCheckout() -> [AssistantClockCandidate] {
        [
            AssistantClockCandidate(source: speechSource, linked: false),
            AssistantClockCandidate(source: voiceVisualSource, linked: false),
            AssistantClockCandidate(source: stubSource, linked: false),
            AssistantClockCandidate(source: adapterSource, linked: true),
        ]
    }
}

/// Sample clock for budget tests on this branch.
///
/// The playhead moves only when `advance(bySamples:)` is called, and only up to
/// audio that has been marked audible. Pause, buffering, and unavailable timing
/// hold it. This is not `ManualPlaybackClock` from PR #948 and not
/// `FixturePlaybackClock` from PR #950.
public struct AssistantFixtureClock: Equatable, Sendable {
    public static let source = "adapter-fixture-clock"
    public static let sampleRate = 48_000

    public private(set) var playheadSamples: Int
    public private(set) var audibleThroughSamples: Int
    public private(set) var paused: Bool
    public private(set) var buffering: Bool
    public private(set) var timingAvailable: Bool
    public private(set) var rate: Double
    public private(set) var generation: UInt64

    public init() {
        playheadSamples = 0
        audibleThroughSamples = 0
        paused = false
        buffering = false
        timingAvailable = true
        rate = 1
        generation = 1
    }

    public var playheadSeconds: Double { Double(playheadSamples) / Double(Self.sampleRate) }

    public mutating func setAudibleThrough(samples: Int) {
        guard samples >= audibleThroughSamples else { return }
        audibleThroughSamples = samples
    }

    public mutating func advance(bySamples samples: Int) {
        guard !paused, !buffering, timingAvailable, samples > 0, rate.isFinite, rate > 0 else { return }
        let scaled = Int((Double(samples) * rate).rounded(.down))
        guard scaled > 0 else { return }
        let next = playheadSamples + scaled
        playheadSamples = min(next, audibleThroughSamples)
    }

    public mutating func pause() { paused = true }

    public mutating func resume() { paused = false }

    public mutating func setBuffering(_ buffering: Bool) { self.buffering = buffering }

    public mutating func setTimingAvailable(_ available: Bool) { timingAvailable = available }

    /// Ignores a non-finite rate and rates outside 0.5...2, matching the speech clock's accepted range.
    @discardableResult
    public mutating func setRate(_ rate: Double) -> Bool {
        guard rate.isFinite, (0.5...2).contains(rate) else { return false }
        self.rate = rate
        return true
    }

    /// Moves the playhead to `samples`, clamped to audible audio. It does not
    /// synthesize the frames in between.
    public mutating func seek(toSamples samples: Int) {
        guard samples >= 0 else { return }
        playheadSamples = min(samples, audibleThroughSamples)
    }

    /// Invalidates the generation and returns the playhead to zero.
    public mutating func bargeIn() {
        generation &+= 1
        if generation == 0 { generation = 1 }
        playheadSamples = 0
        audibleThroughSamples = 0
        paused = false
        buffering = false
    }
}

public struct AssistantCue: Equatable, Sendable {
    public var id: String
    public var atSeconds: Double
    public var durationSeconds: Double
    public var transient: Bool

    public init(id: String, atSeconds: Double, durationSeconds: Double, transient: Bool) {
        self.id = id
        self.atSeconds = atSeconds
        self.durationSeconds = durationSeconds
        self.transient = transient
    }
}

public enum AssistantCuePose: Equatable, Sendable {
    case waiting
    case showing(progress: Double)
    case holding
    case skippedLate
    case dropped
    case timingUnavailable
}

public enum AssistantCueEvaluator {
    /// Pose at the current playhead. A dropped frame calls this again at the new
    /// time; it does not replay the poses in between. A cancelled generation drops
    /// the cue. Unavailable timing does not invent a showing pose.
    public static func pose(cue: AssistantCue, playhead: Double, generationMatches: Bool,
                             timingAvailable: Bool, reducedMotion: Bool) -> AssistantCuePose {
        guard generationMatches else { return .dropped }
        guard timingAvailable else { return .timingUnavailable }
        guard playhead.isFinite, cue.atSeconds.isFinite, cue.durationSeconds.isFinite, cue.durationSeconds >= 0 else {
            return .waiting
        }
        guard playhead + 0.000_000_1 >= cue.atSeconds else { return .waiting }
        if reducedMotion { return .holding }
        let end = cue.atSeconds + cue.durationSeconds
        if playhead + 0.000_000_1 >= end {
            return cue.transient ? .skippedLate : .holding
        }
        let progress = AssistantStrokeMotion.progress(time: playhead, start: cue.atSeconds,
                                                       duration: cue.durationSeconds, reducedMotion: false)
        return .showing(progress: progress)
    }
}

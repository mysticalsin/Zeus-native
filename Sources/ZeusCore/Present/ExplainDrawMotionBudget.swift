import Foundation

/// Timing budgets for one explain draw.
///
/// Progress is elapsed time. A display callback whose gap is within `frameBudget`
/// is on budget. A later callback catches up to the pose at that time and does not
/// insert the missed intervals. Reduce Motion is decided first and samples the
/// settled pose, including when the clock is non-finite. Otherwise a non-finite
/// or backwards clock publishes nothing.
///
/// The quiet pen uses `penTime`. A stroke that would run past `turnBudget` is
/// compressed so its last point lands on that budget. Speech-synced points follow
/// the playback clock instead, and this type does not shorten them.
///
/// `frameBudget` is the packaged 240 Hz ceiling from `DisplayAnimationPolicy`.
/// Fitting a callback inside it is not a measurement of GPU presentation, CPU, or energy.
public enum ExplainDrawMotionBudget {
    /// One mark's reveal, fade, move, rotate, scale, or pulse.
    public static let motionBudgetMs = 400
    /// One explain beat. Matches `ExplainBeatSchedule.gap`.
    public static let beatBudgetMs = 700
    /// The quiet drawing ends by here. A model cue may not schedule motion past it.
    public static let turnBudgetMs = 3_500

    public static var motionBudget: TimeInterval { Double(motionBudgetMs) / 1000 }
    public static var beatBudget: TimeInterval { Double(beatBudgetMs) / 1000 }
    public static var turnBudget: TimeInterval { Double(turnBudgetMs) / 1000 }

    /// One callback at the packaged frame ceiling. 1/240 second.
    public static var frameBudget: TimeInterval {
        1.0 / Double(DisplayAnimationPolicy.maximumRequestedFramesPerSecond)
    }

    public enum Disposition: Equatable, Sendable {
        /// The gap since the previous accepted callback fits in `frameBudget`.
        case onBudget
        /// The gap was longer. The pose is the current time, with no queued intermediates.
        case caughtUp
        /// Reduce Motion. The pose is the settled end of the turn.
        case reduced
        /// The clock was non-finite, negative, or earlier than the previous callback.
        case refused
    }

    public struct Step: Equatable, Sendable {
        /// Time the draw should sample. Nil when `disposition` is `.refused`.
        public var pose: TimeInterval?
        public var disposition: Disposition
        /// True when the pose is the end of the turn budget, or Reduce Motion has settled.
        public var finished: Bool

        public init(pose: TimeInterval?, disposition: Disposition, finished: Bool) {
            self.pose = pose
            self.disposition = disposition
            self.finished = finished
        }
    }

    /// The pose an explain draw should sample.
    /// `previous` is the last accepted callback time, or nil before the first.
    public static func step(previous: TimeInterval?, now: TimeInterval, reduceMotion: Bool) -> Step {
        if reduceMotion {
            return Step(pose: turnBudget, disposition: .reduced, finished: true)
        }
        guard now.isFinite, now >= 0 else {
            return Step(pose: nil, disposition: .refused, finished: false)
        }
        let pose = min(now, turnBudget)
        let finished = pose >= turnBudget
        if let previous {
            guard previous.isFinite, previous >= 0, now >= previous else {
                return Step(pose: nil, disposition: .refused, finished: false)
            }
            let gap = now - previous
            let disposition: Disposition = gap <= frameBudget ? .onBudget : .caughtUp
            return Step(pose: pose, disposition: disposition, finished: finished)
        }
        let disposition: Disposition = now <= frameBudget ? .onBudget : .caughtUp
        return Step(pose: pose, disposition: disposition, finished: finished)
    }

    /// Accepted callbacks only. A refused time is left out and does not move the clock.
    /// The result has one step per accepted time: missed intervals are not filled in.
    public static func poses(at times: [TimeInterval], reduceMotion: Bool) -> [Step] {
        var previous: TimeInterval?
        var published: [Step] = []
        published.reserveCapacity(times.count)
        for time in times {
            let sample = step(previous: previous, now: time, reduceMotion: reduceMotion)
            guard sample.disposition != .refused else { continue }
            published.append(sample)
            previous = time
        }
        return published
    }

    /// True when reported callback work fits in one frame. Non-finite or negative work does not.
    public static func fitsFrame(_ work: TimeInterval) -> Bool {
        work.isFinite && work >= 0 && work <= frameBudget
    }

    /// Clamp a cue onset and its length so the motion ends inside the turn budget.
    /// A negative onset or length is not a schedule. Reduce Motion keeps a non-negative onset and sets the length to zero.
    public static func cue(atMs: Int, durationMs: Int, reduceMotion: Bool) -> (atMs: Int, durationMs: Int) {
        guard atMs >= 0, durationMs >= 0 else { return (0, 0) }
        let at = min(atMs, turnBudgetMs)
        if reduceMotion || at == turnBudgetMs { return (at, 0) }
        let room = turnBudgetMs - at
        return (at, min(durationMs, motionBudgetMs, room))
    }

    /// Elapsed time that shows the last beat when Reduce Motion skips the sleeps.
    /// The quiet turn settles at `turnBudget`. A longer beat list still reaches its last mark.
    public static func reducedElapsed(beatCount: Int) -> TimeInterval {
        let count = max(beatCount, 0)
        return max(turnBudget, beatBudget * Double(count))
    }

    /// A motion operation cannot outlast its cue, the motion budget, or a Reduce Motion settle.
    public static func motionDuration(milliseconds: Int, cueDurationMs: Int, reduceMotion: Bool) -> Int {
        guard !reduceMotion, milliseconds >= 0, cueDurationMs >= 0 else { return 0 }
        return min(milliseconds, motionBudgetMs, cueDurationMs)
    }

    /// When quiet pen step `step` of `steps` is due.
    /// `steps` is the number of segments (point count minus one). The last step is `steps - 1`.
    /// Spacing stays on the beat while the stroke fits. A longer stroke lands its last point on `turnBudget`.
    public static func penTime(step: Int, steps: Int) -> TimeInterval {
        guard steps > 1 else { return 0 }
        let index = min(max(step, 0), steps - 1)
        let last = Double(steps - 1) * beatBudget
        if last <= turnBudget {
            return Double(index) * beatBudget
        }
        return turnBudget * Double(index) / Double(steps - 1)
    }
}

import Foundation

/// One decision for replaying a spoken explanation, and one blend for the pose on screen.
///
/// The full rebuild and the incremental cache both ask `ExplanationReplayRules`, so a clock,
/// a sequence gap, or a cue order cannot be admitted on one path and refused on the other.
/// `ExplanationMotionBlend` is the pose the card samples. Neither type reads a screen, a player,
/// or a clock. A non-finite or negative clock is refused.
public enum ExplanationReplayRules {
    public enum ClockDecision: Equatable, Sendable {
        case admitted
        case tooMany
        case refused
    }

    /// Counts are checked first. A non-finite or negative media time is refused.
    public static func clock(mediaTime: Double, eventCount: Int, cueCount: Int) -> ClockDecision {
        let cueBudget = ExplanationLimits.events * ExplanationLimits.cuesPerEvent
        if eventCount > ExplanationLimits.events || cueCount > cueBudget { return .tooMany }
        if !mediaTime.isFinite || mediaTime < 0 { return .refused }
        return .admitted
    }

    /// The first event has no predecessor. Every later event advances the sequence by one.
    public static func sequenceContinues(previous: Int?, next: Int) -> Bool {
        guard let previous else { return true }
        return next == previous + 1
    }

    /// The cue belongs to this event, follows the previous cue, and is not past the media time.
    /// A non-finite cue time is refused.
    public static func cueAdmitted(
        cue: ExplanationCueAdmission, event: ExplanationEvent, index: Int, previousTime: Double, mediaTime: Double
    ) -> Bool {
        cue.event == event
            && cue.cueIndex == index
            && cue.presentationTime.isFinite
            && cue.presentationTime >= previousTime
            && cue.presentationTime <= mediaTime
    }

    /// Every beat except the one still in progress has applied each of its cues.
    /// The last beat is identified by its index, not by a repeated beat identifier.
    public static func earlierBeatComplete(applied: Int, expected: Int, isLast: Bool) -> Bool {
        isLast || applied == expected
    }

    public static func consumedEveryCue(consumed: Int, total: Int) -> Bool {
        consumed == total
    }
}

/// The on-screen pose between two admitted endpoints. Duration zero snaps to the end,
/// which is the same result as dividing by zero and clamping.
public enum ExplanationMotionBlend {
    public static func unit(elapsed: Double, duration: Double, curve: ExplanationAnimation.Curve) -> Double {
        var t = min(1, max(0, elapsed / duration))
        if curve == .easeInOut { t = t * t * (3 - 2 * t) }
        return t
    }

    public static func vector(_ from: ExplanationVector3, _ to: ExplanationVector3, unit t: Double) -> ExplanationVector3 {
        ExplanationVector3(
            x: from.x + (to.x - from.x) * t,
            y: from.y + (to.y - from.y) * t,
            z: from.z + (to.z - from.z) * t)
    }
}

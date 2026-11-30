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

    /// Words for a clock this rule already judged. A non-finite or negative time stays quiet,
    /// the same gate `clock` uses for a refusal. Counts are still checked first. Too many speaks
    /// `Full`. An admitted clock speaks `Ready`. The media time is not spoken. A note is trimmed
    /// to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
    public static func clockReadout(mediaTime: Double, eventCount: Int, cueCount: Int, note: String = "") -> String {
        ReplayClockReadout.title(mediaTime: mediaTime, eventCount: eventCount, cueCount: cueCount, note: note)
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

/// Words for a clock `ExplanationReplayRules.clock` already judged.
///
/// A non-finite or negative time stays quiet. Counts are checked first, the same order `clock`
/// uses, so too many still speaks when the time would also be refused. Too many speaks `Full`.
/// An admitted clock speaks `Ready`. The media time is not spoken. A note is trimmed to space,
/// tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum ReplayClockReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    /// Empty when the clock is refused. Otherwise `Full` or `Ready`, then the trimmed note.
    public static func title(mediaTime: Double, eventCount: Int, cueCount: Int, note: String) -> String {
        let head: String
        switch ExplanationReplayRules.clock(mediaTime: mediaTime, eventCount: eventCount, cueCount: cueCount) {
        case .refused:
            return ""
        case .tooMany:
            head = "Full"
        case .admitted:
            head = "Ready"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

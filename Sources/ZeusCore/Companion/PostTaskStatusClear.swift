import Foundation

/// When a Zeus answer finishes, the companion caption and busy avatar must clear.
/// Sole policy for that post-task idle clear (not Always On / hands-free hold).
public enum PostTaskStatusClear {
    /// Hide the bolt caption after the drawn or spoken answer is done.
    public static let hideCaptionWhenFinished = true

    /// The message after a finished task, and stuck chrome beside Zeus, leave after about three seconds.
    /// Always On keeps the bolt. It does not keep the message.
    public static let dismissSeconds = 3.0

    /// What the companion is doing, for the post-task clear.
    public enum Activity: Equatable, Sendable {
        case following, listening, thinking, flying, pointing, returning
    }

    /// What `finishExplainDrawing` applies. The controller does not add a second rule.
    public struct ExplainFinish: Equatable, Sendable {
        /// Nil leaves a caption the caller already armed.
        public var hideCaptionAfter: TimeInterval?
        /// Snap the companion home in this call. A flight, a return, and Always On off stay false:
        /// those wait for the three-second stuck-chrome clock.
        public var idleNow: Bool

        public init(hideCaptionAfter: TimeInterval?, idleNow: Bool) {
            self.hideCaptionAfter = hideCaptionAfter
            self.idleNow = idleNow
        }
    }

    /// One look by the stuck-chrome clock. `waitAgain` means the guide is still moving.
    public struct StuckChromeStep: Equatable, Sendable {
        public var hideCaption: Bool
        public var idleCompanion: Bool
        public var dismissNotch: Bool
        public var waitAgain: Bool

        public init(hideCaption: Bool, idleCompanion: Bool, dismissNotch: Bool, waitAgain: Bool) {
            self.hideCaption = hideCaption
            self.idleCompanion = idleCompanion
            self.dismissNotch = dismissNotch
            self.waitAgain = waitAgain
        }

        public static let stay = StuckChromeStep(
            hideCaption: false, idleCompanion: false, dismissNotch: false, waitAgain: false)
    }

    /// Return the avatar to idle once the task is done, unless a hands-free conversation
    /// or an active listen turn still owns the companion.
    public static func shouldReturnAvatarToIdle(conversationActive: Bool, listening: Bool) -> Bool {
        !conversationActive && !listening
    }

    /// "Playing" and the other task words beside Zeus clear when Always On is off.
    /// A listen that is still open, a guide that is still flying, and the trip home all stay.
    /// Pointing and following are the stuck label: the task is done and the words are just sitting there.
    public static func shouldClearPlayingWithZeus(alwaysOn: Bool, listening: Bool, activity: Activity) -> Bool {
        guard !alwaysOn, !listening else { return false }
        switch activity {
        case .listening, .thinking, .flying, .returning:
            return false
        case .following, .pointing:
            return true
        }
    }

    /// Whether explain drawing may send the companion home in the same call.
    /// A guide still in the air (`.flying`) or on the way home (`.returning`) stays up.
    /// When Always On is off, stuck pointing waits for the three-second clock instead of snapping away.
    public static func shouldIdleAfterExplain(
        alwaysOn: Bool, listening: Bool, conversationActive: Bool, activity: Activity
    ) -> Bool {
        guard activity != .flying, activity != .returning else { return false }
        if !alwaysOn { return false }
        return shouldReturnAvatarToIdle(conversationActive: conversationActive, listening: listening)
    }

    /// The decision `finishExplainDrawing` applies, including the three-second caption.
    public static func explainFinish(
        alwaysOn: Bool, listening: Bool, conversationActive: Bool, activity: Activity
    ) -> ExplainFinish {
        ExplainFinish(
            hideCaptionAfter: hideCaptionWhenFinished ? dismissSeconds : nil,
            idleNow: shouldIdleAfterExplain(
                alwaysOn: alwaysOn,
                listening: listening,
                conversationActive: conversationActive,
                activity: activity
            )
        )
    }

    /// Restart the stuck-chrome clock when explain drawing ends and Always On is off.
    /// A hands-free conversation or a listen that is still open keeps the companion.
    public static func shouldArmStuckChromeDismiss(
        alwaysOn: Bool, listening: Bool, conversationActive: Bool
    ) -> Bool {
        !alwaysOn && !listening && !conversationActive
    }

    /// The decision the three-second clock applies.
    /// Flying and returning wait for another look. They are not idled.
    /// Pointing and following drop the stuck "Playing" chrome and the open notch.
    public static func stuckChromeStep(
        alwaysOn: Bool, listening: Bool, activity: Activity, notchBusy: Bool
    ) -> StuckChromeStep {
        guard !alwaysOn, !notchBusy, !listening else { return .stay }
        switch activity {
        case .listening, .thinking:
            return .stay
        case .flying, .returning:
            return StuckChromeStep(hideCaption: false, idleCompanion: false, dismissNotch: false, waitAgain: true)
        case .following, .pointing:
            return StuckChromeStep(hideCaption: true, idleCompanion: true, dismissNotch: true, waitAgain: false)
        }
    }
}

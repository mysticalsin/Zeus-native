import Foundation

/// When a Zeus answer finishes, the companion caption and busy avatar must clear.
/// Sole policy for that post-task idle clear (not Always On / hands-free hold).
public enum PostTaskStatusClear {
    /// Hide the bolt caption after the drawn or spoken answer is done.
    public static let hideCaptionWhenFinished = true

    /// The message after a finished task leaves after this short delay.
    /// It is the same three-second clock as the floating chat and the notch dismiss.
    public static let messageSeconds: TimeInterval = TaskSurfaceDismiss.seconds

    /// How many times the clock may see a guide still flying before it clears anyway.
    /// A real flight is shorter than one wait. A guide that never lands is stuck chrome.
    public static let flightWaitsBeforeForceClear = 2

    /// What the companion is doing, for the post-task clear.
    public enum Activity: Equatable, Sendable {
        case following, listening, thinking, flying, pointing, returning
    }

    /// What `finishExplainDrawing` applies. The controller does not add a second rule.
    public struct ExplainFinish: Equatable, Sendable {
        /// Nil leaves a caption the caller already armed.
        public var hideCaptionAfter: TimeInterval?
        /// Snap the companion home in this call. A flight, a return, and Always On off stay false:
        /// those wait for the short stuck-chrome clock.
        public var idleNow: Bool
        /// Drop a gold or yellow mic level that arrived after the listen closed.
        public var stopMicrophoneFlash: Bool

        public init(hideCaptionAfter: TimeInterval?, idleNow: Bool, stopMicrophoneFlash: Bool) {
            self.hideCaptionAfter = hideCaptionAfter
            self.idleNow = idleNow
            self.stopMicrophoneFlash = stopMicrophoneFlash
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

    /// The post-task message stays up for `messageSeconds`, then leaves.
    public static func messageDelay() -> TimeInterval? {
        hideCaptionWhenFinished ? messageSeconds : nil
    }

    /// "Playing" and the other task words beside Zeus clear once the mic is closed.
    /// Always On keeps the bolt in the notch. It does not keep the task word.
    /// A guide that is still flying, and the trip home, stay until that motion ends.
    /// Pointing, following, and a listen mode whose mic has already closed are stuck chrome.
    public static func shouldClearPlayingWithZeus(alwaysOn _: Bool, listening: Bool, activity: Activity) -> Bool {
        guard !listening else { return false }
        switch activity {
        case .thinking, .flying, .returning:
            return false
        case .following, .pointing, .listening:
            return true
        }
    }

    /// Whether explain drawing may send the companion home in the same call.
    /// A guide still in the air (`.flying`) or on the way home (`.returning`) stays up.
    /// When Always On is off, stuck pointing waits for the short clock instead of snapping away.
    public static func shouldIdleAfterExplain(
        alwaysOn: Bool, listening: Bool, conversationActive: Bool, activity: Activity
    ) -> Bool {
        guard activity != .flying, activity != .returning else { return false }
        if !alwaysOn { return false }
        return shouldReturnAvatarToIdle(conversationActive: conversationActive, listening: listening)
    }

    /// A finished task does not keep the gold or yellow microphone mark flashing.
    public static func shouldStopMicrophoneFlash(listening: Bool) -> Bool {
        !listening
    }

    /// The decision `finishExplainDrawing` applies, including the short message delay.
    public static func explainFinish(
        alwaysOn: Bool, listening: Bool, conversationActive: Bool, activity: Activity
    ) -> ExplainFinish {
        ExplainFinish(
            hideCaptionAfter: messageDelay(),
            idleNow: shouldIdleAfterExplain(
                alwaysOn: alwaysOn,
                listening: listening,
                conversationActive: conversationActive,
                activity: activity
            ),
            stopMicrophoneFlash: shouldStopMicrophoneFlash(listening: listening)
        )
    }

    /// True once a flying guide has been given enough looks and is still up.
    public static func forcesClearAfterFlightWaits(_ waits: Int) -> Bool {
        waits >= flightWaitsBeforeForceClear
    }

    /// Restart the stuck-chrome clock when explain drawing ends.
    /// A hands-free conversation or a listen that is still open keeps the companion.
    /// Always On does not skip the clock: the notch stays, and the task word still leaves.
    public static func shouldArmStuckChromeDismiss(
        alwaysOn _: Bool, listening: Bool, conversationActive: Bool
    ) -> Bool {
        !listening && !conversationActive
    }

    /// The decision the short clock applies.
    /// Flying and returning wait for another look. They are not idled.
    /// Pointing, following, and a closed listen drop the stuck "Playing" chrome.
    /// The open notch leaves only when Always On is off and nobody is using it.
    public static func stuckChromeStep(
        alwaysOn: Bool, listening: Bool, activity: Activity, notchBusy: Bool
    ) -> StuckChromeStep {
        guard !listening else { return .stay }
        switch activity {
        case .thinking:
            return .stay
        case .flying, .returning:
            return StuckChromeStep(hideCaption: false, idleCompanion: false, dismissNotch: false, waitAgain: true)
        case .following, .pointing, .listening:
            return StuckChromeStep(
                hideCaption: true, idleCompanion: true, dismissNotch: !alwaysOn && !notchBusy, waitAgain: false)
        }
    }
}

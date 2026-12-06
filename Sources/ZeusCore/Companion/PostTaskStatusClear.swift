import Foundation

/// When a Zeus answer finishes, the companion caption and busy avatar must clear.
/// Sole policy for that post-task idle clear (not Always On / hands-free hold).
public enum PostTaskStatusClear {
    /// Hide the bolt caption after the drawn or spoken answer is done.
    public static let hideCaptionWhenFinished = true

    /// The message after a finished task leaves on the same three-second clock as the
    /// floating chat and the notch. Always On keeps the bolt. It does not keep the message.
    public static let dismissSeconds = TaskSurfaceDismiss.seconds

    /// What the companion is doing, for the post-task clear.
    public enum Activity: Equatable, Sendable {
        case following, listening, thinking, flying, pointing, returning
    }

    /// What the three-second dismiss may change. A second turn leaves every flag false.
    public struct ScheduledClear: Equatable, Sendable {
        public var hideCaption: Bool
        public var idleCompanion: Bool
        public var dismissNotch: Bool

        public init(hideCaption: Bool, idleCompanion: Bool, dismissNotch: Bool) {
            self.hideCaption = hideCaption
            self.idleCompanion = idleCompanion
            self.dismissNotch = dismissNotch
        }
    }

    /// Return the avatar to idle once the task is done, unless a hands-free conversation
    /// or an active listen turn still owns the companion.
    public static func shouldReturnAvatarToIdle(conversationActive: Bool, listening: Bool) -> Bool {
        !conversationActive && !listening
    }

    /// "Playing" and the other task words beside Zeus clear when Always On is off.
    /// A listen that is still open, a companion that is still thinking, or a guide that is
    /// flying or on the way home keeps the companion. Pointing is the stuck label.
    public static func shouldClearPlayingWithZeus(alwaysOn: Bool, listening: Bool, activity: Activity) -> Bool {
        guard !alwaysOn, !listening else { return false }
        switch activity {
        case .listening, .thinking, .flying, .returning: return false
        case .following, .pointing: return true
        }
    }

    /// Whether explain drawing may send the companion home.
    /// A guide still in the air (`.flying`) or already on the way home (`.returning`) stays up.
    /// A hands-free conversation or an open listen also keeps it.
    public static func shouldIdleAfterExplain(
        alwaysOn: Bool, listening: Bool, conversationActive: Bool, activity: Activity
    ) -> Bool {
        if activity == .flying || activity == .returning { return false }
        if listening || conversationActive || activity == .listening { return false }
        if shouldClearPlayingWithZeus(alwaysOn: alwaysOn, listening: listening, activity: activity) {
            return true
        }
        return shouldReturnAvatarToIdle(conversationActive: conversationActive, listening: listening)
    }

    /// The dismiss that runs `dismissSeconds` after a finished task.
    /// A second turn (a new listen, or a turn that is still running) clears nothing.
    /// A guide that is flying or returning is not idled. Always On keeps the notch.
    /// Chrome that the person is using (an approval, a menu, an edit) keeps the notch too.
    public static func scheduledClear(
        alwaysOn: Bool,
        listening: Bool,
        turnRunning: Bool,
        activity: Activity,
        blockedByChrome: Bool
    ) -> ScheduledClear {
        let secondTurn = listening || turnRunning || activity == .listening || activity == .thinking
        if secondTurn {
            return ScheduledClear(hideCaption: false, idleCompanion: false, dismissNotch: false)
        }
        return ScheduledClear(
            hideCaption: true,
            idleCompanion: !blockedByChrome && shouldClearPlayingWithZeus(alwaysOn: alwaysOn, listening: false, activity: activity),
            dismissNotch: !alwaysOn && !blockedByChrome
        )
    }
}

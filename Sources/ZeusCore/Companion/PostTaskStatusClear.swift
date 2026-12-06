import Foundation

/// When a Zeus answer finishes, the companion caption and busy avatar must clear.
/// Sole policy for that post-task idle clear (not Always On / hands-free hold).
public enum PostTaskStatusClear {
    /// Hide the bolt caption after the drawn or spoken answer is done.
    public static let hideCaptionWhenFinished = true

    /// The message after a finished task leaves on the floating-chat clock.
    /// Always On keeps the bolt. It does not keep the message.
    public static let dismissSeconds = ChatDismiss.seconds

    /// What the companion is doing, for the post-task clear.
    public enum Activity: Equatable, Sendable {
        case following, listening, thinking, flying, pointing, returning
    }

    /// What `finishExplainDrawing` applies. A guide that is still flying, or still
    /// flying home, is never sent idle.
    public struct ExplainFinish: Equatable, Sendable {
        public var hideCaptionAfter: Double?
        public var idleCompanion: Bool

        public init(hideCaptionAfter: Double?, idleCompanion: Bool) {
            self.hideCaptionAfter = hideCaptionAfter
            self.idleCompanion = idleCompanion
        }
    }

    /// Return the avatar to idle once the task is done, unless a hands-free conversation
    /// or an active listen turn still owns the companion.
    public static func shouldReturnAvatarToIdle(conversationActive: Bool, listening: Bool) -> Bool {
        !conversationActive && !listening
    }

    /// "Playing" and the other task words beside Zeus clear when Always On is off.
    /// A listen that is still open, a guide still flying, or a guide still returning
    /// home keeps the companion. Pointing is the stuck label: the task is done and
    /// the words are just sitting there.
    public static func shouldClearPlayingWithZeus(alwaysOn: Bool, listening: Bool, activity: Activity) -> Bool {
        guard !alwaysOn, !listening else { return false }
        switch activity {
        case .listening, .thinking, .flying, .returning: return false
        case .following, .pointing: return true
        }
    }

    /// Whether explain drawing may send the companion home.
    /// A guide still in the air (`.flying`) or still flying home (`.returning`) stays up.
    /// Pretending the activity is `.pointing` would idle the buddy and wipe that flight.
    public static func shouldIdleAfterExplain(
        alwaysOn: Bool, listening: Bool, conversationActive: Bool, activity: Activity
    ) -> Bool {
        guard activity != .flying, activity != .returning else { return false }
        if shouldClearPlayingWithZeus(alwaysOn: alwaysOn, listening: listening, activity: activity) {
            return true
        }
        return shouldReturnAvatarToIdle(conversationActive: conversationActive, listening: listening)
    }

    /// The decision `finishExplainDrawing` applies, and nothing else.
    public static func explainFinish(
        alwaysOn: Bool, listening: Bool, conversationActive: Bool, activity: Activity
    ) -> ExplainFinish {
        ExplainFinish(
            hideCaptionAfter: hideCaptionWhenFinished ? dismissSeconds : nil,
            idleCompanion: shouldIdleAfterExplain(
                alwaysOn: alwaysOn, listening: listening,
                conversationActive: conversationActive, activity: activity)
        )
    }
}

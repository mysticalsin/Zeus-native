import Foundation

/// When Always On keeps the bolt in the notch, whether the avatar may return to idle.
/// Task pointing chrome and the three-second Zeus and chat dismiss live in `TaskChromeClear`.
public enum PostTaskStatusClear {
    /// Hide the bolt caption after the drawn or spoken answer is done.
    public static let hideCaptionWhenFinished = true

    /// Return the avatar to idle once the task is done, unless a hands-free conversation
    /// or an active listen turn still owns the companion.
    public static func shouldReturnAvatarToIdle(conversationActive: Bool, listening: Bool) -> Bool {
        !conversationActive && !listening
    }
}

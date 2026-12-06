import Foundation

/// When a Zeus answer finishes, the companion caption and busy avatar must clear.
/// Playing chrome, the three-second post-task message, and the Zeus and chat dismiss
/// live in `TaskChromeClear`. This type still says when the avatar may return to idle.
public enum PostTaskStatusClear {
    /// Hide the bolt caption after the drawn or spoken answer is done.
    public static let hideCaptionWhenFinished = true

    /// Return the avatar to idle once the task is done, unless a hands-free conversation
    /// or an active listen turn still owns the companion.
    public static func shouldReturnAvatarToIdle(conversationActive: Bool, listening: Bool) -> Bool {
        !conversationActive && !listening
    }
}

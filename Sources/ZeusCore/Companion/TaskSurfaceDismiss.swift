import Foundation

/// After a finished task, Zeus and the chat leave together when Always On is off.
///
/// Always On is the bolt staying in the notch. Off means the open notch and the
/// caption dismiss `seconds` after the reply, which is the same clock as the floating chat.
public enum TaskSurfaceDismiss {
    public static let seconds = ChatDismiss.seconds

    /// The caption's own safety timer when the bolt stays up.
    public static let captionWhenBoltStays: Double = 4.5

    public static func shouldAutoDismiss(boltInNotch: Bool) -> Bool { !boltInNotch }

    /// How long a finished caption stays. Bolt off uses the three-second dismiss.
    public static func captionSeconds(boltInNotch: Bool) -> Double {
        shouldAutoDismiss(boltInNotch: boltInNotch) ? seconds : captionWhenBoltStays
    }
}

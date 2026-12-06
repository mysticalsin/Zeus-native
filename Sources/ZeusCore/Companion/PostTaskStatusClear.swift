import Foundation

/// When a Zeus answer finishes, the companion caption and busy avatar must clear.
/// Sole policy for that post-task idle clear.
public enum PostTaskStatusClear {
    /// Hide the bolt caption after the drawn or spoken answer is done.
    public static let hideCaptionWhenFinished = true

    /// The bolt word beside Zeus, including "Playing", is task chrome and leaves with the answer.
    public static let clearsPointingChromeWhenFinished = true

    /// A level at or below this is silence. It must not drive the gold microphone bars.
    public static let microphoneQuiet = 0.04

    /// Hide the task caption when the answer is done.
    /// A listen that is already open does not keep the previous task word, such as "Playing".
    /// The next live partial draws its own caption.
    public static func shouldHideCaption(listening _: Bool) -> Bool {
        hideCaptionWhenFinished
    }

    /// A finished task does not keep the microphone mark flashing.
    /// The bars stay only while a listen turn still owns the mic and a real level is coming in.
    public static func shouldStopMicrophoneFlash(listening: Bool) -> Bool {
        !listening
    }

    /// True only for a live listen with a finite level above silence.
    /// A missing, quiet, or non-finite level does not flash the gold bars.
    public static func microphoneFlashes(listening: Bool, level: Double) -> Bool {
        guard listening, level.isFinite else { return false }
        return level > microphoneQuiet
    }

    /// Return the avatar to idle once the task is done, unless an active listen still owns it.
    /// A hands-free conversation that is not listening does not keep "Playing" or the mic flash up.
    /// `conversationActive` remains in the signature so callers can pass the flag they already have.
    public static func shouldReturnAvatarToIdle(conversationActive _: Bool, listening: Bool) -> Bool {
        !listening
    }
}

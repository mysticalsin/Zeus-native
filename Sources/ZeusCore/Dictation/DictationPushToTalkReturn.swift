import Foundation

/// Whether a dictation insert presses Return.
///
/// Hold Shift while releasing push-to-talk, and Return follows the paste.
/// The mark is taken on that release. A Shift that is down only later, while the words are still
/// being transcribed, does not press Return. A press-to-toggle stop is not a hold release.
/// The mode's own send still presses Return.
public enum DictationPushToTalkReturn {
    public static func pressesReturn(autoSend: Bool, holdRelease: Bool, shiftAtRelease: Bool) -> Bool {
        if autoSend { return true }
        return holdRelease && shiftAtRelease
    }
}

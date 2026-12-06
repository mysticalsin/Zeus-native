import Foundation

/// Hold-to-speak uses the Superwhisper start and stop files.
/// Other dictation modes keep the page cue (Crystal, Glass, and the rest).
/// A hold does not open the notch volume HUD; music pause stays on the dictation controller.
/// `DictationPushToTalk` is the path that applies this to dictation and to talk.
public enum MurmurHoldCue {
    public static let opensVolumeHUD = false

    public static func playsClassicFiles(_ behavior: DictationBehavior) -> Bool {
        behavior == .holdToSpeak
    }

    public static func playsPageCue(_ behavior: DictationBehavior) -> Bool {
        !playsClassicFiles(behavior)
    }
}

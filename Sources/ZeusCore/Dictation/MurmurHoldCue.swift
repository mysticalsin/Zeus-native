import Foundation

/// Classic Superwhisper start and stop files for a dictation hold and a push-to-talk hold.
/// Other dictation modes keep the page cue (Crystal, Glass, and the rest).
/// A hold does not open the notch volume HUD; music pause stays on the dictation controller.
public enum MurmurHoldCue {
    public enum Lane: Equatable, Sendable {
        case dictation(DictationBehavior)
        case pushToTalk
    }

    public enum Sound: Equatable, Sendable {
        case classicStart
        case classicEnd
    }

    public static let opensVolumeHUD = false

    public static func playsClassicFiles(_ behavior: DictationBehavior) -> Bool {
        playsClassicFiles(.dictation(behavior))
    }

    public static func playsClassicFiles(_ lane: Lane) -> Bool {
        switch lane {
        case .dictation(let behavior): behavior == .holdToSpeak
        case .pushToTalk: true
        }
    }

    public static func playsPageCue(_ behavior: DictationBehavior) -> Bool {
        playsPageCue(.dictation(behavior))
    }

    public static func playsPageCue(_ lane: Lane) -> Bool {
        !playsClassicFiles(lane)
    }

    /// The classic file at the moment the hold opens. Empty for a page-cue mode.
    public static func opening(_ lane: Lane) -> [Sound] {
        playsClassicFiles(lane) ? [.classicStart] : []
    }

    /// The classic file that closes a hold: release, cancel, or a listen that never started.
    public static func closing(_ lane: Lane) -> [Sound] {
        playsClassicFiles(lane) ? [.classicEnd] : []
    }
}

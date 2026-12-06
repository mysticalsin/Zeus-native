import Foundation

/// Which sound a dictation moment uses.
public enum MurmurHoldSound: Equatable, Sendable {
    /// Superwhisper Classic file bundled at `Sources/Zeus/Sounds/StartClassic.m4a` or `StopClassic.m4a`.
    case classic(TalkCueKind)
    /// Crystal, Glass, and the other Settings › Dictation cues.
    case page(DictationCuePhase)
}

/// Hold-to-speak uses the Superwhisper start and stop files.
/// Other dictation modes keep the page cue (Crystal, Glass, and the rest).
/// A hold does not open the notch volume HUD; music pause stays on the dictation controller.
public enum MurmurHoldCue {
    public static let opensVolumeHUD = false

    public static func playsClassicFiles(_ behavior: DictationBehavior) -> Bool {
        behavior == .holdToSpeak
    }

    public static func playsPageCue(_ behavior: DictationBehavior) -> Bool {
        !playsClassicFiles(behavior)
    }

    /// The cue for one moment of a turn. `classicFiles` is latched when the turn starts so a
    /// later settings change cannot swap the stop sound.
    public static func sound(for phase: DictationCuePhase, classicFiles: Bool) -> MurmurHoldSound {
        guard classicFiles else { return .page(phase) }
        switch phase {
        case .start: return .classic(.start)
        case .stop, .cancel: return .classic(.end)
        }
    }

    /// The file a Command hold plays when Murmur listening starts.
    /// Bundle copies come first; the checkout file under `Sources/Zeus/Sounds` is next;
    /// the Superwhisper.app install is only the last resort.
    public static func listenStartFile(readable: (String) -> Bool) -> TalkCueSource {
        TalkCueFiles.resolve(.start, readable: readable)
    }
}

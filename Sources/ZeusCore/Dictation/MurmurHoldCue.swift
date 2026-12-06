import Foundation

/// What one dictation moment plays.
public enum MurmurHoldPlay: Equatable, Sendable {
    /// Shaped `StartClassic.m4a` or `StopClassic.m4a`, at the Settings volume (0...100).
    case classic(TalkCueKind, volumePercent: Int)
    /// Crystal, Glass, and the other Settings › Dictation cues.
    case page
    case silent
}

/// Hold-to-speak uses the Superwhisper start and stop files, shaped by `MurmurHoldPolish`.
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

    /// The cue for one moment. `classicFiles` is latched when the turn starts so a later
    /// settings change cannot swap the stop sound. None, a sound switch, meeting mode, or a
    /// test mute keeps the Classic file quiet. Press-to-toggle stays on the page cue.
    public static func play(
        phase: DictationCuePhase,
        classicFiles: Bool,
        dictationSounds: Bool,
        soundsOn: Bool,
        meeting: Bool,
        muted: Bool,
        styleIsNone: Bool,
        volumePercent: Int
    ) -> MurmurHoldPlay {
        guard dictationSounds else { return .silent }
        guard classicFiles else { return .page }
        guard soundsOn, !meeting, !muted, !styleIsNone else { return .silent }
        let volume = DictationCueSynth.clampedVolume(volumePercent)
        switch phase {
        case .start: return .classic(.start, volumePercent: volume)
        case .stop, .cancel: return .classic(.end, volumePercent: volume)
        }
    }

    /// A stop or cancel stays quiet when the start file never actually started.
    public static func audible(_ decision: MurmurHoldPlay, startAlreadyPlayed: Bool) -> MurmurHoldPlay {
        guard case .classic(let kind, _) = decision, kind == .end, !startAlreadyPlayed else { return decision }
        return .silent
    }

    /// The file a Command hold reads when Murmur listening starts.
    /// Bundle copies come first; the checkout file under `Sources/Zeus/Sounds` is next;
    /// the Superwhisper.app install is only the last resort.
    public static func listenStartFile(readable: (String) -> Bool) -> TalkCueSource {
        TalkCueFiles.resolve(.start, readable: readable)
    }
}

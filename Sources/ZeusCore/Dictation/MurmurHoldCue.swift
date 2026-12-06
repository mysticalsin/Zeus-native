import Foundation

/// What one dictation moment plays.
public enum MurmurHoldPlay: Equatable, Sendable {
    /// Shaped stereo `StartClassic.m4a` or `StopClassic.m4a`, at the Settings volume (0...100).
    /// `cutsTheOther` stops the cue that is already playing so a release does not sit on the start tail.
    case classic(TalkCueKind, volumePercent: Int, cutsTheOther: Bool)
    /// Crystal, Glass, and the other Settings › Dictation cues.
    case page(DictationCuePhase)
    case silent
}

/// One Command hold's cue pair. The start is remembered only after it actually begins,
/// so a refused microphone plays neither file. The stop plays once.
public struct MurmurHoldLatch: Equatable, Sendable {
    public private(set) var classicFiles = false
    public private(set) var startHeard = false
    public private(set) var stopHeard = false

    public init() {}

    /// `classicFiles` is latched for the whole turn. A later settings change cannot swap the stop.
    public mutating func arm(classicFiles: Bool) {
        self.classicFiles = classicFiles
        startHeard = false
        stopHeard = false
    }

    public mutating func disarm() {
        classicFiles = false
        startHeard = false
        stopHeard = false
    }

    /// The cue for one moment. Audio is not motion: `reduceMotion` does not silence the hold.
    /// None, a sound switch, meeting mode, or a test mute keeps the Classic file quiet.
    /// Press-to-toggle stays on the page cue, which applies its own switches.
    public mutating func resolve(
        phase: DictationCuePhase,
        dictationSounds: Bool = true,
        soundsOn: Bool = true,
        meeting: Bool = false,
        muted: Bool = false,
        styleIsNone: Bool = false,
        volumePercent: Int = DictationCueSynth.defaultVolume,
        reduceMotion: Bool = false
    ) -> MurmurHoldPlay {
        _ = reduceMotion
        guard dictationSounds else { return .silent }
        guard classicFiles else { return .page(phase) }
        guard soundsOn, !meeting, !muted, !styleIsNone else { return .silent }
        let volume = DictationCueSynth.clampedVolume(volumePercent)
        switch phase {
        case .start:
            guard !startHeard else { return .silent }
            return .classic(.start, volumePercent: volume, cutsTheOther: true)
        case .stop, .cancel:
            guard startHeard, !stopHeard else { return .silent }
            stopHeard = true
            return .classic(.end, volumePercent: volume, cutsTheOther: true)
        }
    }

    /// A start counts only when playback began. A failed decode does not unlock the stop.
    public mutating func note(_ decision: MurmurHoldPlay, played: Bool) {
        guard played, case .classic(.start, _, _) = decision else { return }
        startHeard = true
    }
}

/// Hold-to-speak uses the Superwhisper start and stop files, shaped by `MurmurHoldPolish`
/// with both ears kept. Other dictation modes keep the page cue (Crystal, Glass, and the rest).
/// A hold does not open the notch volume HUD; music pause stays on the dictation controller.
public enum MurmurHoldCue {
    public static let opensVolumeHUD = false

    public static func playsClassicFiles(_ behavior: DictationBehavior) -> Bool {
        behavior == .holdToSpeak
    }

    public static func playsPageCue(_ behavior: DictationBehavior) -> Bool {
        !playsClassicFiles(behavior)
    }

    /// The file a Command hold reads when Murmur listening starts.
    /// Bundle copies come first; the checkout file under `Sources/Zeus/Sounds` is next;
    /// the Superwhisper.app install is only the last resort.
    public static func listenStartFile(readable: (String) -> Bool) -> TalkCueSource {
        TalkCueFiles.resolve(.start, readable: readable)
    }
}

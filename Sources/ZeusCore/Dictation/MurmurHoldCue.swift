import Foundation

/// Hold-to-speak uses the Superwhisper start and stop files.
/// Other dictation modes keep the page cue (Crystal, Glass, and the rest).
/// A hold does not open the notch volume HUD; music pause stays on the dictation controller.
///
/// The Command-hold start file plays when listening starts, as the microphone is about to open.
/// The key-down that precedes that is silent, and a start that never opens the microphone plays neither file.
public enum MurmurHoldCue {
    public static let opensVolumeHUD = false

    public enum Moment: Equatable, Sendable {
        /// The key went down. Listening has not started.
        case keyDown
        /// The microphone is about to open.
        case listeningStarts
        /// Listening ended because the hold was released.
        case listeningEnds
        /// Listening had started, then the turn was cancelled.
        case cancelledAfterListening
        /// The microphone never opened.
        case startRefused
    }

    public enum Sound: Equatable, Sendable {
        case silent
        /// Superwhisper Classic (`StartClassic.m4a` / `StopClassic.m4a`).
        case classic(TalkCueKind)
        /// Crystal and the other Settings dictation cues.
        case page
    }

    public static func playsClassicFiles(_ behavior: DictationBehavior) -> Bool {
        behavior == .holdToSpeak
    }

    public static func playsPageCue(_ behavior: DictationBehavior) -> Bool {
        !playsClassicFiles(behavior)
    }

    /// `commandHold` is a hold-to-speak Command press. A button or another mode passes false.
    public static func sound(commandHold: Bool, at moment: Moment) -> Sound {
        guard commandHold else {
            return moment == .keyDown ? .silent : .page
        }
        switch moment {
        case .keyDown, .startRefused:
            return .silent
        case .listeningStarts:
            return .classic(.start)
        case .listeningEnds, .cancelledAfterListening:
            return .classic(.end)
        }
    }

    /// The Superwhisper Classic file name for a classic cue.
    /// Runtime lookup prefers the bundled copy, then the Superwhisper.app resource (`TalkCueFiles`).
    public static func classicFile(_ kind: TalkCueKind) -> String {
        TalkCueFiles.fileName(kind)
    }
}

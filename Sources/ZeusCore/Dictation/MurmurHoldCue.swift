import Foundation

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

    /// Quiet bed under a hold, the same file as the agent ambient loop, at half the dictation cue.
    public static let ambientFileName = "running_loop.m4a"
    public static let ambientVolumeScale = 0.5

    /// Dictation sounds, sound feedback, meeting mode, and output mute. One gate for the bed and the classic files.
    public struct Audibility: Equatable, Sendable {
        public var dictationSounds: Bool
        public var soundsOn: Bool
        public var meeting: Bool
        public var outputMuted: Bool

        public init(dictationSounds: Bool, soundsOn: Bool, meeting: Bool, outputMuted: Bool) {
            self.dictationSounds = dictationSounds
            self.soundsOn = soundsOn
            self.meeting = meeting
            self.outputMuted = outputMuted
        }

        public var plays: Bool { dictationSounds && soundsOn && !meeting && !outputMuted }
    }

    /// Classic files still belong to hold-to-speak. A closed gate plays neither edge.
    public static func playsClassicNow(_ behavior: DictationBehavior, audible: Audibility) -> Bool {
        playsClassicFiles(behavior) && audible.plays
    }

    /// The bed runs only while a hold is listening and the same gate is open.
    public static func playsAmbient(behavior: DictationBehavior, listening: Bool, audible: Audibility) -> Bool {
        playsClassicNow(behavior, audible: audible) && listening
    }

    /// Cue volume is 0...100. The bed is half of that, clamped.
    public static func ambientUnit(cuePercent: Int) -> Double {
        Double(DictationCueSynth.clampedVolume(cuePercent)) * ambientVolumeScale / 100
    }
}

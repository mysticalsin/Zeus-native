import Foundation

/// A quiet gray wash under an open Murmur turn.
///
/// The start and stop cues still mark the microphone. This bed does not play into that
/// microphone, replace those cues, pause playback, or open the volume HUD. Its gain is the
/// wash opacity, under the agent loop's half-volume. Sound off, a silent cue style, a meeting,
/// or that agent loop keeps it off. Reduce Motion does not hide it: the wash does not move.
public enum MurmurAmbientBed {
    /// Wash opacity, and the share of Sound volume the agent loop's half stays above.
    public static let gainOfSoundVolume = 0.22
    public static let playsIntoOpenMicrophone = false
    public static let opensVolumeHUD = false
    public static let replacesCues = false
    public static let pausesPlayback = false

    public struct Order: Equatable, Sendable {
        public var playing: Bool
        /// `gainOfSoundVolume` while playing, otherwise 0 so a stopped bed cannot linger.
        public var gain: Double

        public init(playing: Bool, gain: Double) {
            self.playing = playing
            self.gain = gain
        }
    }

    public static func order(
        listening: Bool,
        soundsOn: Bool,
        cuesSilent: Bool,
        meetingActive: Bool,
        agentLoopPlaying: Bool,
        reduceMotion: Bool = false
    ) -> Order {
        _ = reduceMotion
        let play = listening && soundsOn && !cuesSilent && !meetingActive && !agentLoopPlaying
        return Order(playing: play, gain: play ? gainOfSoundVolume : 0)
    }
}

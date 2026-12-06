import CoreGraphics
import Foundation

/// The closed music bar beside the notch.
///
/// A track that is showing stays on the bar while it plays and while it is paused, so play and
/// pause are the same control. The press is the one `playPause` command the music page already
/// sends. The hardware notch and the pill take the pointer only while that bar is the wing on
/// screen, so the control can be pressed. Nothing here starts playback.
public enum MusicBarTransport {
    /// Extra width on each closed wing so the play control and the level bars fit.
    public static let closedWingExtra: CGFloat = 18

    /// Live wings and a shown track. A pause does not hide the bar.
    public static func shows(liveWings: Bool, hasTrack: Bool) -> Bool {
        liveWings && hasTrack
    }

    /// The command the bar sends. Playing and paused share it; the hub turns it into play or pause.
    public static let command = MusicCommandKind.playPause

    public static func symbol(isPlaying: Bool) -> String {
        isPlaying ? "pause.fill" : "play.fill"
    }

    public static func label(isPlaying: Bool) -> String {
        isPlaying ? "Pause" : "Play"
    }
}

/// What to do when the shown player cannot be scripted.
///
/// Play, pause and skip still go out as a media key, and they do not raise a cue: a cue would
/// cover the music bar. Shuffle, repeat and seek have no media key, so they ask for Automation.
public enum MusicTransportRoute {
    public enum Fallback: Equatable, Sendable {
        case mediaKey
        case automationHint
        case none
    }

    public static func fallback(_ kind: MusicCommandKind) -> Fallback {
        switch kind {
        case .play, .pause, .playPause, .next, .previous:
            .mediaKey
        case .seek, .toggleShuffle, .cycleRepeat:
            .automationHint
        case .open:
            .none
        }
    }
}

/// `NX_KEYTYPE_*` values from `IOKit/hidsystem/ev_keymap.h`, and the `NSEvent` data1 a press uses.
public enum MusicKeyEvent {
    public static let play = 16
    public static let next = 17
    public static let previous = 18

    public static func data1(key: Int, down: Bool) -> Int {
        let state = down ? 0xA : 0xB
        return (key << 16) | (state << 8)
    }

    public static func modifierFlags(down: Bool) -> UInt {
        UInt((down ? 0xA : 0xB) << 8)
    }
}

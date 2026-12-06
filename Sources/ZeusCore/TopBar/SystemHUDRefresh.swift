import Foundation

/// A volume, brightness, or keyboard cue that is already up keeps its wing motion.
/// The level still changes. The closed notch does not spring again on every tick.
public enum SystemHUDRefresh {
    public static func continues(_ next: NotchCue, replacing current: NotchCue?) -> Bool {
        switch (current, next) {
        case (.volume, .volume), (.brightness, .brightness), (.keyboardBacklight, .keyboardBacklight):
            true
        default:
            false
        }
    }
}

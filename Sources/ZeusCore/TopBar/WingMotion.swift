import Foundation

/// Whether a closed-notch wing spring should start again.
///
/// Volume, brightness and keyboard backlight keep one identity for the whole
/// gesture. A new level is the same HUD, so the open spring does not restart.
public enum WingMotion {
    public static func hudIdentity(_ cue: NotchCue) -> SystemHUDKind? {
        switch cue {
        case .volume: .volume
        case .brightness: .brightness
        case .keyboardBacklight: .keyboardBacklight
        default: nil
        }
    }

    /// True when `next` is another reading of the HUD already on screen.
    public static func continues(_ current: NotchCue?, _ next: NotchCue) -> Bool {
        guard let current, let shown = hudIdentity(current), let incoming = hudIdentity(next) else { return false }
        return shown == incoming
    }
}

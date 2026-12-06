import Foundation

/// The empty album's music note is white at `grayedOpacity`. Mute and an unselected icon use that same gray.
/// A selected icon is full white only while it is not muted. The selected pill and the Unmute label stay,
/// so the state does not rest on the gray alone.
public enum MusicIconTone: Equatable, Sendable {
    case grayed
    case live

    /// White opacity of the empty album's `music.note`.
    public static let grayedOpacity = 0.55
    public static let liveOpacity = 1.0

    public static func tone(selected: Bool, muted: Bool) -> MusicIconTone {
        (selected && !muted) ? .live : .grayed
    }

    public static func opacity(selected: Bool, muted: Bool) -> Double {
        tone(selected: selected, muted: muted) == .live ? liveOpacity : grayedOpacity
    }
}

import Foundation

/// Which open pages wear Home's gray selected card.
///
/// Home already draws that surface on each card. Murmure (the dictation tab) and Music
/// were plain panels, so selecting them never showed the same gray card. Other tabs keep
/// their own panels. Reading this does not open a page, start dictation, or change playback.
public enum SelectedPanelSurface {
    /// `TopBarTab.dictation` is titled Murmure. `TopBarTab.music` is Music.
    public static let murmur = "dictation"
    public static let music = "music"
    public static let wrapped: Set<String> = [murmur, music]

    /// True only for Murmure and Music. Home is not wrapped: its cards already are the surface.
    public static func wraps(rawTab: String) -> Bool {
        wrapped.contains(rawTab)
    }

    /// Home, Murmure, and Music. A title such as "Murmure" is not a tab id and stays off.
    public static func usesHomeGray(rawTab: String) -> Bool {
        rawTab == "home" || wraps(rawTab: rawTab)
    }
}

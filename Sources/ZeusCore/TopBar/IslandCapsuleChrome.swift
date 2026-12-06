import CoreGraphics
import Foundation

/// The open island's tab capsule, polish pass 2.
///
/// The fill stays black, so the capsule reads as part of the island. The rim is a half-point
/// hairline centered on the edge: a 1 pt stroke drawn inside the shape ate the measured 3 pt
/// gap around the selected pill. A daily icon that is the open page uses that same pill.
public enum IslandCapsuleChrome {
    /// 1 px on a 2x display. A full point is two pixels and sits inside the fill.
    public static let hairline: CGFloat = 0.5
    /// White along the top of the black capsule, then the quieter bottom.
    public static let rimTop: Double = 0.22
    public static let rimBottom: Double = 0.08
    /// Unselected icons are white at 85 percent. The selected icon is full white, on the pill.
    public static let unselectedIcon: Double = 0.85
    public static let selectedIcon: Double = 1
    public static let symbolPoints: CGFloat = 12.5

    /// Space between the pill and the capsule's outer edge once the hairline is centered on that edge.
    public static var innerGap: CGFloat {
        (GlanceTopBar.tabRowHeight - GlanceTopBar.selectedPill.height) / 2 - hairline / 2
    }

    /// A daily icon that is the open page draws the same pill and title as a primary tab.
    public static func usesSelectedPill(selected: Bool) -> Bool { selected }
}

import CoreGraphics
import Foundation

/// Where the open panel's Home bar (the tab capsule) sits.
///
/// The Glance row is 38 pt from the top of the screen. On a 220 by 38 housing that row is the
/// camera housing, so the housing covers the top of the bar. The bar moves down by about 2% of
/// that screen's height, and by any part of the housing that already extends past 38 pt. A display
/// with no housing keeps the Glance row. The closed island is a different shape and still hangs
/// from the top of the screen.
public enum HomeBarPlacement {
    /// About 2% of the screen height.
    public static let dropFraction: CGFloat = 0.02

    /// How far the Home bar sits below `GlanceTopBar.tabRowTop` before the current page's extras.
    /// Zero when the screen or the housing is missing, not finite, or not positive.
    /// The tallest open page, with nothing else added, still fits in the notch window.
    public static func drop(screenHeight: CGFloat, notchHeight: CGFloat) -> CGFloat {
        guard screenHeight.isFinite, notchHeight.isFinite, screenHeight > 0, notchHeight > 0 else { return 0 }
        let overlap = max(0, notchHeight - GlanceTopBar.tabRowTop)
        let wanted = overlap + screenHeight * dropFraction
        let room = GlanceTopBar.windowHeight - GlanceTopBar.bodyHeight(home: false)
        return min(wanted, max(0, room))
    }

    /// The same drop, shortened so this page and the height already taken under the tab row
    /// (an approval card, the Home strip) still end inside the notch window.
    /// A non-finite value does not move the bar.
    public static func fitted(drop wanted: CGFloat, home: Bool, occupied: CGFloat) -> CGFloat {
        guard wanted.isFinite, occupied.isFinite else { return 0 }
        let room = GlanceTopBar.windowHeight - GlanceTopBar.bodyHeight(home: home) - max(0, occupied)
        return min(max(0, wanted), max(0, room))
    }

    /// Top of the Home bar, in points from the top of the screen, when nothing else is added under it.
    public static func top(screenHeight: CGFloat, notchHeight: CGFloat) -> CGFloat {
        GlanceTopBar.tabRowTop + drop(screenHeight: screenHeight, notchHeight: notchHeight)
    }
}

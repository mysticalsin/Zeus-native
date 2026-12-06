import CoreGraphics
import Foundation

/// Where the open panel's Home bar sits. The Glance tab row is 38 pt from the top of the screen,
/// and that is the camera housing on a 220 x 38 notch, so the housing covers the top of the bar.
/// The bar moves down by about 2% of that screen's height, plus any part of the housing that
/// already extends past 38 pt. A display with no housing keeps the Glance row. The closed island
/// is a different shape: it still hangs from the top of the screen.
public enum HomeBarPlacement {
    /// About 2% of the screen height.
    public static let dropFraction: CGFloat = 0.02

    /// How far the Home bar sits below `GlanceTopBar.tabRowTop`.
    /// Zero when the screen or the housing is missing, not finite, or not positive.
    /// The tallest open page still fits in the notch window.
    public static func drop(screenHeight: CGFloat, notchHeight: CGFloat) -> CGFloat {
        guard screenHeight.isFinite, notchHeight.isFinite, screenHeight > 0, notchHeight > 0 else { return 0 }
        let overlap = max(0, notchHeight - GlanceTopBar.tabRowTop)
        let wanted = overlap + screenHeight * dropFraction
        let room = GlanceTopBar.windowHeight - GlanceTopBar.bodyHeight(home: false)
        return min(wanted, max(0, room))
    }

    /// Top of the Home bar, in points from the top of the screen.
    public static func top(screenHeight: CGFloat, notchHeight: CGFloat) -> CGFloat {
        GlanceTopBar.tabRowTop + drop(screenHeight: screenHeight, notchHeight: notchHeight)
    }
}

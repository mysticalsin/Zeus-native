import CoreGraphics
import Foundation

/// Where the open panel's tab row sits. The Glance row is 38 pt from the top of the screen, and on a
/// 220 x 38 housing that row is the camera housing, so the housing covers the top of the bar.
/// The bar moves down by about 2% of that screen's height, plus any part of the housing that already
/// extends past 38 pt. A display with no housing keeps the Glance row. The closed island is a different
/// shape and still hangs from the top of the screen.
public enum HomeBarPlacement {
    /// About 2% of the screen height.
    public static let dropFraction: CGFloat = 0.02

    /// How far the tab row sits below `GlanceTopBar.tabRowTop` before the current page's extras.
    /// Zero when the screen or the housing is missing, not finite, or not positive.
    /// The tallest open page, with nothing else added, still ends inside the notch window.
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

    /// Top of the tab row, in points from the top of the screen, when nothing else is added under it.
    public static func top(screenHeight: CGFloat, notchHeight: CGFloat) -> CGFloat {
        GlanceTopBar.tabRowTop + drop(screenHeight: screenHeight, notchHeight: notchHeight)
    }

    /// The open tab row's hit rectangle, in AppKit points (origin at the bottom left).
    /// `centre` is the frame the open shape is centred on. `drop` is how far the row sits below the Glance row.
    /// The rectangle is the header that holds the capsule: the body, less the leading and trailing insets.
    public static func capsuleHitRect(centre: CGRect, drop: CGFloat) -> CGRect {
        let fromTop = GlanceTopBar.tabRowTop + drop
        let width = GlanceTopBar.bodyWidth - GlanceTopBar.tabRowInset - GlanceTopBar.rowTrailing
        let x = centre.midX - GlanceTopBar.bodyWidth / 2 + GlanceTopBar.tabRowInset
        return CGRect(x: x, y: centre.maxY - fromTop - GlanceTopBar.tabRowHeight,
                      width: width, height: GlanceTopBar.tabRowHeight)
    }

    /// The whole hit rectangle lies inside the notch window. A point on the window's far edge counts as inside.
    public static func capsuleHitsInsideWindow(centre: CGRect, windowScreen: CGRect, drop: CGFloat) -> Bool {
        guard drop.isFinite, centre.isFinite, windowScreen.isFinite else { return false }
        let rect = capsuleHitRect(centre: centre, drop: drop)
        let window = GlanceTopBar.windowFrame(screen: windowScreen)
        guard rect.width > 0, rect.height > 0, rect.isFinite else { return false }
        return rect.minX >= window.minX && rect.maxX <= window.maxX
            && rect.minY >= window.minY && rect.maxY <= window.maxY
    }

    /// The top of the hit rectangle is at or below the housing. A housing of zero leaves the Glance row clear.
    public static func capsuleClearsHousing(centre: CGRect, notchHeight: CGFloat, drop: CGFloat) -> Bool {
        guard notchHeight.isFinite, drop.isFinite, centre.isFinite else { return false }
        let rect = capsuleHitRect(centre: centre, drop: drop)
        let housingBottom = centre.maxY - max(0, notchHeight)
        return rect.maxY <= housingBottom + 0.001
    }

    /// The open shape takes the mouse at the hit rectangle's corners and centre, so those clicks reach the capsule.
    public static func capsuleShapeTakesTheHits(centre: CGRect, drop: CGFloat, panelSize: CGSize) -> Bool {
        guard drop.isFinite, centre.isFinite, panelSize.width.isFinite, panelSize.height.isFinite else { return false }
        let rect = capsuleHitRect(centre: centre, drop: drop)
        guard rect.width > 0, rect.height > 0 else { return false }
        let points = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.midX, y: rect.midY),
        ]
        return points.allSatisfy { GlanceTopBar.openShapeContains($0, screen: centre, size: panelSize) }
    }
}

private extension CGRect {
    var isFinite: Bool { minX.isFinite && minY.isFinite && width.isFinite && height.isFinite }
}

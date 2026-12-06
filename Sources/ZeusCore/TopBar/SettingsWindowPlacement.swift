import CoreGraphics
import Foundation

/// Where the Settings window sits so its close button is not under the notch.
///
/// The window is centred in the visible frame when it fits. Its top edge never crosses the
/// clearance under the menu bar, including when the closed bar is lowered. A short display keeps
/// that top edge clear even if the bottom of the window passes the visible frame.
public enum SettingsWindowPlacement {
    public static func clearance(topOffset: CGFloat, notchBand: CGFloat) -> CGFloat {
        max(18, topOffset + notchBand + 12)
    }

    public static func origin(size: CGSize, visible: CGRect, topOffset: CGFloat, notchBand: CGFloat) -> CGPoint {
        let safeTop = visible.maxY - clearance(topOffset: topOffset, notchBand: notchBand)
        let x = (visible.minX + (visible.width - size.width) / 2).rounded()
        let centeredY = (visible.minY + (max(0, safeTop - visible.minY) - size.height) / 2).rounded()
        let maxYOrigin = safeTop - size.height
        let y = min(centeredY, maxYOrigin).rounded(.down)
        return CGPoint(x: x, y: y)
    }

    /// The title-bar close control is at the top. It is usable when that edge is on or below `safeTop`.
    public static func closeIsBelowNotch(origin: CGPoint, height: CGFloat, visible: CGRect,
                                         topOffset: CGFloat, notchBand: CGFloat) -> Bool {
        origin.y + height <= visible.maxY - clearance(topOffset: topOffset, notchBand: notchBand) + 0.01
    }
}

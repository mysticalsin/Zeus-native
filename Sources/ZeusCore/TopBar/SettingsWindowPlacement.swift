import CoreGraphics
import Foundation

/// Where the Settings window sits so its close button is not under the notch, and which corner
/// belongs to the traffic lights.
///
/// The window is centred in the visible frame when it fits. A window wider than the screen keeps
/// its left edge, and the close button, on the visible frame. Its top edge never crosses the
/// clearance under the menu bar, including when the closed bar is lowered. A short display keeps
/// that top edge clear even if the bottom of the window passes the visible frame.
public enum SettingsWindowPlacement {
    public static let buttonDiameter: CGFloat = 12
    public static let buttonSpacing: CGFloat = 8
    public static let buttonLeading: CGFloat = 18
    public static let buttonTop: CGFloat = 18
    /// Quiet air under the lights before the sidebar identity.
    public static let bandPadding: CGFloat = 10
    /// Extra points around a live traffic light that still belong to the button.
    public static let liveButtonSlop: CGFloat = 6

    public static var bandHeight: CGFloat { buttonTop + buttonDiameter + bandPadding }

    /// The sidebar mark. These match the window as it is drawn; both sit below `bandHeight`.
    public static let mascotX: CGFloat = 26
    public static let mascotY: CGFloat = 48
    public static let mascotSide: CGFloat = 48
    public static let wordmarkX: CGFloat = 90
    public static let wordmarkY: CGFloat = 51

    public static var mascotFrame: CGRect {
        CGRect(x: mascotX, y: mascotY, width: mascotSide, height: mascotSide)
    }

    public static var closeFrame: CGRect {
        CGRect(x: buttonLeading, y: buttonTop, width: buttonDiameter, height: buttonDiameter)
    }

    /// Close, minimize, and zoom, top-left origin, y down. Empty when the window cannot hold them.
    public static func buttonFrames(in size: CGSize) -> [CGRect] {
        let needed = buttonLeading + 3 * buttonDiameter + 2 * buttonSpacing
        guard size.width + 0.01 >= needed, size.height + 0.01 >= buttonTop + buttonDiameter else { return [] }
        return (0..<3).map { index in
            let x = buttonLeading + CGFloat(index) * (buttonDiameter + buttonSpacing)
            return CGRect(x: x, y: buttonTop, width: buttonDiameter, height: buttonDiameter)
        }
    }

    public static func yields(point: CGPoint, frames: [CGRect], slop: CGFloat = 4) -> Bool {
        frames.contains { frame in
            point.x >= frame.minX - slop && point.x <= frame.maxX + slop
                && point.y >= frame.minY - slop && point.y <= frame.maxY + slop
        }
    }

    /// `viewPoint` is AppKit (origin bottom-left). The reserved frames are top-left, y down.
    public static func yields(viewPoint: CGPoint, viewSize: CGSize, slop: CGFloat = 4) -> Bool {
        let flipped = CGPoint(x: viewPoint.x, y: viewSize.height - viewPoint.y)
        return yields(point: flipped, frames: buttonFrames(in: viewSize), slop: slop)
    }

    public static func intersectsClose(_ rect: CGRect, slop: CGFloat = 4) -> Bool {
        let expanded = CGRect(
            x: closeFrame.minX - slop, y: closeFrame.minY - slop,
            width: closeFrame.width + 2 * slop, height: closeFrame.height + 2 * slop)
        return rect.minX < expanded.maxX && rect.maxX > expanded.minX
            && rect.minY < expanded.maxY && rect.maxY > expanded.minY
    }

    public static func identityClearsBand(originY: CGFloat) -> Bool {
        originY + 0.01 >= bandHeight
    }

    public static func clearance(topOffset: CGFloat, notchBand: CGFloat) -> CGFloat {
        max(18, topOffset + notchBand + 12)
    }

    /// The window never stands taller than the room under the notch.
    public static func fittedSize(_ preferred: CGSize, visible: CGRect, topOffset: CGFloat, notchBand: CGFloat) -> CGSize {
        let room = visible.height - clearance(topOffset: topOffset, notchBand: notchBand)
        return CGSize(width: preferred.width, height: min(preferred.height, max(320, room.rounded(.down))))
    }

    public static func screenIndex(of point: CGPoint, frames: [CGRect]) -> Int? {
        frames.firstIndex { $0.contains(point) }
    }

    public static func origin(size: CGSize, visible: CGRect, topOffset: CGFloat, notchBand: CGFloat) -> CGPoint {
        let safeTop = visible.maxY - clearance(topOffset: topOffset, notchBand: notchBand)
        let rawX = visible.minX + (visible.width - size.width) / 2
        let minX = visible.minX
        let maxX = max(minX, visible.maxX - size.width)
        let x = min(max(rawX, minX), maxX).rounded()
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

    /// The close button is reachable when its own rect is on the visible frame and on or below
    /// the notch clearance.
    public static func closeIsReachable(origin: CGPoint, windowSize: CGSize, visible: CGRect,
                                        topOffset: CGFloat, notchBand: CGFloat) -> Bool {
        let frame = closeFrame
        let buttonTop = origin.y + windowSize.height - frame.minY
        let buttonBottom = buttonTop - frame.height
        let buttonLeading = origin.x + frame.minX
        let buttonTrailing = buttonLeading + frame.width
        let safeTop = visible.maxY - clearance(topOffset: topOffset, notchBand: notchBand)
        return buttonTop <= safeTop + 0.01
            && buttonBottom >= visible.minY - 0.01
            && buttonTop <= visible.maxY + 0.01
            && buttonLeading >= visible.minX - 0.01
            && buttonTrailing <= visible.maxX + 0.01
    }
}

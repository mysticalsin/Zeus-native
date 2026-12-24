import Foundation

/// A rectangle in AppKit screen coordinates (origin bottom-left, y up), in points.
public struct VisualizeLayoutRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
}

/// Where the hologram panel sits: about 55% of the pointer screen's width, centred under the notch.
/// Pure so the placement is tested without a screen.
public enum VisualizeHologramLayout {
    public static let widthFraction = 0.55
    public static let aspectHeightOverWidth = 0.62
    public static let maxHeightFraction = 0.72
    public static let gapBelowNotch = 12.0
    public static let screenMargin = 12.0
    /// Used when the screen has no hardware notch: a pill the size of the synthetic notch surface.
    public static let syntheticNotchHeight = 32.0

    public static func frame(screenFrame: VisualizeLayoutRect, notchRect: VisualizeLayoutRect?) -> VisualizeLayoutRect {
        let width = screenFrame.width * widthFraction
        let height = min(width * aspectHeightOverWidth, screenFrame.height * maxHeightFraction)
        let centreX = notchRect?.midX ?? screenFrame.midX
        let topEdge = (notchRect?.minY ?? (screenFrame.maxY - syntheticNotchHeight)) - gapBelowNotch
        let placed = VisualizeLayoutRect(x: centreX - width / 2, y: topEdge - height, width: width, height: height)
        return clamped(placed, in: screenFrame)
    }

    /// Keeps `frame` fully on `screenFrame` (inside the margin), so a moved panel never ends up unreachable.
    public static func clamped(_ frame: VisualizeLayoutRect, in screenFrame: VisualizeLayoutRect) -> VisualizeLayoutRect {
        var result = frame
        result.width = min(result.width, screenFrame.width - 2 * screenMargin)
        result.height = min(result.height, screenFrame.height - 2 * screenMargin)
        result.x = min(max(result.x, screenFrame.minX + screenMargin), screenFrame.maxX - screenMargin - result.width)
        result.y = min(max(result.y, screenFrame.minY + screenMargin), screenFrame.maxY - screenMargin - result.height)
        return result
    }

    /// After a move: keeps at least `minimumVisibleLength` points of the panel (each way) on some
    /// visible screen. A panel on another display, or across two, is fine. Otherwise it is pulled back
    /// onto the nearest screen. With no screens the frame is returned unchanged.
    public static func reachableFrame(
        _ frame: VisualizeLayoutRect,
        visibleScreenFrames: [VisualizeLayoutRect],
        minimumVisibleLength: Double = 80
    ) -> VisualizeLayoutRect {
        guard !visibleScreenFrames.isEmpty else { return frame }
        let neededWidth = min(minimumVisibleLength, frame.width)
        let neededHeight = min(minimumVisibleLength, frame.height)
        func overlap(_ screen: VisualizeLayoutRect) -> (width: Double, height: Double) {
            (min(frame.maxX, screen.maxX) - max(frame.minX, screen.minX),
             min(frame.maxY, screen.maxY) - max(frame.minY, screen.minY))
        }
        if visibleScreenFrames.contains(where: { overlap($0).width >= neededWidth && overlap($0).height >= neededHeight }) {
            return frame
        }
        let frameCentreX = frame.midX
        let frameCentreY = frame.y + frame.height / 2
        let nearest = visibleScreenFrames.min { first, second in
            func distance(_ screen: VisualizeLayoutRect) -> Double {
                let dx = max(screen.minX - frameCentreX, 0, frameCentreX - screen.maxX)
                let dy = max(screen.minY - frameCentreY, 0, frameCentreY - screen.maxY)
                return dx * dx + dy * dy
            }
            return distance(first) < distance(second)
        } ?? visibleScreenFrames[0]
        var result = frame
        result.x = min(max(frame.x, nearest.minX + neededWidth - frame.width), nearest.maxX - neededWidth)
        result.y = min(max(frame.y, nearest.minY + neededHeight - frame.height), nearest.maxY - neededHeight)
        return result
    }
}

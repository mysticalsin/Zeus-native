import Foundation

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

/// STUB (fail-first): the interface only.
public enum VisualizeHologramLayout {
    public static let widthFraction = 0.55
    public static let maxHeightFraction = 0.72
    public static let gapBelowNotch = 12.0
    public static let screenMargin = 12.0

    public static func frame(screenFrame: VisualizeLayoutRect, notchRect: VisualizeLayoutRect?) -> VisualizeLayoutRect {
        screenFrame
    }

    public static func clamped(_ frame: VisualizeLayoutRect, in screenFrame: VisualizeLayoutRect) -> VisualizeLayoutRect {
        frame
    }
}

import Foundation

/// Pure toggle logic for filling a display's visible frame without creating a new macOS Space.
///
/// The first invocation saves the window's prior frame and returns the display's visible frame.
/// Invoking again while the window already fills that visible frame restores the saved frame.
public enum WindowFillToggle {
    /// Edge tolerance in points when deciding whether a window already fills the visible frame.
    public static let matchTolerance: Double = 6

    public enum Decision: Equatable, Sendable {
        case fill(target: TileRect, saving: TileRect)
        case restore(target: TileRect)
    }

    private static func isValid(_ rect: TileRect) -> Bool {
        rect.x.isFinite && rect.y.isFinite && rect.width.isFinite && rect.height.isFinite
            && rect.width > 0 && rect.height > 0
            && (rect.x + rect.width).isFinite && (rect.y + rect.height).isFinite
    }

    public static func nextFrame(
        current: TileRect,
        visibleFrame: TileRect,
        remembered: TileRect?
    ) -> Decision? {
        guard isValid(current), isValid(visibleFrame) else { return nil }
        if let saved = remembered, isValid(saved), matches(current, visibleFrame) {
            return .restore(target: saved)
        }
        return .fill(target: visibleFrame, saving: current)
    }

    public static func matches(_ a: TileRect, _ b: TileRect, tolerance: Double = matchTolerance) -> Bool {
        guard tolerance.isFinite, tolerance >= 0,
              a.x.isFinite, a.y.isFinite, a.width.isFinite, a.height.isFinite,
              b.x.isFinite, b.y.isFinite, b.width.isFinite, b.height.isFinite
        else { return false }
        return abs(a.x - b.x) <= tolerance
            && abs(a.y - b.y) <= tolerance
            && abs(a.width - b.width) <= tolerance
            && abs(a.height - b.height) <= tolerance
    }
}

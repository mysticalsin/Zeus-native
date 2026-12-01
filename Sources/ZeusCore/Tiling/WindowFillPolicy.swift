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

    public static func nextFrame(
        current: TileRect,
        visibleFrame: TileRect,
        remembered: TileRect?
    ) -> Decision? {
        guard current.width.isFinite, current.height.isFinite,
              visibleFrame.width.isFinite, visibleFrame.height.isFinite,
              visibleFrame.width > 0, visibleFrame.height > 0 else { return nil }
        if let saved = remembered, matches(current, visibleFrame) {
            return .restore(target: saved)
        }
        return .fill(target: visibleFrame, saving: current)
    }

    public static func matches(_ a: TileRect, _ b: TileRect, tolerance: Double = matchTolerance) -> Bool {
        abs(a.x - b.x) <= tolerance
            && abs(a.y - b.y) <= tolerance
            && abs(a.width - b.width) <= tolerance
            && abs(a.height - b.height) <= tolerance
    }
}

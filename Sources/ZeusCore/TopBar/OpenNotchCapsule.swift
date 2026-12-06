import CoreGraphics
import Foundation

/// The open notch header is one capsule. Primary tabs stay on the left. Daily tabs that are
/// not already in that row sit on the right. A hit counts only inside the window, and a point
/// in the window that misses the capsule is cleared.
public enum OpenNotchCapsule {
    /// Today, Music, Calendar, To-do, Weather. The same logos the header keeps one click away.
    public static let dailyOrder: [TopBarTab] = [.today, .music, .calendar, .todo, .weather]

    public struct Row: Equatable, Sendable {
        public var primary: [TopBarTab]
        public var daily: [TopBarTab]

        public init(primary: [TopBarTab], daily: [TopBarTab]) {
            self.primary = primary
            self.daily = daily
        }

        /// Left to right: the primary row, then the daily tabs.
        public var ordered: [TopBarTab] { primary + daily }
    }

    /// One capsule. `primary` is the visible primary tabs, with the selected tab kept.
    /// A daily tab already in that list is not drawn again. Snapshots omit the daily side.
    public static func row(primary: [TopBarTab], selected: TopBarTab, snapshot: Bool) -> Row {
        let visible = GlanceTabRow.visible(primary, selected: selected)
        let daily = snapshot ? [] : dailyOrder.filter { !visible.contains($0) }
        return Row(primary: visible, daily: daily)
    }

    /// Whether `point` lies in `rect`, including the max edges `CGRect.contains` leaves out.
    public static func contains(_ point: CGPoint, rect: CGRect) -> Bool {
        guard rect.width > 0, rect.height > 0, !rect.isNull, !rect.isInfinite else { return false }
        return point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.minY && point.y <= rect.maxY
    }

    /// The capsule rectangle clipped to the window. Null when they do not overlap.
    public static func liveRect(capsule: CGRect, window: CGRect) -> CGRect {
        guard capsule.width > 0, capsule.height > 0, window.width > 0, window.height > 0 else { return .null }
        let live = capsule.intersection(window)
        if live.isNull || live.isEmpty || live.width <= 0 || live.height <= 0 { return .null }
        return live
    }

    /// A capsule hit that lands inside the window. A point on the capsule outside the window is not a hit.
    public static func accepts(_ point: CGPoint, capsule: CGRect, window: CGRect) -> Bool {
        contains(point, rect: liveRect(capsule: capsule, window: window))
    }

    /// True when `point` is inside the window and not on the open capsule, so the hit is cleared.
    /// A point outside the window is left to whatever window owns it.
    public static func clearsHitInWindow(_ point: CGPoint, window: CGRect, onCapsule: Bool) -> Bool {
        contains(point, rect: window) && !onCapsule
    }
}

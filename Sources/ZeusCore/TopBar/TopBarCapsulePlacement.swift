import Foundation

/// Where the open top bar puts Calendar, Weather, and To-do.
///
/// There is one tab capsule. Those three sit immediately to its right, in that order,
/// and are not drawn as a second capsule. Today and Music stay inside the capsule when
/// the primary row omitted them. A snapshot keeps the saved row in the capsule so a
/// frozen frame does not grow a live-only cluster.
public enum TopBarCapsulePlacement {
    /// Reading order to the right of the one capsule.
    public static let rightOfCapsule: [TopBarTab] = [.calendar, .weather, .todo]

    /// Logos that remain inside the one capsule when the primary row does not already show them.
    public static let insideCapsule: [TopBarTab] = [.today, .music]

    public struct Split: Equatable, Sendable {
        public var capsule: [TopBarTab]
        public var inside: [TopBarTab]
        public var right: [TopBarTab]

        public init(capsule: [TopBarTab], inside: [TopBarTab], right: [TopBarTab]) {
            self.capsule = capsule
            self.inside = inside
            self.right = right
        }
    }

    /// `tabs` is the saved row. Selecting Calendar, Weather, or To-do does not take a slot
    /// away from the capsule. The right cluster is fixed; it is not a second copy of those tabs.
    public static func split(tabs: [TopBarTab], selected: TopBarTab, snapshot: Bool) -> Split {
        if snapshot {
            return Split(capsule: GlanceTabRow.visible(tabs, selected: selected), inside: [], right: [])
        }
        let parked = Set(rightOfCapsule)
        let primary = tabs.filter { !parked.contains($0) }
        let anchor = parked.contains(selected) ? TopBarTab.home : selected
        let capsule = GlanceTabRow.visible(primary, selected: anchor)
        let inside = insideCapsule.filter { !capsule.contains($0) }
        return Split(capsule: capsule, inside: inside, right: rightOfCapsule)
    }
}

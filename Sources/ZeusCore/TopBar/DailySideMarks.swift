import Foundation

/// Calendar, Weather, and To-do on the right of the one top-bar capsule.
///
/// The three stay in that capsule with Today and Music. Their logos do not share a shape
/// with each other, with Home's grid, or with Today's horizon. The gap between them is
/// wider than the tight primary-row gap. A selected one uses Home's gray pill.
public enum DailySideMarks {
    /// Right-side order inside the capsule: Calendar, then To-do, then Weather.
    public static let tabs = ["calendar", "todo", "weather"]

    /// Points between the three logos when the row has room.
    public static let iconSpacing = 10.0
    /// Points between them when earbuds share the row. Still the primary tab gap, not the old 2 pt crush.
    public static let iconSpacingCrowded = 8.0
    /// Extra lead before the cluster, inside the same capsule.
    public static let clusterLeadOpen = 10.0
    public static let clusterLeadCrowded = 6.0
    /// Unselected logo slot, wide enough that the ink does not touch the next mark.
    public static let iconSlot = 26.0
    /// Selected slot: Home's gray pill around the logo, without a second label.
    public static let selectedSlot = 32.0
    public static let iconPointSize = 13.5

    /// Home's selected pill, measured on the live pair (parity/N4): 53, 53, 55.
    public static let selectionFill = "homePill"
    public static let homePillRed = 53.0 / 255
    public static let homePillGreen = 53.0 / 255
    public static let homePillBlue = 55.0 / 255

    public static func spacing(crowded: Bool) -> Double { crowded ? iconSpacingCrowded : iconSpacing }

    public static func clusterLead(crowded: Bool) -> Double { crowded ? clusterLeadCrowded : clusterLeadOpen }

    /// A page, a square check, and a cloud with a sun. Unknown ids have no logo.
    public static func logo(_ id: String) -> String {
        switch id {
        case "calendar": "calendar"
        case "todo": "checkmark.square.fill"
        case "weather": "cloud.sun.fill"
        default: ""
        }
    }

    public static func isHomePill(red: Double, green: Double, blue: Double) -> Bool {
        abs(red - homePillRed) < 0.000_001
            && abs(green - homePillGreen) < 0.000_001
            && abs(blue - homePillBlue) < 0.000_001
    }
}

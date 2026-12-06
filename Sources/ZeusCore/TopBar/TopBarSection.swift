import Foundation

/// The open top bar as one section.
///
/// Calendar, Music, To-do and Weather sit on the right, in that order. Today, when it is showing,
/// sits in the slot just before them. The icons that lead the section are plain system symbols:
/// a brand logo, or a second copy of a mark already in the row, is not drawn there. Every icon
/// keeps a place. A real bar width spreads those places from the leading edge to the trailing edge.
///
/// Home's selected pill is the gray measured on the live pair (53, 53, 55). Music and the last
/// four icons use that same gray. The numbers for the Home bar's drop match `GlanceTopBar`.
public enum TopBarSection {
    /// Trailing edge of the one section, in draw order.
    public static let rightCluster = ["calendar", "music", "todo", "weather"]
    public static let today = "today"
    /// Gap used when the row is not being asked to fill a real bar.
    public static let minimumGap = 2.0
    /// Unselected icon slot, and the gray pill around a selected icon that does not show its name.
    public static let iconSlot = 22.0
    public static let selectedIconSlot = 32.0
    /// The open body. A proposal wider than this is a fitting probe, not a bar to fill.
    public static let barLimit = 870.0
    /// Home's selected pill. Music and the last four use these same channels.
    public static let homePillRed = 53.0 / 255
    public static let homePillGreen = 53.0 / 255
    public static let homePillBlue = 55.0 / 255

    /// Plain marks for a leading icon that would otherwise be a lookalike. None of these names
    /// contain "logo".
    public static let plainMarks = [
        "circle", "circle.fill", "smallcircle.filled.circle", "circle.dotted",
        "square", "square.fill", "app", "app.fill",
        "triangle", "triangle.fill", "diamond", "diamond.fill",
        "seal", "seal.fill", "pentagon", "pentagon.fill",
        "hexagon", "hexagon.fill", "octagon", "octagon.fill",
    ]

    /// One row. The right cluster is pulled to the trailing edge even when a saved row had it
    /// in the middle. Selecting one of those icons does not take a leading slot.
    /// `includeDaily` adds Today and the four even when the saved row omitted them. A snapshot
    /// passes false and only parks icons the saved row already had.
    public static func ordered(primary: [String], selected: String, includeDaily: Bool, maxLeading: Int = 14) -> [String] {
        let pinned = Set(rightCluster)
        var seen = Set<String>()
        var leading = primary.filter { $0 != today && !pinned.contains($0) && seen.insert($0).inserted }
        let anchor = (pinned.contains(selected) || selected == today) ? (leading.first ?? selected) : selected
        if maxLeading > 0, leading.count > maxLeading {
            var kept = Array(leading.prefix(maxLeading))
            if !kept.contains(anchor), leading.contains(anchor) {
                kept[kept.count - 1] = anchor
            }
            leading = kept
        }
        var row = leading
        var placed = Set(leading)
        if (includeDaily || primary.contains(today)), placed.insert(today).inserted {
            row.append(today)
        }
        let trailing = includeDaily ? rightCluster : rightCluster.filter { primary.contains($0) }
        for id in trailing where placed.insert(id).inserted {
            row.append(id)
        }
        return row
    }

    /// A brand mark, or a name that says it is a logo. The leading icons do not draw these.
    public static func isLookalikeLogo(_ symbol: String) -> Bool {
        let name = symbol.lowercased()
        if name.contains("logo") { return true }
        return name == "applelogo"
    }

    /// The symbol each icon draws. Leading lookalikes and repeated leading marks become a plain
    /// mark that is not already in the row. The right cluster and Today keep the symbol they were given.
    public static func marks(ids: [String], symbols: [String: String]) -> [String] {
        let pinned = Set(rightCluster + [today])
        var used = Set<String>()
        for id in ids where pinned.contains(id) {
            let symbol = symbols[id] ?? ""
            if !symbol.isEmpty { used.insert(symbol) }
        }
        return ids.map { id in
            let raw = symbols[id] ?? ""
            if pinned.contains(id) { return raw.isEmpty ? "circle" : raw }
            return leadingMark(raw, used: &used)
        }
    }

    /// True when this icon is the open page and it is on the row. The pill is Home's gray,
    /// including for Music and the last four.
    public static func usesHomeGrayPill(id: String, selected: String, row: [String]) -> Bool {
        id == selected && row.contains(id)
    }

    /// Home, Music, and the last four icons. A selected one of these wears Home's gray pill.
    public static func sharesHomeGray(id: String, row: [String]) -> Bool {
        if id == "home" || id == "music" { return true }
        return row.suffix(4).contains(id)
    }

    /// The same channels as Home's pill. Anything else is a different gray.
    public static func isHomePill(red: Double, green: Double, blue: Double) -> Bool {
        abs(red - homePillRed) < 0.000_001
            && abs(green - homePillGreen) < 0.000_001
            && abs(blue - homePillBlue) < 0.000_001
    }

    /// Leading pages show their name inside the pill. Today and the right cluster stay icons.
    public static func showsTitle(id: String, selected: String) -> Bool {
        id == selected && id != today && !rightCluster.contains(id)
    }

    /// A proposed width the open header can actually be. Nil, a non-finite value, or a width
    /// past the body is a fitting probe.
    public static func acceptsBar(_ bar: Double?) -> Bool {
        guard let bar, bar.isFinite, bar > 0 else { return false }
        return bar <= barLimit
    }

    /// Places every width. Icons keep their widths when they fit; the gaps are equal and the
    /// last icon's trailing edge is the bar. A bar that is too narrow scales every slot, including
    /// the last, so nothing is dropped or left past the trailing edge. A probe stays compact.
    public static func place(widths: [Double], bar: Double?) -> TopBarSectionPlacement {
        let natural = widths.map { width -> Double in
            guard width.isFinite, width > 0 else { return 0 }
            return width
        }
        let count = natural.count
        if count == 0 { return TopBarSectionPlacement(width: 0, gap: 0, slots: []) }
        let sum = natural.reduce(0, +)
        if !acceptsBar(bar) {
            if count == 1 {
                return TopBarSectionPlacement(width: sum, gap: 0, slots: [TopBarSectionSlot(index: 0, x: 0, width: sum)])
            }
            return placement(slots: natural, gap: minimumGap, width: sum + Double(count - 1) * minimumGap)
        }
        let width = bar ?? sum
        if count == 1 {
            let slot = min(natural[0], width)
            return TopBarSectionPlacement(width: width, gap: 0, slots: [
                TopBarSectionSlot(index: 0, x: max(0.0, (width - slot) / 2), width: slot),
            ])
        }
        if sum <= width {
            let gap = (width - sum) / Double(count - 1)
            return placement(slots: natural, gap: gap, width: width)
        }
        let scale = width / max(sum, 1)
        return placement(slots: natural.map { $0 * scale }, gap: 0, width: width)
    }

    private static func placement(slots: [Double], gap: Double, width: Double) -> TopBarSectionPlacement {
        var placed: [TopBarSectionSlot] = []
        var cursor = 0.0
        for (index, slot) in slots.enumerated() {
            let x = index == slots.count - 1 ? max(0.0, width - slot) : cursor
            placed.append(TopBarSectionSlot(index: index, x: x, width: slot))
            cursor += slot + gap
        }
        return TopBarSectionPlacement(width: width, gap: gap, slots: placed)
    }

    private static func leadingMark(_ raw: String, used: inout Set<String>) -> String {
        if !raw.isEmpty, !isLookalikeLogo(raw), used.insert(raw).inserted { return raw }
        for candidate in plainMarks where !isLookalikeLogo(candidate) && used.insert(candidate).inserted {
            return candidate
        }
        used.insert("circle")
        return "circle"
    }
}

public struct TopBarSectionSlot: Equatable, Sendable {
    public var index: Int
    public var x: Double
    public var width: Double

    public init(index: Int, x: Double, width: Double) {
        self.index = index
        self.x = x
        self.width = width
    }
}

public struct TopBarSectionPlacement: Equatable, Sendable {
    public var width: Double
    public var gap: Double
    public var slots: [TopBarSectionSlot]

    public init(width: Double, gap: Double, slots: [TopBarSectionSlot]) {
        self.width = width
        self.gap = gap
        self.slots = slots
    }
}

/// One click-grow for every top-bar icon.
///
/// A click takes the mark from rest to `peak` and back to rest. The scale stays at or above 1,
/// so the icon grows. Reduce Motion keeps it at rest. The same curve is used for every symbol.
public enum TopBarClickGrow {
    /// Larger than 1. Every icon uses this same peak.
    public static let peak = 1.15
    /// Seconds from the click to the peak.
    public static let rise = 0.09
    /// Seconds from the peak back to rest.
    public static let settle = 0.18

    public static var duration: Double { rise + settle }

    /// The scale of any top-bar icon at `elapsed` seconds after the click.
    /// The symbol does not change the curve. Reduce Motion stays at rest.
    public static func scale(symbol: String, elapsed: Double, reduceMotion: Bool) -> Double {
        _ = symbol
        return scale(elapsed: elapsed, reduceMotion: reduceMotion)
    }

    /// At 0 and after `duration` the icon is at rest. Through `rise` it grows to `peak`.
    /// Through `settle` it returns to rest and never undershoots.
    public static func scale(elapsed: Double, reduceMotion: Bool) -> Double {
        guard !reduceMotion, elapsed.isFinite, elapsed >= 0 else { return 1 }
        if elapsed >= duration { return 1 }
        if elapsed <= rise {
            let t = rise > 0 ? elapsed / rise : 1
            let eased = 1 - cube(1 - t)
            return 1 + (peak - 1) * eased
        }
        let span = settle > 0 ? (elapsed - rise) / settle : 1
        let eased = 1 - cube(1 - span)
        return peak + (1 - peak) * eased
    }

    private static func cube(_ value: Double) -> Double { value * value * value }
}

/// Where the open panel's Home bar sits.
///
/// The Glance tab row is 38 pt from the top of the screen, and that is the camera housing on a
/// 38 pt notch, so the housing covers the top of the bar. The bar moves down by about 2% of that
/// screen's height, plus any part of the housing that already extends past 38 pt. A display with
/// no housing keeps the Glance row. The closed island is a different shape: it still hangs from
/// the top of the screen.
///
/// `tabRowTop`, `windowHeight`, `homeBody` and `tallBody` are the same numbers as `GlanceTopBar`.
public enum HomeBarPlacement {
    /// About 2% of the screen height.
    public static let dropFraction = 0.02
    public static let tabRowTop = 38.0
    public static let windowHeight = 470.0
    public static let homeBody = 210.0
    public static let tallBody = 332.0

    /// How far the Home bar sits below the Glance row before the current page's extras.
    /// Zero when the screen or the housing is missing, not finite, or not positive.
    /// The tallest open page, with nothing else added, still fits in the notch window.
    public static func drop(screenHeight: Double, notchHeight: Double) -> Double {
        guard screenHeight.isFinite, notchHeight.isFinite, screenHeight > 0, notchHeight > 0 else { return 0 }
        let overlap = max(0, notchHeight - tabRowTop)
        let wanted = overlap + screenHeight * dropFraction
        let room = windowHeight - tallBody
        return min(wanted, max(0, room))
    }

    /// The same drop, shortened so this page and the height already taken under the tab row
    /// still end inside the notch window. A non-finite value does not move the bar.
    public static func fitted(drop wanted: Double, home: Bool, occupied: Double) -> Double {
        guard wanted.isFinite, occupied.isFinite else { return 0 }
        let body = home ? homeBody : tallBody
        let room = windowHeight - body - max(0, occupied)
        return min(max(0, wanted), max(0, room))
    }

    /// Top of the Home bar, in points from the top of the screen, when nothing else is added under it.
    public static func top(screenHeight: Double, notchHeight: Double) -> Double {
        tabRowTop + drop(screenHeight: screenHeight, notchHeight: notchHeight)
    }
}

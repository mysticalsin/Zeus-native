import Foundation

/// One attached display, in global points. The origin is the bottom-left corner.
public struct MarkScreen: Equatable, Sendable, Identifiable {
    public var id: String
    public var frame: CGRect

    public init(id: String, frame: CGRect) {
        self.id = id
        self.frame = frame
    }
}

/// A numbered mark in global points.
public struct MarkPin: Equatable, Sendable {
    public var number: Int
    public var title: String
    public var point: CGPoint

    public init(number: Int, title: String, point: CGPoint) {
        self.number = number
        self.title = title
        self.point = point
    }
}

/// Where one mark sits after the screens are read, in that screen's own view coordinates.
public struct PlacedScreenMark: Equatable, Sendable {
    public var number: Int
    public var title: String
    public var screenID: String
    public var local: CGPoint
    public var accessibilityLabel: String
}

/// Places marks on the screens a provider returns. A mark whose screen is gone is not placed.
public struct MarkLayout {
    public var screens: () -> [MarkScreen]

    public init(screens: @escaping () -> [MarkScreen]) {
        self.screens = screens
    }

    public func place(_ marks: [MarkPin]) -> [PlacedScreenMark] {
        let current = screens()
        return marks.compactMap { mark in
            guard let screen = current.first(where: { Self.owns(mark.point, on: $0, among: current) }) else { return nil }
            return PlacedScreenMark(number: mark.number, title: mark.title, screenID: screen.id,
                              local: Self.local(mark.point, on: screen),
                              accessibilityLabel: Self.accessibilityLabel(number: mark.number, title: mark.title))
        }
    }

    /// "Mark 1, Save". A title that is only spaces is omitted, so the label is not "Mark 1, ".
    /// The point and the screen id are not spoken.
    static func accessibilityLabel(number: Int, title: String) -> String {
        let spoken = spokenTitle(title)
        if spoken.isEmpty { return "Mark \(number)" }
        return "Mark \(number), \(spoken)"
    }

    /// Leading and trailing blank scalars go. A run of them inside the title becomes one space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    static func spokenTitle(_ raw: String) -> String {
        let scalars = MarkPlaceReadout.trimmedNote(raw).unicodeScalars
        var result = ""
        var pendingSpace = false
        for scalar in scalars {
            if MarkPlaceReadout.blankScalars.contains(scalar) {
                pendingSpace = !result.isEmpty
                continue
            }
            if pendingSpace { result.append(" ") }
            pendingSpace = false
            result.unicodeScalars.append(scalar)
        }
        return result
    }

    /// Includes the far edges `CGRect.contains` leaves out. A shared edge stays with the screen
    /// whose minimum edge it is, so it is not drawn twice.
    static func owns(_ point: CGPoint, on screen: MarkScreen, among screens: [MarkScreen]) -> Bool {
        let frame = screen.frame
        guard point.x >= frame.minX, point.x <= frame.maxX, point.y >= frame.minY, point.y <= frame.maxY else { return false }
        let onFarEdge = point.x == frame.maxX || point.y == frame.maxY
        guard onFarEdge else { return true }
        return !screens.contains { other in other.id != screen.id && other.frame.contains(point) }
    }

    /// Flip into one screen. The screen's own height is the top, not a shared window.
    public static func local(_ point: CGPoint, on screen: MarkScreen) -> CGPoint {
        CGPoint(x: point.x - screen.frame.minX,
                y: screen.frame.height - (point.y - screen.frame.minY))
    }

    /// Words for where one mark sits. The point, the title, and the screen id are not spoken.
    /// A mark with no owning screen stays quiet. A note is trimmed by `MarkPlaceReadout`.
    public func placeReadout(_ mark: MarkPin, note: String = "") -> String {
        let current = screens()
        guard let screen = current.first(where: { Self.owns(mark.point, on: $0, among: current) }) else {
            return MarkPlaceReadout.title(kind: nil, note: note)
        }
        return MarkPlaceReadout.title(kind: Self.placeKind(mark.point, on: screen, among: current), note: note)
    }

    /// `shared` when this screen's minimum edge is another screen's far edge.
    /// `far` when the point is on this screen's far edge and no other screen contains it.
    /// Otherwise `set`.
    static func placeKind(_ point: CGPoint, on screen: MarkScreen, among screens: [MarkScreen]) -> MarkPlaceReadout.Kind {
        let frame = screen.frame
        let onMinimum = point.x == frame.minX || point.y == frame.minY
        if onMinimum && screens.contains(where: { other in
            other.id != screen.id && (point.x == other.frame.maxX || point.y == other.frame.maxY)
        }) {
            return .shared
        }
        if point.x == frame.maxX || point.y == frame.maxY {
            return .far
        }
        return .set
    }
}

/// Words for a mark after the screens are read.
///
/// A mark with no owning screen stays quiet. An interior mark speaks `Set`,
/// a mark on an unshared far edge speaks `Far`, and a mark on the shared
/// minimum edge speaks `Shared`. The point, the title, and the screen id
/// are not spoken. A note is trimmed to space, tab, newline, carriage return,
/// and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum MarkPlaceReadout {
    public enum Kind: Equatable, Sendable {
        case set
        case far
        case shared
    }

    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    /// Empty when no screen owns the mark. Otherwise the place, then the trimmed note when it is not empty.
    public static func title(kind: Kind?, note: String) -> String {
        guard let kind else { return "" }
        let head: String
        switch kind {
        case .set:
            head = "Set"
        case .far:
            head = "Far"
        case .shared:
            head = "Shared"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

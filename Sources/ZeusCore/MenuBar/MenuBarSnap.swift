import Foundation

/// Right-click snap for the existing Zeus menu-bar icon.
///
/// The caller supplies each display and the front window. This type does not read a screen, a window
/// server, a microphone, or a stored setting, and it never asks for a second status item.
public enum MenuBarSnap {
    /// Missing means the snap actions stay on.
    public static let storageKey = "snap.menuBar"
    /// Missing means the preset keeps the name Center.
    public static let presetNameKey = "snap.menuBar.preset"
    public static let toggleTitle = "Window snap"
    /// Characters in the preset's menu row, including the ellipsis when the name is longer.
    public static let rowLimit = 64
    /// The named preset. Its box is the middle half of the visible frame.
    public static let preset = MenuBarSnapPreset.center
    /// The actions are drawn on the Zeus icon that already exists.
    public static let usesExistingStatusItem = true

    public enum Click: Equatable, Sendable {
        case left
        case right
    }

    public enum ClickEffect: Equatable, Sendable {
        case openZeusPanel
        case showMenu
    }

    /// Left click stays the Zeus panel. Right click is the menu that lists the snap actions.
    public static func effect(of click: Click) -> ClickEffect {
        switch click {
        case .left: return .openZeusPanel
        case .right: return .showMenu
        }
    }

    /// A QA startup denies this service, so the menu section never starts.
    public static func starts(in policy: StartupPolicy) -> Bool {
        policy.allows(.menuBarSnap)
    }

    /// A missing or blank stored name stays Center. The box stays the middle half either way.
    /// A zero-width space is a name: it is not treated as blank.
    public static func preset(named stored: String?) -> MenuBarSnapPreset {
        let name = MenuBarSnapText.usable(stored ?? "") ?? MenuBarSnapPreset.center.name
        return MenuBarSnapPreset(
            name: name,
            x: MenuBarSnapPreset.center.x,
            y: MenuBarSnapPreset.center.y,
            width: MenuBarSnapPreset.center.width,
            height: MenuBarSnapPreset.center.height
        )
    }
}

public struct MenuBarSnapPreset: Equatable, Sendable {
    public var name: String
    /// Fractions of the visible frame. The origin is the top left, and each edge stays inside 0...1.
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(name: String, x: Double, y: Double, width: Double, height: Double) {
        self.name = name
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public static let center = MenuBarSnapPreset(name: "Center", x: 0.25, y: 0.25, width: 0.5, height: 0.5)
}

public struct MenuBarSnapChoice: Equatable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) { self.enabled = enabled }

    public static let on = Self(enabled: true)
    public static let off = Self(enabled: false)

    /// A missing stored choice stays off until turned on.
    public static func resolved(stored: Bool?) -> Self {
        Self(enabled: stored ?? false)
    }
}

public enum MenuBarSnapPlace: String, CaseIterable, Sendable, Identifiable {
    case left
    case right
    case top
    case preset

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        case .top: "Top"
        case .preset: MenuBarSnapPreset.center.name
        }
    }

    func label(name: String) -> String {
        switch self {
        case .left: "Snap the front window left"
        case .right: "Snap the front window right"
        case .top: "Snap the front window to the top"
        case .preset: "Snap the front window to \(name)"
        }
    }
}

/// A rectangle in the window manager's space: origin at the top left, y growing downward.
public struct MenuBarSnapRect: Equatable, Sendable {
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

    public var isUsable: Bool {
        x.isFinite && y.isFinite && width.isFinite && height.isFinite && width > 0 && height > 0
    }
}

public struct MenuBarSnapDisplay: Equatable, Sendable, Identifiable {
    public var id: String
    public var visible: MenuBarSnapRect

    public init(id: String, visible: MenuBarSnapRect) {
        self.id = id
        self.visible = visible
    }
}

/// Where a snap lands. Pure: the frames are the caller's, and nothing is read from a display.
public enum MenuBarSnapFrames {
    /// The display whose visible frame overlaps `window` the most. An equal overlap stays with the earlier
    /// display. Nil when the window is unusable or overlaps none.
    public static func display(holding window: MenuBarSnapRect, among displays: [MenuBarSnapDisplay]) -> MenuBarSnapDisplay? {
        guard window.isUsable else { return nil }
        var best: (display: MenuBarSnapDisplay, area: Double)?
        for display in displays {
            guard display.visible.isUsable else { continue }
            let area = overlap(window, display.visible)
            guard area > 0 else { continue }
            if let current = best, area <= current.area { continue }
            best = (display, area)
        }
        return best?.display
    }

    /// The frame for `place` on one visible display. Left and right split the width, top takes the upper half,
    /// and the preset takes its own box. Nil when the display or the box cannot be drawn.
    public static func frame(_ place: MenuBarSnapPlace, on visible: MenuBarSnapRect, preset: MenuBarSnapPreset) -> MenuBarSnapRect? {
        switch place {
        case .left:
            return unitFrame(on: visible, x: 0, y: 0, width: 0.5, height: 1)
        case .right:
            return unitFrame(on: visible, x: 0.5, y: 0, width: 0.5, height: 1)
        case .top:
            return unitFrame(on: visible, x: 0, y: 0, width: 1, height: 0.5)
        case .preset:
            return unitFrame(on: visible, x: preset.x, y: preset.y, width: preset.width, height: preset.height)
        }
    }

    private static func unitFrame(on visible: MenuBarSnapRect, x: Double, y: Double, width: Double, height: Double) -> MenuBarSnapRect? {
        guard visible.isUsable, x.isFinite, y.isFinite, width.isFinite, height.isFinite else { return nil }
        guard x >= 0, y >= 0, width > 0, height > 0, x + width <= 1 + 1e-9, y + height <= 1 + 1e-9 else { return nil }
        let left = roundHalfUp(visible.x + x * visible.width)
        let right = roundHalfUp(visible.x + (x + width) * visible.width)
        let top = roundHalfUp(visible.y + y * visible.height)
        let bottom = roundHalfUp(visible.y + (y + height) * visible.height)
        let frame = MenuBarSnapRect(x: left, y: top, width: right - left, height: bottom - top)
        return frame.isUsable ? frame : nil
    }

    private static func overlap(_ a: MenuBarSnapRect, _ b: MenuBarSnapRect) -> Double {
        let width = min(a.x + a.width, b.x + b.width) - max(a.x, b.x)
        let height = min(a.y + a.height, b.y + b.height) - max(a.y, b.y)
        guard width > 0, height > 0 else { return 0 }
        return width * height
    }

    /// Rounds halves up, including on a display whose origin is negative, so a one-point move never changes the rounding.
    private static func roundHalfUp(_ value: Double) -> Double { (value + 0.5).rounded(.down) }
}

/// The right-click section: the snap actions, then the switch. Off hides the actions and keeps the switch.
public struct MenuBarSnapMenu: Equatable, Sendable {
    public struct Item: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var place: MenuBarSnapPlace?
        public var enabled: Bool
        public var checked: Bool
        public var accessibilityLabel: String

        public init(id: String, title: String, place: MenuBarSnapPlace?, enabled: Bool, checked: Bool, accessibilityLabel: String) {
            self.id = id
            self.title = title
            self.place = place
            self.enabled = enabled
            self.checked = checked
            self.accessibilityLabel = accessibilityLabel
        }
    }

    public var actions: [Item]
    public var toggle: Item

    public init(actions: [Item], toggle: Item) {
        self.actions = actions
        self.toggle = toggle
    }

    public static func make(enabled: Bool, preset: MenuBarSnapPreset) -> Self {
        let name = MenuBarSnapText.usable(preset.name) ?? MenuBarSnapPreset.center.name
        let actions = enabled ? MenuBarSnapPlace.allCases.map { place in
            Item(
                id: place.rawValue,
                title: place == .preset ? MenuBarSnapText.short(name, limit: MenuBarSnap.rowLimit) : place.title,
                place: place,
                enabled: true,
                checked: false,
                accessibilityLabel: place.label(name: name)
            )
        } : []
        let toggle = Item(
            id: "toggle",
            title: MenuBarSnap.toggleTitle,
            place: nil,
            enabled: true,
            checked: enabled,
            accessibilityLabel: "Window snap on the Zeus icon"
        )
        return Self(actions: actions, toggle: toggle)
    }
}

/// Blank trimming for a preset name. A zero-width space is kept.
/// `CharacterSet.whitespaces` on Linux treats U+200B as blank, so it is not used here.
enum MenuBarSnapText {
    static let blankScalars: Set<Unicode.Scalar> = [" ", "\t", "\n", "\r", "\u{00A0}"]

    static func trimmed(_ raw: String) -> String {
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

    static func oneLine(_ raw: String) -> String {
        trimmed(raw.split(whereSeparator: \.isNewline).joined(separator: " "))
    }

    static func usable(_ raw: String) -> String? {
        let line = oneLine(raw)
        return line.isEmpty ? nil : line
    }

    static func short(_ raw: String, limit: Int) -> String {
        guard limit > 1, raw.count > limit else { return raw }
        return String(raw.prefix(limit - 1)) + "\u{2026}"
    }
}

import Foundation

/// Display brightness beside the existing Zeus menu-bar icon.
///
/// The caller supplies a percent. This type formats that percent. It does not read a display,
/// change a display, or ask for a second status item. A missing percent, or one outside 0...100,
/// stays off the icon.
public enum MenuBarBrightness {
    /// Missing means the readout stays on.
    public static let storageKey = "brightness.menuBar"
    public static let iconLabel = "ZEUS"
    public static let showTitle = "Show brightness"
    /// How often a Mac may read the current percent. One second, the idle brightness poll.
    public static let refreshInterval: TimeInterval = 1
    /// The readout is drawn on the Zeus icon that already exists.
    public static let usesExistingStatusItem = true
    /// Formatting a percent never writes a new brightness.
    public static let changesDisplay = false

    public enum Click: Equatable, Sendable {
        case left
        case right
    }

    public enum ClickEffect: Equatable, Sendable {
        case openZeusPanel
        case showMenu
    }

    /// Left click stays the Zeus panel. Right click is the menu that can hide the percent.
    public static func effect(of click: Click) -> ClickEffect {
        switch click {
        case .left: return .openZeusPanel
        case .right: return .showMenu
        }
    }

    /// A whole percent from 0 through 100, written as `60%`. Anything else is unreadable.
    public static func format(percent: Int) -> String? {
        guard (0...100).contains(percent) else { return nil }
        return "\(percent)%"
    }

    /// A QA startup denies this service, so the watch never starts.
    public static func starts(in policy: StartupPolicy) -> Bool {
        policy.allows(.menuBarBrightness)
    }
}

public struct MenuBarBrightnessChoice: Equatable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) { self.enabled = enabled }

    public static let on = Self(enabled: true)
    public static let off = Self(enabled: false)

    /// A missing stored choice stays off until turned on.
    public static func resolved(stored: Bool?) -> Self {
        Self(enabled: stored ?? false)
    }
}

public struct MenuBarBrightnessReadout: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var enabled: Bool
        /// The stored switch. The level row is only the formatted percent.
        public var isSwitch: Bool
        public var on: Bool
        public var accessibilityLabel: String

        public init(id: String, title: String, enabled: Bool, isSwitch: Bool, on: Bool, accessibilityLabel: String) {
            self.id = id
            self.title = title
            self.enabled = enabled
            self.isSwitch = isSwitch
            self.on = on
            self.accessibilityLabel = accessibilityLabel
        }
    }

    public var title: String
    public var accessibilityLabel: String
    public var iconOnly: Bool
    public var rows: [Row]

    public init(title: String, accessibilityLabel: String, iconOnly: Bool, rows: [Row]) {
        self.title = title
        self.accessibilityLabel = accessibilityLabel
        self.iconOnly = iconOnly
        self.rows = rows
    }

    /// The icon title is the supplied percent. Off, missing, and out of range stay quiet.
    /// The level row repeats that percent and does not change the display. The switch can hide it.
    public static func make(percent: Int?, enabled: Bool) -> Self {
        let toggle = Row(
            id: "show",
            title: MenuBarBrightness.showTitle,
            enabled: true,
            isSwitch: true,
            on: enabled,
            accessibilityLabel: "\(MenuBarBrightness.showTitle) on the Zeus icon"
        )
        guard enabled, let percent, let title = MenuBarBrightness.format(percent: percent) else {
            return Self(title: "", accessibilityLabel: MenuBarBrightness.iconLabel, iconOnly: true, rows: [toggle])
        }
        let level = Row(
            id: "level",
            title: title,
            enabled: false,
            isSwitch: false,
            on: false,
            accessibilityLabel: "Brightness, \(percent) percent"
        )
        return Self(
            title: title,
            accessibilityLabel: "\(MenuBarBrightness.iconLabel), brightness \(percent) percent",
            iconOnly: false,
            rows: [level, toggle]
        )
    }
}

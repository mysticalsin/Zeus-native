import Foundation

/// True Tone beside the existing Zeus menu-bar icon.
///
/// The caller supplies an on, off, or unreadable state. This type formats that state.
/// It does not read a display, change True Tone, or ask for a second status item.
/// Off and unreadable stay off the icon.
public enum MenuBarTrueTone {
    /// Missing means the readout stays on.
    public static let storageKey = "trueTone.menuBar"
    public static let iconLabel = "ZEUS"
    public static let showTitle = "Show True Tone"
    /// The short title drawn when the supplied state is on.
    public static let onTitle = "True Tone"
    /// How often a Mac may read the current switch. One second, and the read never writes it.
    public static let refreshInterval: TimeInterval = 1
    /// The readout is drawn on the Zeus icon that already exists.
    public static let usesExistingStatusItem = true
    /// Formatting a state never writes the True Tone switch.
    public static let changesTrueTone = false

    public enum Click: Equatable, Sendable {
        case left
        case right
    }

    public enum ClickEffect: Equatable, Sendable {
        case openZeusPanel
        case showMenu
    }

    /// Left click stays the Zeus panel. Right click is the menu that can hide the readout.
    public static func effect(of click: Click) -> ClickEffect {
        switch click {
        case .left: return .openZeusPanel
        case .right: return .showMenu
        }
    }

    /// "True Tone" when the supplied state is on. Off and unreadable stay quiet.
    public static func format(reading: MenuBarTrueToneReading) -> String? {
        switch reading {
        case .on: return onTitle
        case .off, .unreadable: return nil
        }
    }

    /// A QA startup denies this service, so the watch never starts.
    public static func starts(in policy: StartupPolicy) -> Bool {
        policy.allows(.menuBarTrueTone)
    }
}

/// A True Tone switch someone else already read. This value does not change the display.
public enum MenuBarTrueToneReading: Equatable, Sendable {
    case on
    case off
    case unreadable
}

public struct MenuBarTrueToneChoice: Equatable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) { self.enabled = enabled }

    public static let on = Self(enabled: true)
    public static let off = Self(enabled: false)

    /// A missing stored choice stays off until turned on.
    public static func resolved(stored: Bool?) -> Self {
        Self(enabled: stored ?? false)
    }
}

public struct MenuBarTrueToneReadout: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var enabled: Bool
        /// The stored switch. The state row only repeats the formatted title.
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

    /// The icon title is "True Tone" when the supplied state is on and the readout is shown.
    /// Off, unreadable, and a hidden readout stay quiet. The state row does not change True Tone.
    /// The switch can hide the title.
    public static func make(reading: MenuBarTrueToneReading, enabled: Bool) -> Self {
        let toggle = Row(
            id: "show",
            title: MenuBarTrueTone.showTitle,
            enabled: true,
            isSwitch: true,
            on: enabled,
            accessibilityLabel: "\(MenuBarTrueTone.showTitle) on the Zeus icon"
        )
        guard enabled, let title = MenuBarTrueTone.format(reading: reading) else {
            return Self(title: "", accessibilityLabel: MenuBarTrueTone.iconLabel, iconOnly: true, rows: [toggle])
        }
        let state = Row(
            id: "state",
            title: title,
            enabled: false,
            isSwitch: false,
            on: false,
            accessibilityLabel: "\(title) is on"
        )
        return Self(
            title: title,
            accessibilityLabel: "\(MenuBarTrueTone.iconLabel), \(title)",
            iconOnly: false,
            rows: [state, toggle]
        )
    }
}

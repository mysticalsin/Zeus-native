import Foundation

/// A short Focus readout for the existing Zeus menu-bar icon.
///
/// The caller supplies the Focus state. This type does not open a store, does not
/// ask for a permission, and does not turn Focus on or off. A missing stored choice
/// stays on. The icon stays quiet while Focus is off, unknown, or the readout is hidden.
public enum MenuBarFocus {
    /// Missing means the readout stays on.
    public static let storageKey = "focus.menuBar"
    public static let iconLabel = "ZEUS"
    public static let onLabel = "Focus on"
    public static let showFocusTitle = "Show Focus"
    public static let titleSeparator = " \u{00B7} "
    /// Characters of a mode name on the icon, including the ellipsis when the name is longer.
    public static let nameLimit = 18
    /// How often a live Mac refreshes the item. Off the display link.
    public static let refreshInterval: TimeInterval = 2
    /// The readout is drawn on the Zeus icon that already exists.
    public static let usesExistingStatusItem = true
    /// This feature never adds a status item of its own.
    public static let createsAnotherStatusItem = false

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

    /// A QA startup denies this service, so the read never starts.
    public static func starts(in policy: StartupPolicy) -> Bool {
        policy.allows(.menuBarFocus)
    }

    public static func readout(state: MenuBarFocusState, enabled: Bool) -> MenuBarFocusReadout {
        guard enabled else {
            return MenuBarFocusReadout(title: "", accessibilityLabel: iconLabel, iconOnly: true, rows: [])
        }
        switch state {
        case .unknown:
            return quiet(title: "Focus unavailable")
        case .off:
            return quiet(title: "Focus off")
        case .on(let name):
            guard let name, let cleaned = cleaned(name) else {
                return shown(icon: onLabel, spoken: onLabel)
            }
            let icon = [onLabel, iconName(cleaned)].joined(separator: titleSeparator)
            let spoken = "\(onLabel), \(cleaned)"
            return shown(icon: icon, spoken: spoken)
        }
    }

    private static func quiet(title: String) -> MenuBarFocusReadout {
        MenuBarFocusReadout(
            title: "",
            accessibilityLabel: iconLabel,
            iconOnly: true,
            rows: [MenuBarFocusReadout.Row(id: "focus", title: title, enabled: false, accessibilityLabel: title)]
        )
    }

    private static func shown(icon: String, spoken: String) -> MenuBarFocusReadout {
        MenuBarFocusReadout(
            title: icon,
            accessibilityLabel: "\(iconLabel), \(spoken)",
            iconOnly: false,
            rows: [MenuBarFocusReadout.Row(id: "focus", title: spoken, enabled: false, accessibilityLabel: spoken)]
        )
    }

    /// Spaces fold, controls drop, and an empty result is no name. The row keeps at most 64 clusters.
    private static func cleaned(_ raw: String) -> String? {
        let scalars = raw.unicodeScalars.compactMap { scalar -> Unicode.Scalar? in
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { return Unicode.Scalar(0x20) }
            if CharacterSet.controlCharacters.contains(scalar) { return nil }
            return scalar
        }
        let words = String(String.UnicodeScalarView(scalars)).split(whereSeparator: \.isWhitespace).map(String.init)
        let joined = words.joined(separator: " ")
        guard !joined.isEmpty else { return nil }
        guard joined.count <= 64 else { return String(joined.prefix(63)) + "\u{2026}" }
        return joined
    }

    private static func iconName(_ name: String) -> String {
        guard name.count > nameLimit else { return name }
        return String(name.prefix(nameLimit - 1)) + "\u{2026}"
    }
}

public struct MenuBarFocusChoice: Equatable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) { self.enabled = enabled }

    public static let on = Self(enabled: true)
    public static let off = Self(enabled: false)

    /// A missing stored choice stays off until turned on.
    public static func resolved(stored: Bool?) -> Self {
        Self(enabled: stored ?? false)
    }
}

/// One supplied Focus state. `unknown` is not off, and neither one is drawn on the icon.
public enum MenuBarFocusState: Equatable, Sendable {
    case unknown
    case off
    case on(name: String?)
}

/// The title beside the Zeus icon, and the row a menu can show. An empty title leaves the icon alone.
public struct MenuBarFocusReadout: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var enabled: Bool
        public var accessibilityLabel: String

        public init(id: String, title: String, enabled: Bool, accessibilityLabel: String) {
            self.id = id
            self.title = title
            self.enabled = enabled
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
}

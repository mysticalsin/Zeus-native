import Foundation

/// Night Shift readout for the existing Zeus menu-bar icon.
///
/// The caller supplies whether Night Shift is on. This type does not read a display,
/// a screen, a microphone, or a stored setting, and it never changes Night Shift.
/// It never asks for a second status item.
public enum MenuBarNightShift {
    /// Missing means the readout stays on.
    public static let storageKey = "nightShift.menuBar"
    public static let iconLabel = "ZEUS"
    public static let readoutTitle = "Night Shift"
    public static let showTitle = "Show Night Shift"
    /// How often a live icon asks again. The supplied state is still the only input.
    public static let refreshInterval: TimeInterval = 5
    /// The readout is drawn on the Zeus icon that already exists.
    public static let usesExistingStatusItem = true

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

    /// A QA startup denies this service, so the readout never starts.
    public static func starts(in policy: StartupPolicy) -> Bool {
        policy.allows(.menuBarNightShift)
    }
}

/// Whether Night Shift is on, as supplied. `.unreadable` means the caller could not tell.
public enum MenuBarNightShiftState: Equatable, Sendable {
    case on
    case off
    case unreadable
}

public struct MenuBarNightShiftChoice: Equatable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) { self.enabled = enabled }

    public static let on = Self(enabled: true)
    public static let off = Self(enabled: false)

    /// A missing stored choice stays off until turned on.
    public static func resolved(stored: Bool?) -> Self {
        Self(enabled: stored ?? false)
    }
}

/// The short title beside the Zeus icon. Formatting only: the state is supplied.
public struct MenuBarNightShiftReadout: Equatable, Sendable {
    public var title: String
    public var accessibilityLabel: String
    public var iconOnly: Bool

    public init(title: String, accessibilityLabel: String, iconOnly: Bool) {
        self.title = title
        self.accessibilityLabel = accessibilityLabel
        self.iconOnly = iconOnly
    }

    /// "Night Shift" only when the readout is shown and the supplied state is on.
    /// Off, unreadable, and a hidden readout stay quiet.
    public static func make(state: MenuBarNightShiftState, enabled: Bool) -> Self {
        guard enabled, state == .on else {
            return Self(title: "", accessibilityLabel: MenuBarNightShift.iconLabel, iconOnly: true)
        }
        return Self(
            title: MenuBarNightShift.readoutTitle,
            accessibilityLabel: "\(MenuBarNightShift.iconLabel), \(MenuBarNightShift.readoutTitle)",
            iconOnly: false
        )
    }
}

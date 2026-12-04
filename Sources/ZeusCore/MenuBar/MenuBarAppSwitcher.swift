import Foundation

/// Front app readout and the right-click list for the existing Zeus menu-bar icon.
///
/// The caller supplies each app. This type does not read a workspace, a screen, a microphone,
/// or a stored setting, and it never asks for a second status item.
public enum MenuBarAppSwitcher {
    /// Missing means the readout stays on.
    public static let storageKey = "appSwitcher.menuBar"
    public static let iconLabel = "ZEUS"
    public static let showFrontAppTitle = "Show front app"
    public static let noVisibleAppsTitle = "No visible apps"
    /// Characters in the icon title, including the ellipsis when the name is longer.
    public static let titleLimit = 18
    /// Characters in a menu row, including the ellipsis when the name is longer.
    public static let rowLimit = 64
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

    /// Left click stays the Zeus panel. Right click is the menu that lists visible apps.
    public static func effect(of click: Click) -> ClickEffect {
        switch click {
        case .left: return .openZeusPanel
        case .right: return .showMenu
        }
    }

    /// A QA startup denies this service, so the watch never starts.
    public static func starts(in policy: StartupPolicy) -> Bool {
        policy.allows(.menuBarAppSwitcher)
    }
}

public struct MenuBarAppSwitcherChoice: Equatable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) { self.enabled = enabled }

    public static let on = Self(enabled: true)
    public static let off = Self(enabled: false)

    /// A missing stored choice stays off until turned on.
    public static func resolved(stored: Bool?) -> Self {
        Self(enabled: stored ?? false)
    }
}

/// One running app, as the Mac saw it. `id` is the value a later choice brings forward.
public struct MenuBarAppRecord: Equatable, Sendable {
    public var id: String
    public var name: String
    public var visible: Bool
    public var front: Bool

    public init(id: String, name: String, visible: Bool, front: Bool) {
        self.id = id
        self.name = name
        self.visible = visible
        self.front = front
    }
}

public enum MenuBarAppSwitcherIdentity {
    /// A bundle identifier wins. An empty one falls back to the process id, and a bundle id that
    /// looks like `pid:` stays a bundle id so the two cannot collide.
    public static func id(bundleIdentifier: String?, processIdentifier: Int32) -> String {
        if let bundleIdentifier, !bundleIdentifier.isEmpty {
            return "bundle:\(bundleIdentifier)"
        }
        return "pid:\(processIdentifier)"
    }
}

public struct MenuBarAppSwitcherReadout: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        /// The id to bring forward. Nil when the row is only an explanation.
        public var bringForward: String?
        public var enabled: Bool
        public var front: Bool
        public var accessibilityLabel: String

        public init(id: String, title: String, bringForward: String?, enabled: Bool, front: Bool, accessibilityLabel: String) {
            self.id = id
            self.title = title
            self.bringForward = bringForward
            self.enabled = enabled
            self.front = front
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

    /// The icon title is the front app, shortened. No front app, or the readout turned off, stays quiet.
    /// The rows are the visible apps, front first, then by name. A hidden app is not a row.
    public static func make(apps: [MenuBarAppRecord], enabled: Bool) -> Self {
        guard enabled else {
            return Self(title: "", accessibilityLabel: MenuBarAppSwitcher.iconLabel, iconOnly: true, rows: [])
        }
        let kept = Self.kept(apps)
        let front = kept.first { $0.front }
        let title = front.map { MenuBarAppSwitcherText.short($0.name, limit: MenuBarAppSwitcher.titleLimit) } ?? ""
        let visible = kept.filter(\.visible).sorted(by: Self.listOrder)
        let rows = visible.isEmpty ? [noneRow] : visible.map(Self.row)
        let quiet = title.isEmpty
        let label = quiet
            ? MenuBarAppSwitcher.iconLabel
            : "\(MenuBarAppSwitcher.iconLabel), front app, \(front?.name ?? title)"
        return Self(title: title, accessibilityLabel: label, iconOnly: quiet, rows: rows)
    }

    private struct Kept {
        var id: String
        var name: String
        var visible: Bool
        var front: Bool
    }

    /// First usable name wins. Visible if any copy is. Only the earliest front app stays front.
    private static func kept(_ apps: [MenuBarAppRecord]) -> [Kept] {
        var byID: [String: Kept] = [:]
        var order: [String] = []
        for app in apps {
            guard !app.id.isEmpty, let name = MenuBarAppSwitcherText.usable(app.name) else { continue }
            if var existing = byID[app.id] {
                existing.visible = existing.visible || app.visible
                existing.front = existing.front || app.front
                byID[app.id] = existing
            } else {
                order.append(app.id)
                byID[app.id] = Kept(id: app.id, name: name, visible: app.visible, front: app.front)
            }
        }
        var frontSeen = false
        return order.compactMap { id in
            guard var item = byID[id] else { return nil }
            if item.front && !frontSeen {
                frontSeen = true
            } else {
                item.front = false
            }
            return item
        }
    }

    private static func listOrder(_ lhs: Kept, _ rhs: Kept) -> Bool {
        if lhs.front != rhs.front { return lhs.front }
        let name = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        if name != .orderedSame { return name == .orderedAscending }
        return lhs.id < rhs.id
    }

    private static func row(_ item: Kept) -> Row {
        Row(
            id: item.id,
            title: MenuBarAppSwitcherText.short(item.name, limit: MenuBarAppSwitcher.rowLimit),
            bringForward: item.id,
            enabled: true,
            front: item.front,
            accessibilityLabel: item.front ? "\(item.name), front" : "Bring \(item.name) forward"
        )
    }

    private static let noneRow = Row(
        id: "none",
        title: MenuBarAppSwitcher.noVisibleAppsTitle,
        bringForward: nil,
        enabled: false,
        front: false,
        accessibilityLabel: MenuBarAppSwitcher.noVisibleAppsTitle
    )
}

/// Blank trimming for a menu-bar app name. A zero-width space is kept.
/// `CharacterSet.whitespaces` on Linux treats U+200B as blank, so it is not used here.
enum MenuBarAppSwitcherText {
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

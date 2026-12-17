import Foundation

/// The nine ways Zeus can make something happen on the Mac, in the order it tries them. The lower the number,
/// the less it depends on pixels, the pointer or the focused app, and the faster and safer it is.
/// Only `hid` needs a frame: it is what the executor falls back to when no named affordance exists.
public enum AffordanceTier: Int, CaseIterable, Comparable, Sendable, Codable {
    case fileOperation = 1
    case urlScheme
    case userShortcut
    case typedAppleEvent
    case menuCommand
    case axAction
    case keyShortcut
    case postToPid
    case hid

    public static func < (lhs: AffordanceTier, rhs: AffordanceTier) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Whether resolving through this tier needs a screenshot to ground a point.
    public var needsFrame: Bool { self == .hid }
}

/// A menu item's own key equivalent, read from Accessibility (`AXMenuItemCmdChar`, `AXMenuItemCmdModifiers`,
/// `AXMenuItemCmdVirtualKey`) and stored as one canonical chord such as `shift+cmd+d`.
public struct MenuKeyShortcut: Equatable, Sendable {
    /// `nil` when the item has no key equivalent.
    public let chord: String?

    /// `modifierMask` is the Accessibility bitmask: 1 shift, 2 option, 4 control, 8 means "no command key".
    public init(char: String, modifierMask: Int, virtualKey: Int?) {
        let key: String?
        let trimmed = char.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            key = AffordanceRiskPolicy.canonicalKey(trimmed.lowercased())
        } else if let virtualKey, let named = Self.namedVirtualKeys[virtualKey] {
            key = named
        } else {
            key = nil
        }
        guard let key else { chord = nil; return }
        var parts: [String] = []
        if modifierMask & 4 != 0 { parts.append("ctrl") }
        if modifierMask & 2 != 0 { parts.append("opt") }
        if modifierMask & 1 != 0 { parts.append("shift") }
        if modifierMask & 8 == 0 { parts.append("cmd") }
        chord = (parts + [key]).joined(separator: "+")
    }

    /// Builds from a textual chord. `nil` when it does not parse.
    public init?(chord: String) {
        guard let canonical = AffordanceRiskPolicy.canonicalChord(chord) else { return nil }
        self.chord = canonical
    }

    /// Mac virtual key codes for keys whose menu equivalent has no printable character.
    private static let namedVirtualKeys: [Int: String] = [
        51: "delete", 117: "forwarddelete", 36: "return", 76: "return", 48: "tab", 49: "space", 53: "escape",
        123: "left", 124: "right", 125: "down", 126: "up", 116: "pageup", 121: "pagedown", 115: "home", 119: "end",
        122: "f1", 120: "f2", 99: "f3", 118: "f4", 96: "f5", 97: "f6", 98: "f7", 100: "f8", 101: "f9", 109: "f10",
    ]
}

/// One menu command of one app, as the indexer read it.
public struct MenuAffordance: Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    /// The whole path, ending in the title: `["File", "Save"]`.
    public let path: [String]
    public let enabled: Bool
    public let shortcut: MenuKeyShortcut?

    public init(id: String, title: String, path: [String], enabled: Bool, shortcut: MenuKeyShortcut?) {
        self.id = id
        self.title = title
        self.path = path
        self.enabled = enabled
        self.shortcut = shortcut
    }
}

/// What one walk of an app's menu bar found.
public struct MenuIndexSnapshot: Equatable, Sendable {
    public var items: [MenuAffordance]
    /// Submenus the app fills only when opened. Their items are not in `items` yet.
    public var lazySubmenus: [[String]]
    /// The walk stopped at its item budget or time limit.
    public var truncated: Bool

    public init(items: [MenuAffordance], lazySubmenus: [[String]], truncated: Bool) {
        self.items = items
        self.lazySubmenus = lazySubmenus
        self.truncated = truncated
    }
}

/// A per-app graph of everything that can be invoked by name. Built from a menu snapshot plus what the user
/// has installed (Shortcuts) and what Zeus has vetted for the app (typed Apple Events).
public struct AffordanceGraph: Equatable, Sendable {
    public let bundleID: String
    public let version: String
    public let menuItems: [MenuAffordance]
    public let lazySubmenus: [[String]]
    public let userShortcutNames: [String]
    public let urlSchemes: Set<String>
    /// Web addresses that are links on the current screen, read from the Accessibility tree (never from the
    /// model). Only an address that is exactly one of these may skip review as a "screen link".
    public let screenLinks: Set<String>

    public init(
        bundleID: String, version: String, menuItems: [MenuAffordance], lazySubmenus: [[String]],
        userShortcutNames: [String], urlSchemes: Set<String>, screenLinks: Set<String> = []
    ) {
        self.bundleID = bundleID
        self.version = version
        self.menuItems = menuItems
        self.lazySubmenus = lazySubmenus
        self.userShortcutNames = userShortcutNames
        self.urlSchemes = urlSchemes
        self.screenLinks = screenLinks
    }

    public init(
        bundleID: String, version: String, snapshot: MenuIndexSnapshot, userShortcutNames: [String], urlSchemes: Set<String> = [],
        screenLinks: Set<String> = []
    ) {
        self.init(
            bundleID: bundleID, version: version, menuItems: snapshot.items, lazySubmenus: snapshot.lazySubmenus,
            userShortcutNames: userShortcutNames, urlSchemes: urlSchemes, screenLinks: screenLinks
        )
    }

    /// The typed Apple Event verbs Zeus has vetted for this app.
    public var appleEventVerbs: [String] { AppleEventTemplates.verbs(bundleID: bundleID) }

    public func replacingBundleID(_ bundleID: String) -> AffordanceGraph {
        AffordanceGraph(
            bundleID: bundleID, version: version, menuItems: menuItems, lazySubmenus: lazySubmenus,
            userShortcutNames: userShortcutNames, urlSchemes: urlSchemes, screenLinks: screenLinks
        )
    }

    /// The item at exactly this path, compared without case or surrounding space.
    public func menuItem(path: [String]) -> MenuAffordance? {
        let wanted = path.map(Self.fold)
        return menuItems.first { $0.path.map(Self.fold) == wanted }
    }

    /// Items with this title. More than one means the title alone is ambiguous.
    public func menuItems(titled title: String) -> [MenuAffordance] {
        let wanted = Self.fold(title)
        return menuItems.filter { Self.fold($0.title) == wanted }
    }

    /// The lazy submenu that contains `path`, if the path goes through one.
    public func lazySubmenu(containing path: [String]) -> [String]? {
        let folded = path.map(Self.fold)
        return lazySubmenus.first { lazy in
            let prefix = lazy.map(Self.fold)
            return folded.count > prefix.count && Array(folded.prefix(prefix.count)) == prefix
        }
    }

    /// The user's own Shortcut with this name, spelled as the user spelled it.
    public func userShortcut(named name: String) -> String? {
        let wanted = Self.fold(name)
        return userShortcutNames.first { Self.fold($0) == wanted }
    }

    static func fold(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

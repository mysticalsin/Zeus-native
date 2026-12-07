import Foundation

/// Ordered readout slots sharing Zeus's single menu-bar status item button.
/// Deterministic ordering ensures multiple active readouts compose cleanly without flickering or clobbering.
public enum MenuBarStatusSlot: Int, CaseIterable, Hashable, Sendable {
    case sound = 0
    case focus
    case brightness
    case nightShift
    case trueTone
    case clipboard
    case appSwitcher
}

/// One controller's active contribution to the shared status item button.
public struct MenuBarStatusContribution: Equatable, Sendable {
    public var title: String
    public var accessibilityLabel: String
    public var prefersMonospacedDigits: Bool

    public init(title: String, accessibilityLabel: String, prefersMonospacedDigits: Bool = false) {
        self.title = title
        self.accessibilityLabel = accessibilityLabel
        self.prefersMonospacedDigits = prefersMonospacedDigits
    }
}

/// The composed title, label, and font hint rendered onto the shared Zeus status item button.
public struct MenuBarStatusComposed: Equatable, Sendable {
    public var iconOnly: Bool
    public var title: String
    public var accessibilityLabel: String
    public var prefersMonospacedDigits: Bool

    public init(iconOnly: Bool, title: String, accessibilityLabel: String, prefersMonospacedDigits: Bool) {
        self.iconOnly = iconOnly
        self.title = title
        self.accessibilityLabel = accessibilityLabel
        self.prefersMonospacedDigits = prefersMonospacedDigits
    }
}

/// Pure composition rules for the shared menu-bar status item.
public enum MenuBarStatusComposition {
    public static let defaultLabel = "Zeus"
    public static let separator = " · "

    public static func compose(
        _ contributions: [MenuBarStatusSlot: MenuBarStatusContribution],
        defaultLabel: String = MenuBarStatusComposition.defaultLabel
    ) -> MenuBarStatusComposed {
        var titles: [String] = []
        var labels: [String] = []
        var monospaced = false

        for slot in MenuBarStatusSlot.allCases {
            guard let contribution = contributions[slot] else { continue }
            let trimmedTitle = contribution.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedTitle.isEmpty else { continue }
            titles.append(trimmedTitle)
            let trimmedLabel = contribution.accessibilityLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            labels.append(trimmedLabel.isEmpty ? trimmedTitle : trimmedLabel)
            if contribution.prefersMonospacedDigits {
                monospaced = true
            }
        }

        if titles.isEmpty {
            return MenuBarStatusComposed(
                iconOnly: true,
                title: "",
                accessibilityLabel: defaultLabel,
                prefersMonospacedDigits: false
            )
        }

        return MenuBarStatusComposed(
            iconOnly: false,
            title: titles.joined(separator: separator),
            accessibilityLabel: labels.joined(separator: ", "),
            prefersMonospacedDigits: monospaced
        )
    }
}

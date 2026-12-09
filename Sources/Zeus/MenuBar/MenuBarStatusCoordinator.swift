import AppKit
import ZeusCore

/// Coordinates all menu-bar readout controllers sharing one `NSStatusItem` button so
/// enabling multiple readouts composes them cleanly with `" · "` instead of overwriting
/// `button.title` or collapsing `item.length` while another slot is still active.
@MainActor
final class MenuBarStatusCoordinator {
    private static let registry = NSMapTable<NSStatusItem, MenuBarStatusCoordinator>.weakToStrongObjects()

    private weak var item: NSStatusItem?
    private weak var button: NSStatusBarButton?
    private let quietImagePosition: NSControl.ImagePosition
    private let quietFont: NSFont?
    private var contributions: [MenuBarStatusSlot: MenuBarStatusContribution] = [:]

    private init(item: NSStatusItem, button: NSStatusBarButton) {
        self.item = item
        self.button = button
        self.quietImagePosition = button.imagePosition
        self.quietFont = button.font
    }

    static func coordinator(for item: NSStatusItem, button: NSStatusBarButton) -> MenuBarStatusCoordinator {
        if let existing = registry.object(forKey: item) {
            return existing
        }
        let created = MenuBarStatusCoordinator(item: item, button: button)
        registry.setObject(created, forKey: item)
        return created
    }

    func set(_ contribution: MenuBarStatusContribution?, for slot: MenuBarStatusSlot) {
        if let contribution {
            contributions[slot] = contribution
        } else {
            contributions.removeValue(forKey: slot)
        }
        apply()
    }

    private func apply() {
        guard let item, let button else { return }
        let composed = MenuBarStatusComposition.compose(contributions)
        if composed.iconOnly {
            item.length = NSStatusItem.squareLength
            button.title = ""
            button.imagePosition = quietImagePosition
            button.font = quietFont
            button.setAccessibilityLabel(composed.accessibilityLabel)
            button.toolTip = composed.accessibilityLabel
        } else {
            item.length = NSStatusItem.variableLength
            button.font = composed.prefersMonospacedDigits
                ? NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
                : NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            button.title = composed.title
            button.imagePosition = .imageLeading
            button.setAccessibilityLabel(composed.accessibilityLabel)
            button.toolTip = composed.accessibilityLabel
        }
    }
}

/// Live bridge between Settings > Appearance > Menu Bar Toolkit and AppDelegate's running menu bar controllers.
@MainActor
enum MenuBarToolkitBridge {
    static var setMeter: (MenuBarMeter, Bool) -> Void = { _, _ in }
    static var setShowFans: (Bool) -> Void = { _ in }
    static var setShowNetwork: (Bool) -> Void = { _ in }
    static var setShowBars: (Bool) -> Void = { _ in }
    static var setShowTemp: (Bool) -> Void = { _ in }
    static var setShowGPU: (Bool) -> Void = { _ in }
    static var setSound: (MenuBarSoundLane, Bool) -> Void = { _, _ in }
    static var setFocus: (Bool) -> Void = { _ in }
    static var setBrightness: (Bool) -> Void = { _ in }
    static var setNightShift: (Bool) -> Void = { _ in }
    static var setTrueTone: (Bool) -> Void = { _ in }
    static var setClipboard: (Bool) -> Void = { _ in }
    static var setAppSwitcher: (Bool) -> Void = { _ in }
    static var setSnap: (Bool) -> Void = { _ in }
    static var setSnapPreset: (String) -> Void = { _ in }
}

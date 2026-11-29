import AppKit
import ZeusCore

/// Display brightness on the existing Zeus status item.
///
/// The icon stays. A short title such as "60%" appears only when the readout is on and the
/// current percent can be read. Left click still opens the Zeus panel: this controller never
/// installs a menu on the item. The right-click menu can hide the percent. This type never
/// creates a status item and never calls `DisplayBrightness.set`. A QA startup never starts it.
@MainActor
final class MenuBarBrightnessController: NSObject {
    private let item: NSStatusItem
    private let button: NSStatusBarButton
    private let quietImagePosition: NSControl.ImagePosition
    private var choice: MenuBarBrightnessChoice
    private var readout = MenuBarBrightnessReadout.make(percent: nil, enabled: false)
    private var timer: Timer?
    /// True only after this controller has written a percent onto the shared icon.
    private var claimed = false
    private var running = false

    init(item: NSStatusItem, button: NSStatusBarButton) {
        self.item = item
        self.button = button
        self.quietImagePosition = button.imagePosition
        self.choice = Self.storedChoice()
        super.init()
    }

    func start() {
        guard !running else { return }
        running = true
        choice = Self.storedChoice()
        button.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        if choice.enabled {
            beginWatching()
        } else {
            publish()
        }
    }

    func stop() {
        running = false
        timer?.invalidate()
        timer = nil
        readout = MenuBarBrightnessReadout.make(percent: nil, enabled: false)
        applyIcon()
    }

    /// The right-click section: the current percent, then the switch. Off hides the percent.
    func menuItems() -> [NSMenuItem] {
        if running, choice.enabled { publish() }
        var items: [NSMenuItem] = []
        for row in readout.rows { items.append(menuItem(row)) }
        return items
    }

    func setEnabled(_ on: Bool) {
        let next = MenuBarBrightnessChoice(enabled: on)
        guard next != choice else { return }
        choice = next
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(on, forKey: MenuBarBrightness.storageKey)
        }
        if on {
            beginWatching()
        } else {
            timer?.invalidate()
            timer = nil
            publish()
        }
    }

    private func beginWatching() {
        timer?.invalidate()
        publish()
        timer = MenuBarBrightnessClock.repeating(every: MenuBarBrightness.refreshInterval) { [weak self] in
            self?.publish()
        }
    }

    private func publish() {
        let percent = (running && choice.enabled) ? MenuBarBrightnessReader.percent() : nil
        let next = MenuBarBrightnessReadout.make(percent: percent, enabled: running && choice.enabled)
        guard next != readout else { return }
        readout = next
        applyIcon()
    }

    private func applyIcon() {
        if readout.iconOnly {
            guard claimed else { return }
            claimed = false
            button.title = ""
            item.length = NSStatusItem.squareLength
            button.imagePosition = quietImagePosition
            button.setAccessibilityLabel(MenuBarBrightness.iconLabel)
            button.toolTip = MenuBarBrightness.iconLabel
        } else {
            claimed = true
            button.title = readout.title
            item.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeading
            button.setAccessibilityLabel(readout.accessibilityLabel)
            button.toolTip = readout.accessibilityLabel
        }
    }

    private func menuItem(_ row: MenuBarBrightnessReadout.Row) -> NSMenuItem {
        let item = NSMenuItem(
            title: row.title,
            action: row.isSwitch ? #selector(toggleShow(_:)) : nil,
            keyEquivalent: ""
        )
        item.target = row.isSwitch ? self : nil
        item.isEnabled = row.enabled
        item.state = row.on ? .on : .off
        item.setAccessibilityLabel(row.accessibilityLabel)
        item.identifier = NSUserInterfaceItemIdentifier("zeus.brightness.\(row.id)")
        return item
    }

    @objc private func toggleShow(_ sender: Any?) {
        setEnabled(!choice.enabled)
    }

    private static func storedChoice() -> MenuBarBrightnessChoice {
        let defaults = UserDefaults.standard
        let stored: Bool? = defaults.object(forKey: MenuBarBrightness.storageKey) == nil
            ? nil
            : defaults.bool(forKey: MenuBarBrightness.storageKey)
        return MenuBarBrightnessChoice.resolved(stored: stored)
    }
}

/// The current main-display percent. Nil when the display cannot be read. Never writes it back.
@MainActor
enum MenuBarBrightnessReader {
    static func percent() -> Int? {
        guard let unit = DisplayBrightness.main() else { return nil }
        return BrightnessLevelAsk.percent(of: unit)
    }
}

/// Timers are system callbacks. This one is created in nonisolated code and only hops to the
/// main actor, so the system does not call a closure written inside a main-actor type.
enum MenuBarBrightnessClock {
    nonisolated static func repeating(every interval: TimeInterval,
                                      _ tick: @escaping @MainActor @Sendable () -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { tick() }
        }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}

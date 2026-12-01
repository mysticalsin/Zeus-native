import AppKit
import ZeusCore

/// Draws a short Focus readout on the existing Zeus status item.
///
/// The icon stays. A title appears only when the readout is on and the supplied
/// state says Focus is on. Left click still opens the Zeus panel: this controller
/// never installs a menu on the item and never creates a second status item.
/// The right-click menu can hide the readout. The read is read-only. A QA startup
/// never starts this.
@MainActor
final class MenuBarFocusController: NSObject {
    private let item: NSStatusItem
    private let button: NSStatusBarButton
    private let quietImagePosition: NSControl.ImagePosition
    private let quietFont: NSFont?
    private var choice: MenuBarFocusChoice
    private var state: MenuBarFocusState = .unknown
    private var readout = MenuBarFocus.readout(state: .unknown, enabled: false)
    /// The title this controller last wrote. Clearing removes only that title.
    private var appliedTitle: String?
    private var timer: Timer?
    private var running = false

    init(item: NSStatusItem, button: NSStatusBarButton) {
        self.item = item
        self.button = button
        self.quietImagePosition = button.imagePosition
        self.quietFont = button.font
        self.choice = Self.storedChoice()
        super.init()
    }

    func start() {
        guard !running else { return }
        running = true
        choice = Self.storedChoice()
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
        MenuBarFocusReader.reset()
        state = .unknown
        readout = MenuBarFocus.readout(state: .unknown, enabled: false)
        applyIcon()
    }

    /// The right-click section: the current state, then the switch. Off hides the state.
    func menuItems() -> [NSMenuItem] {
        if running, choice.enabled { sampleNow() }
        var items: [NSMenuItem] = []
        for row in readout.rows {
            let item = NSMenuItem(title: row.title, action: nil, keyEquivalent: "")
            item.isEnabled = row.enabled
            item.setAccessibilityLabel(row.accessibilityLabel)
            item.identifier = NSUserInterfaceItemIdentifier("zeus.focus.\(row.id)")
            items.append(item)
        }
        if !items.isEmpty { items.append(.separator()) }
        items.append(switchItem())
        return items
    }

    func setEnabled(_ on: Bool) {
        let next = MenuBarFocusChoice(enabled: on)
        guard next != choice else { return }
        choice = next
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(on, forKey: MenuBarFocus.storageKey)
        }
        if on {
            beginWatching()
        } else {
            timer?.invalidate()
            timer = nil
            MenuBarFocusReader.reset()
            state = .unknown
            publish()
        }
    }

    private func beginWatching() {
        MenuBarFocusReader.reset()
        timer?.invalidate()
        sampleNow()
        timer = MenuBarFocusClock.repeating(every: MenuBarFocus.refreshInterval) { [weak self] in
            self?.sampleNow()
        }
    }

    private func sampleNow() {
        guard running, choice.enabled else { return }
        if let next = MenuBarFocusReader.sample() {
            state = next
        }
        publish()
    }

    private func publish() {
        readout = MenuBarFocus.readout(state: state, enabled: running && choice.enabled)
        applyIcon()
    }

    private func applyIcon() {
        if readout.iconOnly {
            guard let appliedTitle else { return }
            if button.title == appliedTitle {
                item.length = NSStatusItem.squareLength
                button.title = ""
                button.imagePosition = quietImagePosition
                button.font = quietFont
                button.setAccessibilityLabel(MenuBarFocus.iconLabel)
                button.toolTip = MenuBarFocus.iconLabel
            }
            self.appliedTitle = nil
            return
        }
        appliedTitle = readout.title
        item.length = NSStatusItem.variableLength
        button.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        button.title = readout.title
        button.imagePosition = .imageLeading
        button.setAccessibilityLabel(readout.accessibilityLabel)
        button.toolTip = readout.accessibilityLabel
    }

    private func switchItem() -> NSMenuItem {
        let item = NSMenuItem(title: MenuBarFocus.showFocusTitle, action: #selector(toggleShow(_:)), keyEquivalent: "")
        item.target = self
        item.state = choice.enabled ? .on : .off
        item.isEnabled = true
        item.setAccessibilityLabel("\(MenuBarFocus.showFocusTitle) on the Zeus icon")
        item.identifier = NSUserInterfaceItemIdentifier("zeus.focus.show")
        return item
    }

    @objc private func toggleShow(_ sender: Any?) {
        setEnabled(!choice.enabled)
    }

    private static func storedChoice() -> MenuBarFocusChoice {
        let defaults = UserDefaults.standard
        let stored: Bool? = defaults.object(forKey: MenuBarFocus.storageKey) == nil
            ? nil
            : defaults.bool(forKey: MenuBarFocus.storageKey)
        return MenuBarFocusChoice.resolved(stored: stored)
    }
}

/// One read of the system Focus store. Bytes are parsed only when the stamps change.
/// Nothing here writes, and a missing or refused store stays quiet.
@MainActor
enum MenuBarFocusReader {
    private static var stamps: SystemFocusStoreReader.Stamps?

    static func reset() {
        stamps = nil
    }

    /// Nil when the stamps still match, so the last state stands.
    static func sample() -> MenuBarFocusState? {
        guard let folder = SystemFocusStoreReader.liveFolder() else {
            stamps = nil
            return .unknown
        }
        switch SystemFocusStoreReader.read(folder: folder, ifChangedFrom: stamps) {
        case .unchanged(let next):
            stamps = next
            return nil
        case .folder(let fault):
            stamps = nil
            switch fault {
            case .missing: return .off
            case .denied, .notAFile, .other: return .unknown
            }
        case .opened(let assertions, let configurations, let next):
            stamps = next
            return state(assertions: assertions, configurations: configurations)
        }
    }

    /// Stateless one-shot read that does not touch `stamps`, safe for callers outside the menu bar poller.
    static func currentState() -> MenuBarFocusState {
        guard let folder = SystemFocusStoreReader.liveFolder() else { return .unknown }
        switch SystemFocusStoreReader.read(folder: folder, ifChangedFrom: nil) {
        case .unchanged:
            return .unknown
        case .folder(let fault):
            switch fault {
            case .missing: return .off
            case .denied, .notAFile, .other: return .unknown
            }
        case .opened(let assertions, let configurations, _):
            return state(assertions: assertions, configurations: configurations)
        }
    }

    private static func state(
        assertions: SystemFocusStoreReader.FileBody,
        configurations: SystemFocusStoreReader.FileBody
    ) -> MenuBarFocusState {
        let configurationsData: Data?
        if case .bytes(let data) = configurations {
            configurationsData = data
        } else {
            configurationsData = nil
        }
        switch assertions {
        case .missing:
            return .off
        case .denied, .notAFile, .tooLarge, .other:
            return .unknown
        case .bytes(let data):
            switch SystemFocusStore.parse(assertions: data, configurations: configurationsData) {
            case .ok(.off): return .off
            case .ok(.unknown): return .unknown
            case .ok(.on(let mode)): return .on(name: mode.name)
            case .unchanged, .denied, .missing, .unreadable: return .unknown
            }
        }
    }
}

/// Timers are system callbacks. This one is created in nonisolated code and only hops to the
/// main actor, so the system does not call a closure written inside a main-actor type.
enum MenuBarFocusClock {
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

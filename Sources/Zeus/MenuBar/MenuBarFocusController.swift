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
        readerStamps = nil
        needsInitialPublish = false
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
            readerStamps = nil
            needsInitialPublish = false
            MenuBarFocusReader.reset()
            state = .unknown
            publish()
        }
    }

    private var sampleInFlight = false
    private var readerStamps: SystemFocusStoreReader.Stamps?
    private var needsInitialPublish = false

    private func beginWatching() {
        readerStamps = nil
        needsInitialPublish = true
        MenuBarFocusReader.reset()
        timer?.invalidate()
        sampleNow()
        timer = MenuBarClock.repeating(every: MenuBarFocus.refreshInterval) { [weak self] in
            self?.sampleNow()
        }
    }

    private func sampleNow() {
        guard running, choice.enabled, !sampleInFlight else { return }
        sampleInFlight = true
        let priorStamps = readerStamps
        Task.detached(priority: .utility) { [weak self] in
            let result = MenuBarFocusReader.sample(ifChangedFrom: priorStamps)
            await MainActor.run {
                guard let self else { return }
                self.sampleInFlight = false
                guard self.running, self.choice.enabled else { return }
                self.readerStamps = result.stamps
                let shouldPublish = self.needsInitialPublish || (result.state != nil && result.state != self.state)
                if let next = result.state {
                    self.state = next
                }
                if shouldPublish {
                    self.needsInitialPublish = false
                    self.publish()
                }
            }
        }
    }

    private func publish() {
        readout = MenuBarFocus.readout(state: state, enabled: running && choice.enabled)
        applyIcon()
    }

    private func applyIcon() {
        let coordinator = MenuBarStatusCoordinator.coordinator(for: item, button: button)
        if readout.iconOnly {
            guard appliedTitle != nil else { return }
            appliedTitle = nil
            coordinator.set(nil, for: .focus)
            return
        }
        appliedTitle = readout.title
        coordinator.set(
            MenuBarStatusContribution(title: readout.title, accessibilityLabel: readout.accessibilityLabel),
            for: .focus
        )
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

    /// Off-main stamp-aware read for background pollers. Returns `state == nil` when unchanged.
    nonisolated static func sample(
        ifChangedFrom previous: SystemFocusStoreReader.Stamps?
    ) -> (state: MenuBarFocusState?, stamps: SystemFocusStoreReader.Stamps?) {
        guard let folder = SystemFocusStoreReader.liveFolder() else {
            return (.unknown, nil)
        }
        switch SystemFocusStoreReader.read(folder: folder, ifChangedFrom: previous) {
        case .unchanged(let next):
            return (nil, next)
        case .folder(let fault):
            switch fault {
            case .missing: return (.off, nil)
            case .denied, .notAFile, .other: return (.unknown, nil)
            }
        case .opened(let assertions, let configurations, let next):
            return (state(assertions: assertions, configurations: configurations), next)
        }
    }

    /// Nil when the stamps still match, so the last state stands.
    static func sample() -> MenuBarFocusState? {
        let result = sample(ifChangedFrom: stamps)
        stamps = result.stamps
        return result.state
    }

    /// Stateless one-shot read that does not touch `stamps`, safe for callers outside the menu bar poller.
    static func currentState() -> MenuBarFocusState {
        sample(ifChangedFrom: nil).state ?? .unknown
    }

    private nonisolated static func state(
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

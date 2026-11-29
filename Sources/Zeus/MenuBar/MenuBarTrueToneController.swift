import AppKit
import ObjectiveC
import ZeusCore

/// True Tone on the existing Zeus status item.
///
/// The icon stays. The title "True Tone" appears only when the readout is on and the supplied
/// state is on. Left click still opens the Zeus panel: this controller never installs a menu
/// on the item. The right-click menu can hide the title. This type never creates a status item
/// and never writes the True Tone switch. A QA startup never starts it.
@MainActor
final class MenuBarTrueToneController: NSObject {
    private let item: NSStatusItem
    private let button: NSStatusBarButton
    private let quietImagePosition: NSControl.ImagePosition
    private var choice: MenuBarTrueToneChoice
    private var readout = MenuBarTrueToneReadout.make(reading: .unreadable, enabled: false)
    private var timer: Timer?
    /// True only after this controller has written a title onto the shared icon.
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
        readout = MenuBarTrueToneReadout.make(reading: .unreadable, enabled: false)
        applyIcon()
    }

    /// The right-click section: the current words, then the switch. Off hides the words.
    func menuItems() -> [NSMenuItem] {
        if running, choice.enabled { publish() }
        return readout.rows.map(menuItem)
    }

    func setEnabled(_ on: Bool) {
        let next = MenuBarTrueToneChoice(enabled: on)
        guard next != choice else { return }
        choice = next
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(on, forKey: MenuBarTrueTone.storageKey)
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
        timer = MenuBarTrueToneClock.repeating(every: MenuBarTrueTone.refreshInterval) { [weak self] in
            self?.publish()
        }
    }

    private func publish() {
        let reading = (running && choice.enabled) ? MenuBarTrueToneReader.reading() : .unreadable
        let next = MenuBarTrueToneReadout.make(reading: reading, enabled: running && choice.enabled)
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
            button.setAccessibilityLabel(MenuBarTrueTone.iconLabel)
            button.toolTip = MenuBarTrueTone.iconLabel
        } else {
            claimed = true
            button.title = readout.title
            item.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeading
            button.setAccessibilityLabel(readout.accessibilityLabel)
            button.toolTip = readout.accessibilityLabel
        }
    }

    private func menuItem(_ row: MenuBarTrueToneReadout.Row) -> NSMenuItem {
        let item = NSMenuItem(
            title: row.title,
            action: row.isSwitch ? #selector(toggleShow(_:)) : nil,
            keyEquivalent: ""
        )
        item.target = row.isSwitch ? self : nil
        item.isEnabled = row.enabled
        item.state = row.on ? .on : .off
        item.setAccessibilityLabel(row.accessibilityLabel)
        item.identifier = NSUserInterfaceItemIdentifier("zeus.trueTone.\(row.id)")
        return item
    }

    @objc private func toggleShow(_ sender: Any?) {
        setEnabled(!choice.enabled)
    }

    private static func storedChoice() -> MenuBarTrueToneChoice {
        let defaults = UserDefaults.standard
        let stored: Bool? = defaults.object(forKey: MenuBarTrueTone.storageKey) == nil
            ? nil
            : defaults.bool(forKey: MenuBarTrueTone.storageKey)
        return MenuBarTrueToneChoice.resolved(stored: stored)
    }
}

/// The current True Tone switch, read and never written. Unreadable when the Mac cannot say.
@MainActor
enum MenuBarTrueToneReader {
    private static let framework = "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness"
    private static let clientClass = "CBTrueToneClient"
    /// No-argument BOOL getters. A name outside this list is never turned into a selector.
    private static let getters: Set<String> = ["supported", "available", "enabled"]
    private static var loaded = false
    private static var client: NSObject?

    static func reading() -> MenuBarTrueToneReading {
        guard let client = open() else { return .unreadable }
        if boolNoArg(client, "supported") == false { return .unreadable }
        if boolNoArg(client, "available") == false { return .unreadable }
        guard let enabled = boolNoArg(client, "enabled") else { return .unreadable }
        return enabled ? .on : .off
    }

    private static func open() -> NSObject? {
        if loaded { return client }
        loaded = true
        guard dlopen(framework, RTLD_LAZY) != nil,
              let cls = NSClassFromString(clientClass) as? NSObject.Type else { return nil }
        client = cls.init()
        return client
    }

    /// A no-argument BOOL instance method, or nil when that getter is missing or has another shape.
    private static func boolNoArg(_ object: NSObject, _ name: String) -> Bool? {
        guard getters.contains(name) else { return nil }
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector),
              let method = class_getInstanceMethod(type(of: object), selector),
              let encoding = method_getTypeEncoding(method) else { return nil }
        let text = String(cString: encoding)
        guard text == "c16@0:8" || text == "B16@0:8" || text == "C16@0:8" else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        let getter = unsafeBitCast(method_getImplementation(method), to: Getter.self)
        return getter(object, selector)
    }
}

/// Timers are system callbacks. This one is created in nonisolated code and only hops to the
/// main actor, so the system does not call a closure written inside a main-actor type.
enum MenuBarTrueToneClock {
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

import AppKit
import ObjectiveC
import ZeusCore

/// Night Shift on the existing Zeus status item.
///
/// The icon stays. A short title appears only when the readout is on and Night Shift is on.
/// Left click still opens the Zeus panel: this controller never installs a menu on the item.
/// The right-click menu holds the switch that hides the readout. A QA startup never starts this.
/// The only Night Shift message sent from here is a read of the current on/off state.
@MainActor
final class MenuBarNightShiftController: NSObject {
    private let item: NSStatusItem
    private let button: NSStatusBarButton
    private let quietImagePosition: NSControl.ImagePosition
    private var choice: MenuBarNightShiftChoice
    private var readout = MenuBarNightShiftReadout.make(state: .unreadable, enabled: false)
    private var client: NSObject?
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var running = false
    /// True after this readout has written its own title, so a quiet state can take that title back.
    private var painted = false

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
        if choice.enabled { beginWatching() }
        publish()
    }

    func stop() {
        running = false
        endWatching()
        client = nil
        readout = MenuBarNightShiftReadout.make(state: .unreadable, enabled: false)
        applyIcon()
    }

    /// The right-click switch. Off hides the readout. It does not change Night Shift.
    func menuItems() -> [NSMenuItem] {
        if running, choice.enabled { publish() }
        return [switchItem()]
    }

    func setEnabled(_ on: Bool) {
        let next = MenuBarNightShiftChoice(enabled: on)
        guard next != choice else { return }
        choice = next
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(on, forKey: MenuBarNightShift.storageKey)
        }
        if on {
            beginWatching()
        } else {
            endWatching()
        }
        publish()
    }

    private func beginWatching() {
        endWatching()
        if client == nil { client = MenuBarNightShiftClient.make() }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.publish() }
            }
            observers.append(token)
        }
        timer = MenuBarNightShiftClock.repeating(every: MenuBarNightShift.refreshInterval) { [weak self] in
            self?.publish()
        }
    }

    private func endWatching() {
        let center = NSWorkspace.shared.notificationCenter
        for token in observers { center.removeObserver(token) }
        observers.removeAll()
        timer?.invalidate()
        timer = nil
    }

    private func publish() {
        let state: MenuBarNightShiftState
        if running, choice.enabled, let client {
            state = MenuBarNightShiftProbe.read(client)
        } else {
            state = .unreadable
        }
        readout = MenuBarNightShiftReadout.make(state: state, enabled: running && choice.enabled)
        applyIcon()
    }

    private func applyIcon() {
        if readout.iconOnly {
            guard painted, button.title == MenuBarNightShift.readoutTitle else {
                painted = false
                return
            }
            painted = false
            button.title = ""
            item.length = NSStatusItem.squareLength
            button.imagePosition = quietImagePosition
            button.setAccessibilityLabel(MenuBarNightShift.iconLabel)
            button.toolTip = MenuBarNightShift.iconLabel
            return
        }
        painted = true
        button.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        button.title = readout.title
        item.length = NSStatusItem.variableLength
        button.imagePosition = .imageLeading
        button.setAccessibilityLabel(readout.accessibilityLabel)
        button.toolTip = readout.accessibilityLabel
    }

    private func switchItem() -> NSMenuItem {
        let item = NSMenuItem(title: MenuBarNightShift.showTitle, action: #selector(toggleShow(_:)), keyEquivalent: "")
        item.target = self
        item.state = choice.enabled ? .on : .off
        item.isEnabled = true
        item.setAccessibilityLabel("\(MenuBarNightShift.showTitle) on the Zeus icon")
        item.identifier = NSUserInterfaceItemIdentifier("zeus.nightShift.show")
        return item
    }

    @objc private func toggleShow(_ sender: Any?) {
        setEnabled(!choice.enabled)
    }

    private static func storedChoice() -> MenuBarNightShiftChoice {
        let defaults = UserDefaults.standard
        let stored: Bool? = defaults.object(forKey: MenuBarNightShift.storageKey) == nil
            ? nil
            : defaults.bool(forKey: MenuBarNightShift.storageKey)
        return MenuBarNightShiftChoice.resolved(stored: stored)
    }
}

/// Opens the Night Shift client. Creating it does not change Night Shift.
@MainActor
enum MenuBarNightShiftClient {
    static func make() -> NSObject? {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil,
              let kind = NSClassFromString("CBBlueLightClient") as? NSObject.Type else { return nil }
        return kind.init()
    }
}

/// Reads the supplied on/off byte. A failed or unexpected read is unreadable, and nothing is written.
@MainActor
enum MenuBarNightShiftProbe {
    /// First byte of the status record: 1 while Night Shift is on, 0 while it is off.
    private static let activeOffset = 0

    static func read(_ client: NSObject) -> MenuBarNightShiftState {
        let selector = sel_registerName("getBlueLightStatus:")
        guard client.responds(to: selector), let encoding = Self.encoding(client, selector) else { return .unreadable }
        guard encoding.hasPrefix("B") || encoding.hasPrefix("c") else { return .unreadable }
        typealias GetStatus = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> Bool
        let get = unsafeBitCast(client.method(for: selector), to: GetStatus.self)
        var bytes = [UInt8](repeating: 0, count: 64)
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            return get(client, selector, base)
        }
        guard ok, bytes.indices.contains(activeOffset) else { return .unreadable }
        switch bytes[activeOffset] {
        case 1: return .on
        case 0: return .off
        default: return .unreadable
        }
    }

    private static func encoding(_ client: NSObject, _ selector: Selector) -> String? {
        guard let cls = object_getClass(client),
              let method = class_getInstanceMethod(cls, selector),
              let encoding = method_getTypeEncoding(method) else { return nil }
        return String(cString: encoding)
    }
}

/// Timers are system callbacks. This one is created in nonisolated code and only hops to the
/// main actor, so the system does not call a closure written inside a main-actor type.
enum MenuBarNightShiftClock {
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

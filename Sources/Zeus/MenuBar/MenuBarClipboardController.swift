import AppKit
import ZeusCore

/// Recent text copies on the existing Zeus status item.
///
/// The icon stays. A short title appears only when the readout is on and a copy is stored.
/// Left click still opens the Zeus panel: this controller never installs a menu on the item.
/// The right-click menu lists the copies and the switch. A QA startup never starts this.
@MainActor
final class MenuBarClipboardController: NSObject {
    private let item: NSStatusItem
    private let button: NSStatusBarButton
    private let quietImagePosition: NSControl.ImagePosition
    private var choice: MenuBarClipboardChoice
    private var watch = MenuBarClipboardWatch()
    private var readout = MenuBarClipboardReadout.make(items: [], enabled: false)
    private var timer: Timer?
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
        if choice.enabled { beginWatching() }
        publish()
    }

    func stop() {
        running = false
        timer?.invalidate()
        timer = nil
        readout = MenuBarClipboardReadout.make(items: [], enabled: false)
        applyIcon()
    }

    /// The right-click section: the copies, then the switch. Off hides the copies.
    func menuItems() -> [NSMenuItem] {
        if choice.enabled { refresh() }
        var items: [NSMenuItem] = []
        for row in readout.rows {
            let item = NSMenuItem(title: row.title, action: row.putBack == nil ? nil : #selector(putBack(_:)), keyEquivalent: "")
            item.target = row.putBack == nil ? nil : self
            item.isEnabled = row.enabled
            item.representedObject = row.putBack
            item.setAccessibilityLabel(row.accessibilityLabel)
            item.identifier = NSUserInterfaceItemIdentifier("zeus.clipboard.\(row.id)")
            items.append(item)
        }
        if !items.isEmpty { items.append(.separator()) }
        items.append(switchItem())
        return items
    }

    func setEnabled(_ on: Bool) {
        let next = MenuBarClipboardChoice(enabled: on)
        guard next != choice else { return }
        choice = next
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(on, forKey: MenuBarClipboard.storageKey)
        }
        if on {
            beginWatching()
        } else {
            timer?.invalidate()
            timer = nil
        }
        publish()
    }

    private func beginWatching() {
        MenuBarClipboardReader.arm(&watch)
        timer?.invalidate()
        timer = MenuBarClipboardClock.repeating(every: MenuBarClipboard.refreshInterval) { [weak self] in
            self?.refresh()
        }
    }

    private func refresh() {
        guard running, choice.enabled else { return }
        if MenuBarClipboardReader.observe(into: &watch) {
            publish()
        }
    }

    private func publish() {
        readout = MenuBarClipboardReadout.make(items: watch.items, enabled: choice.enabled && running)
        applyIcon()
    }

    private func applyIcon() {
        if readout.iconOnly {
            guard claimed else { return }
            claimed = false
            item.length = NSStatusItem.squareLength
            button.title = ""
            button.imagePosition = quietImagePosition
            button.setAccessibilityLabel(MenuBarClipboard.iconLabel)
            button.toolTip = MenuBarClipboard.iconLabel
        } else {
            claimed = true
            button.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            item.length = NSStatusItem.variableLength
            button.title = readout.title
            button.imagePosition = .imageLeading
            button.setAccessibilityLabel(readout.accessibilityLabel)
            button.toolTip = readout.accessibilityLabel
        }
    }

    private func switchItem() -> NSMenuItem {
        let item = NSMenuItem(title: MenuBarClipboard.showCopiesTitle, action: #selector(toggleShow(_:)), keyEquivalent: "")
        item.target = self
        item.state = choice.enabled ? .on : .off
        item.isEnabled = true
        item.setAccessibilityLabel("\(MenuBarClipboard.showCopiesTitle) on the Zeus icon")
        item.identifier = NSUserInterfaceItemIdentifier("zeus.clipboard.show")
        return item
    }

    @objc private func putBack(_ sender: NSMenuItem) {
        guard choice.enabled, let text = sender.representedObject as? String else { return }
        MenuBarClipboardReader.putBack(text)
        _ = MenuBarClipboardReader.observe(into: &watch)
        publish()
    }

    @objc private func toggleShow(_ sender: Any?) {
        setEnabled(!choice.enabled)
    }

    private static func storedChoice() -> MenuBarClipboardChoice {
        let defaults = UserDefaults.standard
        let stored: Bool? = defaults.object(forKey: MenuBarClipboard.storageKey) == nil
            ? nil
            : defaults.bool(forKey: MenuBarClipboard.storageKey)
        return MenuBarClipboardChoice.resolved(stored: stored)
    }
}

/// One read of the general pasteboard. The string is read only after the change count moves,
/// and it is left unread when the type is withheld.
@MainActor
enum MenuBarClipboardReader {
    static func arm(_ watch: inout MenuBarClipboardWatch) {
        watch.arm(changeCount: NSPasteboard.general.changeCount)
    }

    @discardableResult
    static func observe(into watch: inout MenuBarClipboardWatch) -> Bool {
        let board = NSPasteboard.general
        let count = board.changeCount
        if watch.changeCount == count { return false }
        let names = (board.types ?? []).map(\.rawValue)
        let text = MenuBarClipboard.admits(typeNames: names) ? board.string(forType: .string) : nil
        return watch.observe(MenuBarClipboardBoard(changeCount: count, text: text, typeNames: names))
    }

    static func putBack(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }
}

/// Timers are system callbacks. This one is created in nonisolated code and only hops to the
/// main actor, so the system does not call a closure written inside a main-actor type.
enum MenuBarClipboardClock {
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

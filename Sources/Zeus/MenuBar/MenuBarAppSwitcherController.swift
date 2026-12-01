import AppKit
import ZeusCore

/// Front app on the existing Zeus status item, and the right-click list that brings one forward.
///
/// The icon stays. A short title appears only when the readout is on and a front app has a name.
/// Left click still opens the Zeus panel: this controller never installs a menu on the item.
/// The right-click menu lists the visible apps and the switch. A QA startup never starts this.
@MainActor
final class MenuBarAppSwitcherController: NSObject {
    private let item: NSStatusItem
    private let button: NSStatusBarButton
    private let quietImagePosition: NSControl.ImagePosition
    private var choice: MenuBarAppSwitcherChoice
    private var readout = MenuBarAppSwitcherReadout.make(apps: [], enabled: false)
    private var observers: [NSObjectProtocol] = []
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
        endWatching()
        readout = MenuBarAppSwitcherReadout.make(apps: [], enabled: false)
        applyIcon()
    }

    /// The right-click section: the visible apps, then the switch. Off hides the apps.
    func menuItems() -> [NSMenuItem] {
        if running, choice.enabled { publish() }
        var items: [NSMenuItem] = []
        for row in readout.rows {
            let item = NSMenuItem(
                title: row.title,
                action: row.bringForward == nil ? nil : #selector(bringForward(_:)),
                keyEquivalent: ""
            )
            item.target = row.bringForward == nil ? nil : self
            item.isEnabled = row.enabled
            item.state = row.front ? .on : .off
            item.representedObject = row.bringForward
            item.setAccessibilityLabel(row.accessibilityLabel)
            item.identifier = NSUserInterfaceItemIdentifier("zeus.appSwitcher.\(row.id)")
            items.append(item)
        }
        if !items.isEmpty { items.append(.separator()) }
        items.append(switchItem())
        return items
    }

    func setEnabled(_ on: Bool) {
        let next = MenuBarAppSwitcherChoice(enabled: on)
        guard next != choice else { return }
        choice = next
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(on, forKey: MenuBarAppSwitcher.storageKey)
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
        let center = NSWorkspace.shared.notificationCenter
        for name in Self.watchNames {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.publish() }
            }
            observers.append(token)
        }
    }

    private func endWatching() {
        let center = NSWorkspace.shared.notificationCenter
        for token in observers { center.removeObserver(token) }
        observers.removeAll()
    }

    private func publish() {
        let apps = (running && choice.enabled) ? MenuBarAppSwitcherReader.snapshot() : []
        readout = MenuBarAppSwitcherReadout.make(apps: apps, enabled: running && choice.enabled)
        applyIcon()
    }

    private func applyIcon() {
        if readout.iconOnly {
            guard claimed else { return }
            claimed = false
            button.title = ""
            item.length = NSStatusItem.squareLength
            button.imagePosition = quietImagePosition
            button.setAccessibilityLabel(MenuBarAppSwitcher.iconLabel)
            button.toolTip = MenuBarAppSwitcher.iconLabel
        } else {
            claimed = true
            button.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            button.title = readout.title
            item.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeading
            button.setAccessibilityLabel(readout.accessibilityLabel)
            button.toolTip = readout.accessibilityLabel
        }
    }

    private func switchItem() -> NSMenuItem {
        let item = NSMenuItem(title: MenuBarAppSwitcher.showFrontAppTitle, action: #selector(toggleShow(_:)), keyEquivalent: "")
        item.target = self
        item.state = choice.enabled ? .on : .off
        item.isEnabled = true
        item.setAccessibilityLabel("\(MenuBarAppSwitcher.showFrontAppTitle) on the Zeus icon")
        item.identifier = NSUserInterfaceItemIdentifier("zeus.appSwitcher.show")
        return item
    }

    @objc private func bringForward(_ sender: NSMenuItem) {
        guard choice.enabled, running, let id = sender.representedObject as? String else { return }
        _ = MenuBarAppSwitcherActivation.bringForward(id: id)
        publish()
    }

    @objc private func toggleShow(_ sender: Any?) {
        setEnabled(!choice.enabled)
    }

    private static let watchNames: [Notification.Name] = [
        NSWorkspace.didActivateApplicationNotification,
        NSWorkspace.didHideApplicationNotification,
        NSWorkspace.didUnhideApplicationNotification,
        NSWorkspace.didLaunchApplicationNotification,
        NSWorkspace.didTerminateApplicationNotification,
        NSWorkspace.activeSpaceDidChangeNotification,
    ]

    private static func storedChoice() -> MenuBarAppSwitcherChoice {
        let defaults = UserDefaults.standard
        let stored: Bool? = defaults.object(forKey: MenuBarAppSwitcher.storageKey) == nil
            ? nil
            : defaults.bool(forKey: MenuBarAppSwitcher.storageKey)
        return MenuBarAppSwitcherChoice.resolved(stored: stored)
    }
}

/// Regular, unhidden, still-running apps. No window list, no screen, no microphone.
@MainActor
enum MenuBarAppSwitcherReader {
    static func snapshot() -> [MenuBarAppRecord] {
        let workspace = NSWorkspace.shared
        let front = workspace.frontmostApplication
        let frontPID: Int32? = front?.isTerminated == false ? front?.processIdentifier : nil
        return workspace.runningApplications.map { app in
            MenuBarAppRecord(
                id: MenuBarAppSwitcherIdentity.id(
                    bundleIdentifier: app.bundleIdentifier,
                    processIdentifier: app.processIdentifier
                ),
                name: app.localizedName ?? "",
                visible: app.activationPolicy == .regular && !app.isHidden && !app.isTerminated,
                front: frontPID == app.processIdentifier
            )
        }
    }
}

@MainActor
enum MenuBarAppSwitcherActivation {
    /// Unhides the app and brings its windows forward. False when that app is already gone.
    static func bringForward(id: String) -> Bool {
        guard let app = NSWorkspace.shared.runningApplications.first(where: { candidate in
            !candidate.isTerminated &&
                MenuBarAppSwitcherIdentity.id(
                    bundleIdentifier: candidate.bundleIdentifier,
                    processIdentifier: candidate.processIdentifier
                ) == id
        }) else { return false }
        app.unhide()
        return app.activate(options: [.activateAllWindows])
    }
}

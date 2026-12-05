import AppKit
import ZeusCore

/// Draws the sound readout on the existing Zeus status item.
///
/// The icon stays. A title is added only when the microphone is muted, the output is muted,
/// or an app is playing. Left click still opens the Zeus panel. The right-click menu lists
/// the rows and the two switches. QA never starts this, so the icon stays bare.
@MainActor
final class MenuBarSoundController: NSObject {
    private let item: NSStatusItem
    private let button: NSStatusBarButton
    private let quietImagePosition: NSControl.ImagePosition
    private let hiding: Set<String>
    private var switches: MenuBarSoundSwitches
    private var sample = MenuBarSoundSample(microphone: .unreadable)
    private var readout = MenuBarSoundReadout.make(
        sample: MenuBarSoundSample(microphone: .unreadable),
        switches: .allOn
    )
    private var timer: Timer?
    private var claimed = false
    private var running = false

    init(item: NSStatusItem, button: NSStatusBarButton) {
        self.item = item
        self.button = button
        self.quietImagePosition = button.imagePosition
        var hiding: Set<String> = ["pid:\(ProcessInfo.processInfo.processIdentifier)"]
        if let bundle = Bundle.main.bundleIdentifier, !bundle.isEmpty { hiding.insert(bundle) }
        self.hiding = hiding
        self.switches = Self.storedSwitches()
        super.init()
    }

    func start() {
        guard !running else { return }
        running = true
        switches = Self.storedSwitches()
        if switches.anyOn {
            beginWatching()
        } else {
            publish()
        }
    }

    func stop() {
        running = false
        timer?.invalidate()
        timer = nil
        readout = MenuBarSoundReadout.make(
            sample: MenuBarSoundSample(microphone: .unreadable),
            switches: .allOff
        )
        applyIcon()
    }

    /// The right-click section: the current rows, any unconfirmed-mute warning, then the two switches.
    func menuItems() -> [NSMenuItem] {
        if running, switches.anyOn { sampleNow() }
        var items: [NSMenuItem] = []
        if SoundDeskModel.shared.state.micWord == .unconfirmed {
            let warn = NSMenuItem(title: SoundDeskReadout.unconfirmedWarning, action: nil, keyEquivalent: "")
            warn.isEnabled = false
            warn.setAccessibilityLabel(SoundDeskReadout.unconfirmedWarning)
            items.append(warn)
        }
        for row in readout.rows {
            let item = NSMenuItem(title: "\(row.name): \(row.value)", action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.setAccessibilityLabel(row.accessibilityLabel)
            items.append(item)
        }
        items.append(switchItem(.microphone, title: "Show microphone mute", action: #selector(toggleMicrophone(_:))))
        items.append(switchItem(.apps, title: "Show playing apps", action: #selector(toggleApps(_:))))
        return items
    }

    func set(_ lane: MenuBarSoundLane, on: Bool) {
        let next = switches.setting(lane, on: on)
        guard next != switches else { return }
        switches = next
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(on, forKey: lane.storageKey)
        }
        if running, switches.anyOn {
            beginWatching()
        } else {
            timer?.invalidate()
            timer = nil
            publish()
        }
    }

    private func beginWatching() {
        timer?.invalidate()
        button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        sampleNow()
        timer = PointingTimers.repeating(every: MenuBarSound.refreshInterval) { [weak self] in
            self?.sampleNow()
        }
    }

    private func sampleNow() {
        guard running, switches.anyOn else { return }
        sample = MenuBarSoundSampler.sample(hiding: hiding)
        publish()
    }

    private func publish() {
        readout = MenuBarSoundReadout.make(sample: sample, switches: switches, hiding: hiding)
        applyIcon()
    }

    private func applyIcon() {
        let unconfirmed = running && SoundDeskModel.shared.state.micWord == .unconfirmed
        if readout.iconOnly && !unconfirmed {
            guard claimed else { return }
            claimed = false
            item.length = NSStatusItem.squareLength
            button.title = ""
            button.imagePosition = quietImagePosition
            button.setAccessibilityLabel(MenuBarSound.iconLabel)
            button.toolTip = MenuBarSound.iconLabel
        } else {
            claimed = true
            item.length = NSStatusItem.variableLength
            let title = unconfirmed
                ? (readout.iconOnly ? "Mic !" : "\(readout.title) · Mic !")
                : readout.title
            let label = unconfirmed
                ? "\(readout.accessibilityLabel), \(SoundDeskReadout.unconfirmedWarning)"
                : readout.accessibilityLabel
            button.title = title
            button.imagePosition = .imageLeading
            button.setAccessibilityLabel(label)
            button.toolTip = label
        }
    }

    private func switchItem(_ lane: MenuBarSoundLane, title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = switches.isOn(lane) ? .on : .off
        item.isEnabled = true
        item.setAccessibilityLabel("\(title) on the Zeus icon")
        item.identifier = NSUserInterfaceItemIdentifier("zeus.sound.\(lane.rawValue)")
        return item
    }

    @objc private func toggleMicrophone(_ sender: Any?) {
        set(.microphone, on: !switches.microphone)
    }

    @objc private func toggleApps(_ sender: Any?) {
        set(.apps, on: !switches.apps)
    }

    private static func storedSwitches() -> MenuBarSoundSwitches {
        let defaults = UserDefaults.standard
        func stored(_ key: String) -> Bool? {
            guard defaults.object(forKey: key) != nil else { return nil }
            return defaults.bool(forKey: key)
        }
        return MenuBarSoundSwitches.resolved(
            microphone: stored(MenuBarSoundLane.microphone.storageKey),
            apps: stored(MenuBarSoundLane.apps.storageKey)
        )
    }
}

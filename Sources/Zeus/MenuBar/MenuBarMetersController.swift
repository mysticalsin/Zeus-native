import AppKit
import Observation
import ZeusCore

/// The menu-bar item that shows Zeus meters and opens their panel.
///
/// The item is separate from the Zeus icon. Each meter can be hidden. With all three hidden the
/// item remains, titled Zeus, so a click still opens the panel.
@MainActor
@Observable
final class MenuBarMetersController {
    private(set) var readout: MenuBarReadout
    private(set) var switches: MenuBarMeterSwitches

    @ObservationIgnored private var reading = MenuBarReading()
    @ObservationIgnored private var item: NSStatusItem?
    @ObservationIgnored private var panel: MenuBarPanel?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var previousCPU: MenuBarCPUTicks?
    @ObservationIgnored private var running = false
    @ObservationIgnored private let clicks = MenuBarMetersClicks()

    init() {
        let switches = Self.storedSwitches()
        self.switches = switches
        self.readout = MenuBarReadout.make(reading: MenuBarReading(), switches: switches)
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
        endWatching()
    }

    /// The right-click section on Zeus's own icon so meters can be enabled or hidden even when the separate meters item is off.
    func menuItems() -> [NSMenuItem] {
        MenuBarMeter.allCases.map { meter in
            let item = NSMenuItem(
                title: "Show \(meter.name) meter",
                action: #selector(MenuBarMetersClicks.toggleMeter(_:)),
                keyEquivalent: ""
            )
            clicks.onToggle = { [weak self] toggled in
                guard let self else { return }
                self.set(toggled, on: !self.switches.isOn(toggled))
            }
            item.target = clicks
            item.representedObject = meter.rawValue
            item.state = switches.isOn(meter) ? .on : .off
            item.isEnabled = true
            item.setAccessibilityLabel("Show \(meter.name) meter in menu bar")
            item.identifier = NSUserInterfaceItemIdentifier("zeus.meters.\(meter.rawValue)")
            return item
        }
    }

    func set(_ meter: MenuBarMeter, on: Bool) {
        let next = switches.setting(meter, on: on)
        guard next != switches else { return }
        switches = next
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(on, forKey: meter.storageKey)
        }
        if running, switches.anyOn {
            beginWatching()
        } else {
            endWatching()
        }
        publish()
    }

    private func beginWatching() {
        if item == nil {
            let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            self.item = statusItem
            clicks.onClick = { [weak self] button in self?.toggle(button) }
            if let button = statusItem.button {
                button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
                button.target = clicks
                button.action = #selector(MenuBarMetersClicks.click(_:))
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                button.toolTip = "Zeus meters"
                button.setAccessibilityIdentifier("zeus.meters.status")
            }
            statusItem.isVisible = true
        }
        applyButton()
        if timer == nil {
            sample()
            // The refresh is two seconds. The timer hops back to the main actor the same way other live reads do.
            timer = PointingTimers.repeating(every: MenuBarMeters.refreshInterval) { [weak self] in
                self?.sample()
            }
        }
    }

    private func endWatching() {
        timer?.invalidate()
        timer = nil
        panel?.close()
        panel = nil
        if let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    func sample() {
        let ticks = MenuBarMeterSampler.cpuTicks()
        let cpu = ticks.flatMap { latest in
            previousCPU.flatMap { MenuBarCPUTicks.percent(from: $0, to: latest) }
        }
        if let ticks { previousCPU = ticks }
        let memory = MenuBarMeterSampler.memory()
        let battery = MenuBarMeterSampler.battery()
        reading = MenuBarReading(
            cpuPercent: cpu,
            memoryUsedBytes: memory?.usedBytes,
            memoryTotalBytes: memory?.totalBytes,
            batteryPercent: battery.percent,
            batteryCharging: battery.charging,
            onBattery: battery.onBattery
        )
        publish()
    }

    private func publish() {
        readout = MenuBarReadout.make(reading: reading, switches: switches)
        applyButton()
    }

    private func applyButton() {
        guard let button = item?.button else { return }
        button.title = readout.title
        button.setAccessibilityLabel(readout.accessibilityLabel)
    }

    private func toggle(_ button: NSStatusBarButton) {
        if panel == nil {
            panel = MenuBarPanel(rootView: MenuBarMetersPanel(controller: self))
        }
        if panel?.isVisible == true {
            panel?.close()
        } else if let frame = button.window?.frame {
            panel?.show(below: frame)
        }
    }

    private static func storedSwitches() -> MenuBarMeterSwitches {
        let defaults = UserDefaults.standard
        func stored(_ key: String) -> Bool? {
            guard defaults.object(forKey: key) != nil else { return nil }
            return defaults.bool(forKey: key)
        }
        return MenuBarMeterSwitches.resolved(
            cpu: stored(MenuBarMeter.cpu.storageKey),
            memory: stored(MenuBarMeter.memory.storageKey),
            battery: stored(MenuBarMeter.battery.storageKey)
        )
    }
}

/// Status-item clicks arrive from AppKit. The controller stays off that selector.
@MainActor
private final class MenuBarMetersClicks: NSObject {
    var onClick: ((NSStatusBarButton) -> Void)?
    var onToggle: ((MenuBarMeter) -> Void)?

    @objc func click(_ sender: NSStatusBarButton) {
        onClick?(sender)
    }

    @objc func toggleMeter(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let meter = MenuBarMeter(rawValue: raw) else { return }
        onToggle?(meter)
    }
}

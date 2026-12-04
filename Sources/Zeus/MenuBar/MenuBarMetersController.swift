import AppKit
import Observation
import ZeusCore

/// The menu-bar item that shows Zeus meters and opens their panel.
///
/// The item is separate from the Zeus icon. Each core meter (CPU, memory, battery) and extended
/// readout (fans, network, battery time remaining, usage bars) can be toggled independently and
/// launches off by default.
@MainActor
@Observable
final class MenuBarMetersController {
    static let showFansKey = "meters.menuBar.fans"
    static let showNetworkKey = "meters.menuBar.network"
    static let showBarsKey = "meters.menuBar.bars"

    private(set) var readout: MenuBarReadout
    private(set) var switches: MenuBarMeterSwitches
    private(set) var showFans: Bool
    private(set) var showNetwork: Bool
    private(set) var showBars: Bool
    private(set) var cpuFraction: Double = 0
    private(set) var memoryFraction: Double = 0
    private(set) var batteryFraction: Double?
    private(set) var batteryTimeRemaining: String?
    private(set) var batteryHealthPercent: Int?
    private(set) var fanRPM: Int?
    private(set) var networkDownBPS: Double?
    private(set) var networkUpBPS: Double?

    @ObservationIgnored private var reading = MenuBarReading()
    @ObservationIgnored private var item: NSStatusItem?
    @ObservationIgnored private var panel: MenuBarPanel?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var previousCPU: MenuBarCPUTicks?
    @ObservationIgnored private var previousNet: SystemTelemetrySampler.NetworkCounters?
    @ObservationIgnored private var running = false
    @ObservationIgnored private let clicks = MenuBarMetersClicks()

    var anyMeterOn: Bool {
        switches.anyOn || showFans || showNetwork
    }

    init() {
        let switches = Self.storedSwitches()
        self.switches = switches
        self.showFans = UserDefaults.standard.bool(forKey: Self.showFansKey)
        self.showNetwork = UserDefaults.standard.bool(forKey: Self.showNetworkKey)
        self.showBars = UserDefaults.standard.bool(forKey: Self.showBarsKey)
        self.readout = MenuBarReadout.make(reading: MenuBarReading(), switches: switches)
    }

    func start() {
        guard !running else { return }
        running = true
        switches = Self.storedSwitches()
        showFans = UserDefaults.standard.bool(forKey: Self.showFansKey)
        showNetwork = UserDefaults.standard.bool(forKey: Self.showNetworkKey)
        showBars = UserDefaults.standard.bool(forKey: Self.showBarsKey)
        if anyMeterOn {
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
        var items = MenuBarMeter.allCases.map { meter -> NSMenuItem in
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
        clicks.onToggleExtra = { [weak self] key in
            guard let self else { return }
            switch key {
            case Self.showFansKey: self.setShowFans(!self.showFans)
            case Self.showNetworkKey: self.setShowNetwork(!self.showNetwork)
            default: break
            }
        }
        let fanItem = NSMenuItem(title: "Show Fans meter", action: #selector(MenuBarMetersClicks.toggleExtra(_:)), keyEquivalent: "")
        fanItem.target = clicks
        fanItem.representedObject = Self.showFansKey
        fanItem.state = showFans ? .on : .off
        fanItem.setAccessibilityLabel("Show Fans meter in menu bar")
        fanItem.identifier = NSUserInterfaceItemIdentifier("zeus.meters.fans")
        items.append(fanItem)

        let netItem = NSMenuItem(title: "Show Network meter", action: #selector(MenuBarMetersClicks.toggleExtra(_:)), keyEquivalent: "")
        netItem.target = clicks
        netItem.representedObject = Self.showNetworkKey
        netItem.state = showNetwork ? .on : .off
        netItem.setAccessibilityLabel("Show Network meter in menu bar")
        netItem.identifier = NSUserInterfaceItemIdentifier("zeus.meters.network")
        items.append(netItem)
        return items
    }

    func set(_ meter: MenuBarMeter, on: Bool) {
        let next = switches.setting(meter, on: on)
        guard next != switches else { return }
        switches = next
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(on, forKey: meter.storageKey)
        }
        reconcileWatching()
    }

    func setShowFans(_ on: Bool) {
        guard showFans != on else { return }
        showFans = on
        if !TopBarStyle.isSnapshot { UserDefaults.standard.set(on, forKey: Self.showFansKey) }
        reconcileWatching()
    }

    func setShowNetwork(_ on: Bool) {
        guard showNetwork != on else { return }
        showNetwork = on
        if !TopBarStyle.isSnapshot { UserDefaults.standard.set(on, forKey: Self.showNetworkKey) }
        reconcileWatching()
    }

    func setShowBars(_ on: Bool) {
        guard showBars != on else { return }
        showBars = on
        if !TopBarStyle.isSnapshot { UserDefaults.standard.set(on, forKey: Self.showBarsKey) }
        publish()
    }

    private func reconcileWatching() {
        if running, anyMeterOn {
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
            timer = PointingTimers.repeating(every: MenuBarMeters.refreshInterval) { [weak self] in
                self?.sample()
            }
        }
    }

    private func endWatching() {
        timer?.invalidate()
        timer = nil
        previousNet = nil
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
        cpuFraction = min(1, max(0, (cpu ?? 0) / 100.0))
        if let mem = memory, mem.totalBytes > 0 {
            memoryFraction = min(1, max(0, Double(mem.usedBytes) / Double(mem.totalBytes)))
        }
        batteryFraction = battery.percent.map { min(1, max(0, Double($0) / 100.0)) }

        let needExtras = showFans || showNetwork || switches.battery || panel?.isVisible == true
        if needExtras {
            let priorNet = previousNet
            let wantFans = showFans || panel?.isVisible == true
            let wantNet = showNetwork || panel?.isVisible == true
            let wantBattery = switches.battery || panel?.isVisible == true
            Task.detached(priority: .utility) { [weak self] in
                let rpm = wantFans ? SystemTelemetrySampler.fanRPM() : nil
                let bh = wantBattery ? SystemTelemetrySampler.batteryHealth() : SystemTelemetryAlerts.BatteryHealth()
                let net = wantNet ? SystemTelemetrySampler.networkCounters() : nil
                var down: Double?
                var up: Double?
                if let net, let priorNet, net.timestamp > priorNet.timestamp {
                    let dt = net.timestamp - priorNet.timestamp
                    let dIn = net.bytesIn >= priorNet.bytesIn ? (net.bytesIn - priorNet.bytesIn) : 0
                    let dOut = net.bytesOut >= priorNet.bytesOut ? (net.bytesOut - priorNet.bytesOut) : 0
                    down = Double(dIn) / dt
                    up = Double(dOut) / dt
                }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    if wantFans { self.fanRPM = rpm }
                    if wantBattery {
                        self.batteryTimeRemaining = SystemTelemetryAlerts.formatMinutesRemaining(bh.minutesRemaining)
                        self.batteryHealthPercent = bh.maxCapacityPercent
                    }
                    if let net {
                        self.previousNet = net
                        self.networkDownBPS = down
                        self.networkUpBPS = up
                    }
                    self.applyButton()
                }
            }
        }
        publish()
    }

    private func publish() {
        readout = MenuBarReadout.make(reading: reading, switches: switches)
        applyButton()
    }

    private func applyButton() {
        guard let button = item?.button else { return }
        var segments: [String] = []
        var a11ySegments: [String] = []
        if !readout.isPlaceholder {
            var base = readout.title
            if switches.battery, let remaining = batteryTimeRemaining {
                base += " (\(remaining))"
            }
            segments.append(base)
            var baseA11y = readout.accessibilityLabel
            if switches.battery, let remaining = batteryTimeRemaining {
                baseA11y += ", \(remaining) remaining"
            }
            a11ySegments.append(baseA11y)
        }
        if showFans, let rpm = fanRPM {
            segments.append("\(rpm)rpm")
            a11ySegments.append("Fans \(rpm) RPM")
        }
        if showNetwork, let down = networkDownBPS {
            let formatted = SystemTelemetryAlerts.formatRate(down)
            segments.append("↓\(formatted)")
            a11ySegments.append("Network download \(formatted)")
        }
        if showBars && !segments.isEmpty {
            let bar = Self.compactUsageBar(cpuFraction)
            segments[0] = "\(bar) \(segments[0])"
        }
        button.title = segments.isEmpty ? MenuBarMeters.placeholderTitle : segments.joined(separator: MenuBarMeters.titleSeparator)
        button.setAccessibilityLabel(a11ySegments.isEmpty ? readout.accessibilityLabel : a11ySegments.joined(separator: ", "))
    }

    private static func compactUsageBar(_ fraction: Double) -> String {
        let blocks = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]
        let idx = min(blocks.count - 1, max(0, Int((fraction * Double(blocks.count - 1)).rounded())))
        return blocks[idx]
    }

    private func toggle(_ button: NSStatusBarButton) {
        if panel == nil {
            panel = MenuBarPanel(rootView: MenuBarMetersPanel(controller: self))
        }
        if panel?.isVisible == true {
            panel?.close()
        } else if let frame = button.window?.frame {
            sample()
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
    var onToggleExtra: ((String) -> Void)?

    @objc func click(_ sender: NSStatusBarButton) {
        onClick?(sender)
    }

    @objc func toggleMeter(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let meter = MenuBarMeter(rawValue: raw) else { return }
        onToggle?(meter)
    }

    @objc func toggleExtra(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        onToggleExtra?(key)
    }
}

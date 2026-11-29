import SwiftUI
import ZeusCore

/// Samples the three meters the menu bar already reads, and shows them as a notch glance.
@MainActor
final class MachineGlanceModel: ObservableObject {
    @Published private(set) var glance = MachineGlance.make(MenuBarReading())
    private var previous: MenuBarCPUTicks?
    private var timer: Timer?

    func start() {
        sample()
        guard timer == nil else { return }
        timer = PointingTimers.repeating(every: MenuBarMeters.refreshInterval) { [weak self] in
            self?.sample()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        previous = nil
    }

    func sample() {
        let ticks = MenuBarMeterSampler.cpuTicks()
        let cpu = ticks.flatMap { latest in
            previous.flatMap { MenuBarCPUTicks.percent(from: $0, to: latest) }
        }
        if let ticks { previous = ticks }
        let memory = MenuBarMeterSampler.memory()
        let battery = MenuBarMeterSampler.battery()
        glance = MachineGlance.make(MenuBarReading(
            cpuPercent: cpu,
            memoryUsedBytes: memory?.usedBytes,
            memoryTotalBytes: memory?.totalBytes,
            batteryPercent: battery.percent,
            batteryCharging: battery.charging,
            onBattery: battery.onBattery
        ))
    }
}

/// Notch tab beside Usage. Off until it is switched on. CPU, memory and battery only.
struct MachinePage: View {
    @StateObject private var model = MachineGlanceModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.glance.title)
                .font(TopBarStyle.label(12, .bold))
                .foregroundStyle(Theme.cloudPrimary)
            ForEach(model.glance.rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.title)
                        .font(TopBarStyle.label(12, .semibold))
                        .foregroundStyle(Theme.cloudPrimary)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(row.value)
                            .font(TopBarStyle.label(12).monospacedDigit())
                            .foregroundStyle(Theme.cloudPrimary)
                        if !row.detail.isEmpty {
                            Text(row.detail)
                                .font(TopBarStyle.label(10))
                                .foregroundStyle(Theme.cloudSecondary)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.accessibilityLabel)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }
}

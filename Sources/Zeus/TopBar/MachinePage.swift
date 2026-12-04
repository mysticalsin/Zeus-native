import SwiftUI
import ZeusCore

/// Samples CPU, GPU, memory, battery, fans, network throughput, disk free, and top processes off MainActor,
/// and raises opt-in load/thermal/network alerts through `SystemTelemetryAlerts` when `machine.alerts` is enabled.
@MainActor
final class MachineGlanceModel: ObservableObject {
    static let shared = MachineGlanceModel()

    @Published private(set) var glance = MachineGlance.make(MenuBarReading())
    @Published private(set) var telemetry = SystemTelemetryAlerts.Sample()
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var gpuHistory: [Double] = []

    private var previousCPU: MenuBarCPUTicks?
    private var previousNetwork: SystemTelemetrySampler.NetworkCounters?
    private var alertEvaluator = SystemTelemetryAlerts.Evaluator(thresholds: .init(sustainedSamples: 3))
    private var timer: Timer?
    private var sampling = false
    private var uiSubscribers = 0
    private var backgroundAlertsActive = false
    private weak var alertTarget: TopBarModel?

    func attach(topBar: TopBarModel?) {
        if let topBar { alertTarget = topBar }
    }

    func acquireUI(topBar: TopBarModel?) {
        attach(topBar: topBar)
        uiSubscribers += 1
        reconcileTimer()
    }

    func releaseUI() {
        uiSubscribers = max(0, uiSubscribers - 1)
        reconcileTimer()
    }

    func syncBackgroundAlerts(topBar: TopBarModel?) {
        attach(topBar: topBar)
        backgroundAlertsActive = !TopBarStyle.isSnapshot
            && SettingsStore.shared.bool(SystemTelemetryAlerts.alertsSettingID)
        reconcileTimer()
    }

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
        previousCPU = nil
        previousNetwork = nil
    }

    func stopAll() {
        uiSubscribers = 0
        backgroundAlertsActive = false
        stop()
    }

    private func reconcileTimer() {
        if uiSubscribers > 0 || backgroundAlertsActive {
            start()
        } else {
            stop()
        }
    }

    func sample() {
        guard !sampling else { return }
        sampling = true
        let priorCPU = previousCPU
        let priorNet = previousNetwork
        Task.detached(priority: .utility) {
            let ticks = MenuBarMeterSampler.cpuTicks()
            let cpu = ticks.flatMap { latest in
                priorCPU.flatMap { MenuBarCPUTicks.percent(from: $0, to: latest) }
            }
            let memory = MenuBarMeterSampler.memory()
            let battery = MenuBarMeterSampler.battery()
            let gpu = SystemTelemetrySampler.gpuUtilizationPercent()
            let fan = SystemTelemetrySampler.fanRPM()
            let temp = SystemTelemetrySampler.thermalTemperatureEstimate()
            let net = SystemTelemetrySampler.networkCounters()
            let disk = SystemTelemetrySampler.diskCapacity()
            let procs = SystemTelemetrySampler.topProcesses(limit: 4)

            var downRate: Double?
            var upRate: Double?
            if let priorNet, net.timestamp > priorNet.timestamp {
                let dt = net.timestamp - priorNet.timestamp
                let deltaIn = net.bytesIn >= priorNet.bytesIn
                    ? (net.bytesIn - priorNet.bytesIn)
                    : UInt64(UInt32(truncatingIfNeeded: net.bytesIn) &- UInt32(truncatingIfNeeded: priorNet.bytesIn))
                let deltaOut = net.bytesOut >= priorNet.bytesOut
                    ? (net.bytesOut - priorNet.bytesOut)
                    : UInt64(UInt32(truncatingIfNeeded: net.bytesOut) &- UInt32(truncatingIfNeeded: priorNet.bytesOut))
                downRate = Double(deltaIn) / dt
                upRate = Double(deltaOut) / dt
            }

            let reading = MenuBarReading(
                cpuPercent: cpu,
                memoryUsedBytes: memory?.usedBytes,
                memoryTotalBytes: memory?.totalBytes,
                batteryPercent: battery.percent,
                batteryCharging: battery.charging,
                onBattery: battery.onBattery
            )
            let sample = SystemTelemetryAlerts.Sample(
                cpuPercent: cpu.map { Int($0.rounded()) },
                gpuPercent: gpu,
                fanRPM: fan,
                temperatureCelsius: temp,
                networkDownBytesPerSec: downRate,
                networkUpBytesPerSec: upRate,
                networkOnline: net.online,
                localIP: net.localIP,
                diskFreeBytes: disk?.free,
                diskTotalBytes: disk?.total,
                topProcesses: procs
            )
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.sampling = false
                if let ticks { self.previousCPU = ticks }
                self.previousNetwork = net
                self.glance = MachineGlance.make(reading)
                self.telemetry = sample
                if let cpu {
                    self.cpuHistory.append(Double(cpu) / 100)
                    if self.cpuHistory.count > 24 { self.cpuHistory.removeFirst() }
                }
                if let gpu {
                    self.gpuHistory.append(Double(gpu) / 100)
                    if self.gpuHistory.count > 24 { self.gpuHistory.removeFirst() }
                }
                let alertsEnabled = SettingsStore.shared.bool(SystemTelemetryAlerts.alertsSettingID)
                let alerts = self.alertEvaluator.evaluate(sample, enabled: alertsEnabled, at: Date())
                if !alerts.isEmpty {
                    let summary = alerts.map { "\($0.title): \($0.detail)" }.joined(separator: " · ")
                    self.alertTarget?.show(.usageAlert(summary))
                }
            }
        }
    }
}

/// Notch tab beside Usage. Off until it is switched on. Shows CPU, GPU, memory, fans, network, disk,
/// battery, and top processes with lightweight Canvas sparklines (static bars under Reduce Motion).
struct MachinePage: View {
    var topBar: TopBarModel?
    @ObservedObject private var model = MachineGlanceModel.shared

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(model.glance.title)
                        .font(TopBarStyle.label(11.5, .bold))
                        .foregroundStyle(Theme.cloudPrimary)
                    Spacer()
                    if let ip = model.telemetry.localIP {
                        Text(ip)
                            .font(TopBarStyle.label(9.5).monospacedDigit())
                            .foregroundStyle(Theme.cloudQuiet)
                    }
                }
                ForEach(model.glance.rows) { row in
                    metricRow(title: row.title, value: row.value, detail: row.detail, label: row.accessibilityLabel)
                }
                if let gpu = model.telemetry.gpuPercent {
                    metricRow(title: "GPU", value: "\(gpu)%", detail: "", label: "GPU utilization \(gpu) percent")
                }
                if let rpm = model.telemetry.fanRPM {
                    metricRow(title: "Fans", value: "\(rpm) RPM", detail: "", label: "Fan speed \(rpm) RPM")
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 6) {
                Text("NETWORK & DISK")
                    .font(TopBarStyle.label(9, .bold))
                    .foregroundStyle(Theme.cloudQuiet)
                HStack(spacing: 10) {
                    Text("↓ \(SystemTelemetryAlerts.formatRate(model.telemetry.networkDownBytesPerSec))")
                    Text("↑ \(SystemTelemetryAlerts.formatRate(model.telemetry.networkUpBytesPerSec))")
                }
                .font(TopBarStyle.label(10.5, .semibold).monospacedDigit())
                .foregroundStyle(Theme.cloudPrimary)
                if let free = model.telemetry.diskFreeBytes {
                    Text("Disk free: \(SystemTelemetryAlerts.formatBytes(free))")
                        .font(TopBarStyle.label(10).monospacedDigit())
                        .foregroundStyle(Theme.cloudSecondary)
                }
                if !model.cpuHistory.isEmpty {
                    TelemetrySparkline(values: model.cpuHistory, tint: Theme.accent)
                        .frame(height: 18)
                        .accessibilityHidden(true)
                }
                if !model.gpuHistory.isEmpty {
                    TelemetrySparkline(values: model.gpuHistory, tint: Theme.sky)
                        .frame(height: 16)
                        .accessibilityHidden(true)
                }
                if !model.telemetry.topProcesses.isEmpty {
                    Text("TOP PROCESSES")
                        .font(TopBarStyle.label(9, .bold))
                        .foregroundStyle(Theme.cloudQuiet)
                        .padding(.top, 2)
                    ForEach(model.telemetry.topProcesses.prefix(3)) { proc in
                        HStack {
                            Text(proc.name)
                                .font(TopBarStyle.label(10))
                                .foregroundStyle(Theme.cloudSecondary)
                                .lineLimit(1)
                            Spacer()
                            Text(SystemTelemetryAlerts.formatBytes(proc.memoryBytes))
                                .font(TopBarStyle.label(10).monospacedDigit())
                                .foregroundStyle(Theme.cloudQuiet)
                        }
                    }
                }
            }
            .frame(width: 210, alignment: .topLeading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            if !TopBarStyle.isSnapshot { model.acquireUI(topBar: topBar) }
        }
        .onDisappear {
            if !TopBarStyle.isSnapshot { model.releaseUI() }
        }
    }

    private func metricRow(title: String, value: String, detail: String, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(TopBarStyle.label(11, .semibold))
                .foregroundStyle(Theme.cloudPrimary)
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(value)
                    .font(TopBarStyle.label(11).monospacedDigit())
                    .foregroundStyle(Theme.cloudPrimary)
                if !detail.isEmpty {
                    Text(detail)
                        .font(TopBarStyle.label(9.5))
                        .foregroundStyle(Theme.cloudSecondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

private struct TelemetrySparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let count = values.count
            let gap: CGFloat = 2
            let barWidth = max(2, (size.width - CGFloat(count - 1) * gap) / CGFloat(count))
            for (index, raw) in values.enumerated() {
                let fraction = CGFloat(min(1, max(0.06, raw)))
                let h = fraction * size.height
                let x = CGFloat(index) * (barWidth + gap)
                let rect = CGRect(x: x, y: size.height - h, width: barWidth, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(tint.opacity(Motion.reduced ? 0.55 : 0.72)))
            }
        }
    }
}

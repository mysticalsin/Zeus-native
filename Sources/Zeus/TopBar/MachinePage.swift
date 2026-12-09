import SwiftUI
import ZeusCore

/// Samples CPU, GPU, memory + pressure, AppleSMC temperature & multi-fan sensors, battery health/watts/time,
/// network throughput + session totals, disk free, and CPU/memory top processes off MainActor.
/// Feeds the Rust `RustTelemetryRing` (60-sample history + session accumulators) and `RustAlertEngine`
/// (configurable thresholds for CPU, GPU, fans, temperature, memory pressure, low disk, and network drop).
@MainActor
final class MachineGlanceModel: ObservableObject {
    static let shared = MachineGlanceModel()

    enum ProcessSort: String, CaseIterable, Identifiable {
        case cpu = "CPU"
        case memory = "Memory"
        case energy = "Energy"
        var id: String { rawValue }
    }

    @Published private(set) var glance = MachineGlance.make(MenuBarReading())
    @Published private(set) var telemetry = SystemTelemetryAlerts.Sample()
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var gpuHistory: [Double] = []
    @Published private(set) var memoryHistory: [Double] = []
    @Published private(set) var tempHistory: [Double] = []
    @Published private(set) var netDownHistory: [Double] = []
    @Published private(set) var speedTestResult: SystemTelemetrySampler.SpeedTestResult?
    @Published private(set) var speedTestRunning = false
    @Published var processSort: ProcessSort = .cpu

    private let ring = RustTelemetryRing()
    private let alertEngine = RustAlertEngine()
    private var batteryAlertEvaluator = SystemTelemetryAlerts.Evaluator()
    private var previousCPU: MenuBarCPUTicks?
    private var previousCoreTicks: [SystemTelemetrySampler.PerCoreTicks] = []
    private var previousNetwork: SystemTelemetrySampler.NetworkCounters?
    private var previousDiskIO: SystemTelemetrySampler.DiskIOCounters?
    private var previousProcessCPUTimes: [pid_t: UInt64] = [:]
    private var previousSampleUptime: TimeInterval = 0
    private var timer: Timer?
    private var sampling = false
    private var uiSubscribers = 0
    private var backgroundAlertsActive = false
    private weak var alertTarget: TopBarModel?

    var sortedProcesses: [SystemTelemetryAlerts.ProcessSummary] {
        let procs = telemetry.topProcesses
        switch processSort {
        case .cpu:
            return procs.sorted { ($0.cpuPercent, $0.memoryBytes) > ($1.cpuPercent, $1.memoryBytes) }
        case .memory:
            return procs.sorted { ($0.memoryBytes, $0.cpuPercent) > ($1.memoryBytes, $1.cpuPercent) }
        case .energy:
            // Energy impact combines weighted CPU time and resident memory footprint.
            return procs.sorted { lhs, rhs in
                let lScore = lhs.cpuPercent * 2.0 + Double(lhs.memoryBytes) / 536_870_912.0
                let rScore = rhs.cpuPercent * 2.0 + Double(rhs.memoryBytes) / 536_870_912.0
                return lScore > rScore
            }
        }
    }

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
        syncAlertThresholds()
        reconcileTimer()
    }

    func resetNetworkSession() {
        ring.resetSession()
        telemetry.networkSessionDownBytes = 0
        telemetry.networkSessionUpBytes = 0
    }

    func runSpeedTest() {
        guard !TopBarStyle.isSnapshot, !speedTestRunning else { return }
        speedTestRunning = true
        Task { @MainActor [weak self] in
            let result = await SystemTelemetrySampler.runSpeedTest()
            guard let self else { return }
            self.speedTestRunning = false
            if let result {
                self.speedTestResult = result
            }
        }
    }

    func start() {
        syncAlertThresholds()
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
        previousCoreTicks.removeAll()
        previousNetwork = nil
        previousDiskIO = nil
        previousProcessCPUTimes.removeAll()
        previousSampleUptime = 0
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

    private func syncAlertThresholds() {
        let store = SettingsStore.shared
        let thresholds = SystemTelemetryAlerts.Thresholds(
            cpuPercent: SystemTelemetryAlerts.parsePercent(store.string(SystemTelemetryAlerts.cpuThresholdSettingID), fallback: 92),
            gpuPercent: SystemTelemetryAlerts.parsePercent(store.string(SystemTelemetryAlerts.gpuThresholdSettingID), fallback: 92),
            fanRPM: 5200,
            temperatureCelsius: SystemTelemetryAlerts.parseTemperatureC(store.string(SystemTelemetryAlerts.tempThresholdSettingID), fallback: 95),
            batteryTempCelsius: SystemTelemetryAlerts.parseBatteryTempC(store.string(SystemTelemetryAlerts.batteryTempThresholdSettingID)),
            memoryPercent: SystemTelemetryAlerts.parsePercent(store.string(SystemTelemetryAlerts.memoryThresholdSettingID), fallback: 90),
            diskLowBytes: SystemTelemetryAlerts.parseDiskLowBytes(store.string(SystemTelemetryAlerts.diskLowGBSettingID)),
            cooldownSeconds: 300,
            sustainedSamples: 3
        )
        alertEngine.setThresholds(thresholds)
        batteryAlertEvaluator.thresholds = thresholds
    }

    func sample() {
        guard !sampling else { return }
        sampling = true
        let priorCPU = previousCPU
        let priorCores = previousCoreTicks
        let priorNet = previousNetwork
        let priorDiskIO = previousDiskIO
        let priorProcs = previousProcessCPUTimes
        let excludedVolumes = SettingsStore.shared.string(SystemTelemetryAlerts.excludedDiskVolumesSettingID)
        let nowUptime = ProcessInfo.processInfo.systemUptime
        let elapsed = previousSampleUptime > 0 ? max(0, nowUptime - previousSampleUptime) : 0
        Task.detached(priority: .utility) { [weak self] in
            let ticks = MenuBarMeterSampler.cpuTicks()
            let cpu = ticks.flatMap { latest in
                priorCPU.flatMap { MenuBarCPUTicks.percent(from: $0, to: latest) }
            }
            let coreTicks = SystemTelemetrySampler.perCoreCPUTicks()
            let perCore = SystemTelemetrySampler.perCoreCPUPercents(from: priorCores, to: coreTicks)
            let memory = MenuBarMeterSampler.memory()
            let memPct: Int? = memory.flatMap { m in
                guard m.totalBytes > 0 else { return nil }
                return min(100, max(0, Int((Double(m.usedBytes) / Double(m.totalBytes) * 100.0).rounded())))
            }
            let memPressure = SystemTelemetrySampler.memoryPressureLevel()
            let swap = SystemTelemetrySampler.swapUsage()
            let battery = MenuBarMeterSampler.battery()
            let batteryHealth = SystemTelemetrySampler.batteryHealth()
            let gpu = SystemTelemetrySampler.gpuUtilizationPercent()
            let fans = SystemTelemetrySampler.fanReadings()
            let fanRPM = fans.map(\.currentRPM).max() ?? SystemTelemetrySampler.fanRPM()
            let temps = SystemTelemetrySampler.detailedTemperatures()
            let temp = temps.hottest ?? SystemTelemetrySampler.thermalTemperatureEstimate()
            let net = SystemTelemetrySampler.networkCounters()
            let disk = SystemTelemetrySampler.diskCapacity()
            let volumes = SystemTelemetrySampler.mountedDiskVolumes(excludedRaw: excludedVolumes)
            let diskIO = SystemTelemetrySampler.diskIOCounters()
            let procSnap = SystemTelemetrySampler.topProcesses(
                limit: 5,
                previousCPUTimes: priorProcs,
                elapsedSeconds: elapsed
            )

            var downRate: Double?
            var upRate: Double?
            var deltaDownBytes: UInt64 = 0
            var deltaUpBytes: UInt64 = 0
            if let priorNet, net.timestamp > priorNet.timestamp {
                let dt = net.timestamp - priorNet.timestamp
                deltaDownBytes = net.bytesIn >= priorNet.bytesIn
                    ? (net.bytesIn - priorNet.bytesIn)
                    : UInt64(UInt32(truncatingIfNeeded: net.bytesIn) &- UInt32(truncatingIfNeeded: priorNet.bytesIn))
                deltaUpBytes = net.bytesOut >= priorNet.bytesOut
                    ? (net.bytesOut - priorNet.bytesOut)
                    : UInt64(UInt32(truncatingIfNeeded: net.bytesOut) &- UInt32(truncatingIfNeeded: priorNet.bytesOut))
                downRate = Double(deltaDownBytes) / dt
                upRate = Double(deltaUpBytes) / dt
            }

            var diskReadRate: Double?
            var diskWriteRate: Double?
            if let priorDiskIO, diskIO.timestamp > priorDiskIO.timestamp {
                let dt = diskIO.timestamp - priorDiskIO.timestamp
                let dR = diskIO.bytesRead >= priorDiskIO.bytesRead ? (diskIO.bytesRead - priorDiskIO.bytesRead) : 0
                let dW = diskIO.bytesWritten >= priorDiskIO.bytesWritten ? (diskIO.bytesWritten - priorDiskIO.bytesWritten) : 0
                diskReadRate = Double(dR) / dt
                diskWriteRate = Double(dW) / dt
            }

            let reading = MenuBarReading(
                cpuPercent: cpu,
                memoryUsedBytes: memory?.usedBytes,
                memoryTotalBytes: memory?.totalBytes,
                batteryPercent: battery.percent,
                batteryCharging: battery.charging,
                onBattery: battery.onBattery
            )
            let baseSample = SystemTelemetryAlerts.Sample(
                cpuPercent: cpu.map { Int($0.rounded()) },
                perCoreCPU: perCore,
                gpuPercent: gpu,
                fanRPM: fanRPM,
                fans: fans,
                temperatureCelsius: temp,
                cpuTemperatureCelsius: temps.cpu,
                gpuTemperatureCelsius: temps.gpu,
                batteryTemperatureCelsius: batteryHealth.temperatureCelsius,
                memoryPercent: memPct,
                memoryPressureLevel: memPressure,
                swapUsedBytes: swap?.used,
                swapTotalBytes: swap?.total,
                networkDownBytesPerSec: downRate,
                networkUpBytesPerSec: upRate,
                networkInterface: net.interfaceName,
                networkOnline: net.online,
                localIP: net.localIP,
                diskFreeBytes: disk?.free,
                diskTotalBytes: disk?.total,
                diskVolumes: volumes,
                diskReadBytesPerSec: diskReadRate,
                diskWriteBytesPerSec: diskWriteRate,
                batteryHealth: batteryHealth,
                topProcesses: procSnap.processes
            )
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.sampling = false
                if let ticks { self.previousCPU = ticks }
                self.previousCoreTicks = coreTicks
                self.previousNetwork = net
                self.previousDiskIO = diskIO
                self.previousProcessCPUTimes = procSnap.cpuTimes
                self.previousSampleUptime = nowUptime

                self.ring.push(
                    cpuPercent: cpu,
                    gpuPercent: gpu.map(Double.init),
                    memoryPercent: memPct.map(Double.init),
                    temperatureC: temp,
                    fanRPM: fanRPM.map(Double.init),
                    netDownBPS: downRate,
                    netUpBPS: upRate,
                    deltaDownBytes: deltaDownBytes,
                    deltaUpBytes: deltaUpBytes
                )

                var sample = baseSample
                sample.networkSessionDownBytes = self.ring.sessionDownBytes
                sample.networkSessionUpBytes = self.ring.sessionUpBytes

                self.glance = MachineGlance.make(reading)
                self.telemetry = sample
                self.cpuHistory = self.ring.history(.cpu, maxCount: 60).map { $0 / 100.0 }
                self.gpuHistory = self.ring.history(.gpu, maxCount: 60).map { $0 / 100.0 }
                self.memoryHistory = self.ring.history(.memory, maxCount: 60).map { $0 / 100.0 }
                self.tempHistory = self.ring.history(.temperature, maxCount: 60).map { min(1.0, max(0.0, ($0 - 25.0) / 80.0)) }
                let rawNet = self.ring.history(.netDown, maxCount: 60)
                let netPeak = max(rawNet.max() ?? 1.0, 1024.0)
                self.netDownHistory = rawNet.map { min(1.0, $0 / netPeak) }

                let alertsEnabled = SettingsStore.shared.bool(SystemTelemetryAlerts.alertsSettingID)
                self.syncAlertThresholds()
                var alerts = self.alertEngine.evaluate(sample, enabled: alertsEnabled, nowUptime: nowUptime)
                let batOnlySample = SystemTelemetryAlerts.Sample(
                    batteryTemperatureCelsius: sample.batteryTemperatureCelsius,
                    batteryHealth: sample.batteryHealth
                )
                let batAlerts = self.batteryAlertEvaluator.evaluate(batOnlySample, enabled: alertsEnabled, at: Date())
                    .filter { $0.kind == .highBatteryThermal }
                alerts.append(contentsOf: batAlerts)
                if !alerts.isEmpty {
                    let summary = alerts.map { "\($0.title): \($0.detail)" }.joined(separator: " · ")
                    self.alertTarget?.show(.usageAlert(summary))
                }
            }
        }
    }
}

/// Notch tab beside Usage. Shows CPU (with per-core bars), GPU, memory + pressure + swap,
/// split CPU/GPU/battery temperatures, multi-fan RPM, battery health/watts/time, network live rate
/// + session totals + sparkline + on-demand speed test, multi-volume disks + R/W rates,
/// Connected Devices drawer, Displays drawer, and Processes launcher.
struct MachinePage: View {
    private enum SubPanel {
        case overview
        case displays
        case devices
    }

    var topBar: TopBarModel?
    @ObservedObject private var model = MachineGlanceModel.shared
    private var devicesSampler: ConnectedDevicesSampler { .shared }
    @State private var subPanel: SubPanel = .overview

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if subPanel == .displays {
                HStack(spacing: 6) {
                    Text("Displays")
                        .font(TopBarStyle.label(11.5, .bold))
                        .foregroundStyle(Theme.cloudPrimary)
                    Spacer()
                    Button("Back to Machine") { subPanel = .overview }
                        .buttonStyle(PressableStyle())
                        .font(TopBarStyle.label(9.5, .semibold))
                        .foregroundStyle(Theme.accent)
                }
                ScrollView(.vertical, showsIndicators: false) {
                    DisplayDeskControlsCard(darkSurface: true)
                }
            } else if subPanel == .devices {
                HStack(spacing: 6) {
                    Text("Connected Devices")
                        .font(TopBarStyle.label(11.5, .bold))
                        .foregroundStyle(Theme.cloudPrimary)
                    Spacer()
                    Button("Refresh") { devicesSampler.refresh() }
                        .buttonStyle(PressableStyle())
                        .font(TopBarStyle.label(9.5, .semibold))
                        .foregroundStyle(Theme.cloudSecondary)
                    Button("Back") { subPanel = .overview }
                        .buttonStyle(PressableStyle())
                        .font(TopBarStyle.label(9.5, .semibold))
                        .foregroundStyle(Theme.accent)
                }
                if devicesSampler.devices.isEmpty {
                    Text("No external Bluetooth, USB, Thunderbolt, or audio devices detected.")
                        .font(TopBarStyle.label(10.5))
                        .foregroundStyle(Theme.cloudQuiet)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(devicesSampler.devices) { device in
                                HStack(spacing: 8) {
                                    Image(systemName: device.kind.symbol)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                        .frame(width: 16)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(device.name)
                                            .font(TopBarStyle.label(11, .medium))
                                            .foregroundStyle(Theme.cloudPrimary)
                                            .lineLimit(1)
                                        Text(device.kind.rawValue + (device.vendor.map { " · \($0)" } ?? ""))
                                            .font(TopBarStyle.label(9))
                                            .foregroundStyle(Theme.cloudQuiet)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if let pct = device.batteryPercent {
                                        Text("\(pct)%")
                                            .font(TopBarStyle.label(10.5, .semibold).monospacedDigit())
                                            .foregroundStyle(pct <= 20 ? Theme.ember : Theme.cloudPrimary)
                                    } else if let details = device.details {
                                        Text(details)
                                            .font(TopBarStyle.label(9.5))
                                            .foregroundStyle(Theme.cloudQuiet)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.05)))
                            }
                        }
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(model.glance.title)
                                .font(TopBarStyle.label(11.5, .bold))
                                .foregroundStyle(Theme.cloudPrimary)
                            Button("Displays") { subPanel = .displays }
                                .buttonStyle(PressableStyle())
                                .font(TopBarStyle.label(9, .semibold))
                                .foregroundStyle(Theme.accent)
                                .accessibilityLabel("Open display brightness and shade controls")
                            if !TopBarStyle.isSnapshot {
                                Button("Devices") {
                                    devicesSampler.refresh()
                                    subPanel = .devices
                                }
                                .buttonStyle(PressableStyle())
                                .font(TopBarStyle.label(9, .semibold))
                                .foregroundStyle(Theme.cloudSecondary)
                                .accessibilityLabel("Open connected devices list")
                            }
                            Spacer()
                            if let ip = model.telemetry.localIP {
                                Text(model.telemetry.networkInterface.map { "\($0) · \(ip)" } ?? ip)
                                    .font(TopBarStyle.label(9.5).monospacedDigit())
                                    .foregroundStyle(Theme.cloudQuiet)
                            }
                        }
                        ForEach(model.glance.rows) { row in
                            let detail: String = {
                                if row.title == "Memory" {
                                    var parts: [String] = []
                                    if !pressureWord.isEmpty { parts.append(pressureWord) }
                                    if let swapUsed = model.telemetry.swapUsedBytes, swapUsed > 0 {
                                        parts.append("Swap \(SystemTelemetryAlerts.formatBytes(swapUsed))")
                                    }
                                    return parts.isEmpty ? row.detail : parts.joined(separator: " · ")
                                }
                                return row.detail
                            }()
                            metricRow(title: row.title, value: row.value, detail: detail, label: row.accessibilityLabel)
                        }
                        if !model.telemetry.perCoreCPU.isEmpty {
                            TelemetrySparkline(values: model.telemetry.perCoreCPU.map { $0 / 100.0 }, tint: Theme.accent)
                                .frame(height: 10)
                                .accessibilityHidden(true)
                        }
                        if let gpu = model.telemetry.gpuPercent {
                            metricRow(title: "GPU", value: "\(gpu)%", detail: "", label: "GPU utilization \(gpu) percent")
                        }
                        if let tempLine = temperatureLine {
                            metricRow(title: "Temp", value: tempLine, detail: "", label: "Temperatures \(tempLine)")
                        }
                        if !model.telemetry.fans.isEmpty {
                            let text = model.telemetry.fans.map { "\($0.currentRPM)" }.joined(separator: " / ") + " RPM"
                            metricRow(title: "Fans", value: text, detail: "", label: "Fans \(text)")
                        } else if let rpm = model.telemetry.fanRPM {
                            metricRow(title: "Fans", value: "\(rpm) RPM", detail: "", label: "Fan speed \(rpm) RPM")
                        }
                        if let batteryLine = batteryHealthSummary {
                            Text(batteryLine)
                                .font(TopBarStyle.label(9.5).monospacedDigit())
                                .foregroundStyle(Theme.cloudQuiet)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text("NETWORK & DISK")
                                .font(TopBarStyle.label(9, .bold))
                                .foregroundStyle(Theme.cloudQuiet)
                            Spacer()
                            Button(model.speedTestRunning ? "Testing..." : "Speed test") {
                                model.runSpeedTest()
                            }
                            .buttonStyle(PressableStyle())
                            .disabled(model.speedTestRunning)
                            .font(TopBarStyle.label(9, .semibold))
                            .foregroundStyle(Theme.cloudSecondary)
                            .accessibilityLabel("Run network speed test")
                        }
                        HStack(spacing: 10) {
                            Text("↓ \(SystemTelemetryAlerts.formatRate(model.telemetry.networkDownBytesPerSec))")
                            Text("↑ \(SystemTelemetryAlerts.formatRate(model.telemetry.networkUpBytesPerSec))")
                        }
                        .font(TopBarStyle.label(10.5, .semibold).monospacedDigit())
                        .foregroundStyle(Theme.cloudPrimary)

                        HStack(spacing: 6) {
                            Text("Session ↓ \(SystemTelemetryAlerts.formatBytes(model.telemetry.networkSessionDownBytes)) ↑ \(SystemTelemetryAlerts.formatBytes(model.telemetry.networkSessionUpBytes))")
                                .font(TopBarStyle.label(9).monospacedDigit())
                                .foregroundStyle(Theme.cloudQuiet)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Button("Reset") { model.resetNetworkSession() }
                                .buttonStyle(.plain)
                                .font(TopBarStyle.label(9, .semibold))
                                .foregroundStyle(Theme.cloudQuiet)
                                .accessibilityLabel("Reset network session totals")
                        }

                        if let st = model.speedTestResult {
                            let rpmText = st.responsivenessRPM.map { " · \($0) RPM" } ?? ""
                            Text(String(format: "Test: ↓ %.0f / ↑ %.0f Mbps%@", st.downloadMbps, st.uploadMbps, rpmText))
                                .font(TopBarStyle.label(9.5, .semibold).monospacedDigit())
                                .foregroundStyle(Theme.accent)
                                .lineLimit(1)
                        }

                        if !model.telemetry.diskVolumes.isEmpty {
                            let volSummary = model.telemetry.diskVolumes.prefix(2)
                                .map { "\($0.name): \(SystemTelemetryAlerts.formatBytes($0.freeBytes))" }
                                .joined(separator: " · ")
                            Text(volSummary)
                                .font(TopBarStyle.label(9.5).monospacedDigit())
                                .foregroundStyle(Theme.cloudSecondary)
                                .lineLimit(1)
                        } else if let free = model.telemetry.diskFreeBytes {
                            Text("Disk free: \(SystemTelemetryAlerts.formatBytes(free))")
                                .font(TopBarStyle.label(10).monospacedDigit())
                                .foregroundStyle(Theme.cloudSecondary)
                        }

                        if let r = model.telemetry.diskReadBytesPerSec, let w = model.telemetry.diskWriteBytesPerSec, (r > 512 || w > 512) {
                            Text("Disk R \(SystemTelemetryAlerts.formatRate(r)) · W \(SystemTelemetryAlerts.formatRate(w))")
                                .font(TopBarStyle.label(9).monospacedDigit())
                                .foregroundStyle(Theme.cloudQuiet)
                                .lineLimit(1)
                        }

                        HStack(spacing: 4) {
                            if !model.cpuHistory.isEmpty {
                                TelemetrySparkline(values: model.cpuHistory, tint: Theme.accent)
                                    .frame(height: 14)
                                    .accessibilityHidden(true)
                            }
                            if !model.gpuHistory.isEmpty {
                                TelemetrySparkline(values: model.gpuHistory, tint: Theme.sky)
                                    .frame(height: 14)
                                    .accessibilityHidden(true)
                            }
                            if !model.netDownHistory.isEmpty {
                                TelemetrySparkline(values: model.netDownHistory, tint: Theme.leaf)
                                    .frame(height: 14)
                                    .accessibilityHidden(true)
                            }
                        }

                        if !model.telemetry.topProcesses.isEmpty {
                            HStack(spacing: 6) {
                                Text("PROCESSES")
                                    .font(TopBarStyle.label(9, .bold))
                                    .foregroundStyle(Theme.cloudQuiet)
                                if !TopBarStyle.isSnapshot {
                                    Button("Kill...") {
                                        MaintenanceController.shared.openWindow(tab: .processes)
                                    }
                                    .buttonStyle(.plain)
                                    .font(TopBarStyle.label(8.5, .semibold))
                                    .foregroundStyle(Theme.accent)
                                }
                                Spacer()
                                ForEach(MachineGlanceModel.ProcessSort.allCases) { sort in
                                    Button(sort.rawValue) {
                                        model.processSort = sort
                                    }
                                    .buttonStyle(.plain)
                                    .font(TopBarStyle.label(8.5, model.processSort == sort ? .bold : .medium))
                                    .foregroundStyle(model.processSort == sort ? Theme.accent : Theme.cloudQuiet)
                                }
                            }
                            .padding(.top, 2)
                            ForEach(model.sortedProcesses.prefix(3)) { proc in
                                HStack {
                                    Text(proc.name)
                                        .font(TopBarStyle.label(10))
                                        .foregroundStyle(Theme.cloudSecondary)
                                        .lineLimit(1)
                                    Spacer()
                                    if model.processSort == .memory {
                                        Text(SystemTelemetryAlerts.formatBytes(proc.memoryBytes))
                                            .font(TopBarStyle.label(10).monospacedDigit())
                                            .foregroundStyle(Theme.cloudQuiet)
                                    } else {
                                        Text(String(format: "%.0f%% · %@", proc.cpuPercent, SystemTelemetryAlerts.formatBytes(proc.memoryBytes)))
                                            .font(TopBarStyle.label(9.5).monospacedDigit())
                                            .foregroundStyle(Theme.cloudQuiet)
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: 228, alignment: .topLeading)
                }
            }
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

    private var temperatureLine: String? {
        var parts: [String] = []
        if let cpuT = model.telemetry.cpuTemperatureCelsius {
            parts.append("CPU \(Int(cpuT.rounded()))°")
        }
        if let gpuT = model.telemetry.gpuTemperatureCelsius {
            parts.append("GPU \(Int(gpuT.rounded()))°")
        }
        if let batT = model.telemetry.batteryTemperatureCelsius ?? model.telemetry.batteryHealth.temperatureCelsius {
            parts.append("Bat \(Int(batT.rounded()))°")
        }
        if parts.isEmpty, let temp = model.telemetry.temperatureCelsius {
            return "\(Int(temp.rounded()))°C"
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var pressureWord: String {
        switch model.telemetry.memoryPressureLevel {
        case 4: "Memory critical"
        case 2: "Memory warn"
        default: ""
        }
    }

    private var batteryHealthSummary: String? {
        let bh = model.telemetry.batteryHealth
        var parts: [String] = []
        if let time = SystemTelemetryAlerts.formatMinutesRemaining(bh.minutesRemaining) {
            parts.append(time)
        }
        if let watts = bh.powerWatts {
            parts.append(String(format: "%.1fW", watts))
        }
        if let cap = bh.maxCapacityPercent {
            parts.append("Health \(cap)%")
        }
        if let cycles = bh.cycleCount {
            parts.append("\(cycles) cycles")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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
        let alpha = Motion.reduced ? 0.55 : 0.72
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let count = values.count
            let gap: CGFloat = 1.5
            let barWidth = max(1.5, (size.width - CGFloat(count - 1) * gap) / CGFloat(count))
            for (index, raw) in values.enumerated() {
                let fraction = CGFloat(min(1, max(0.06, raw)))
                let h = fraction * size.height
                let x = CGFloat(index) * (barWidth + gap)
                let rect = CGRect(x: x, y: size.height - h, width: barWidth, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(tint.opacity(alpha)))
            }
        }
    }
}

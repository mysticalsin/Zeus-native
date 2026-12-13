import Foundation

/// Pure telemetry model and alert policy for GPU, fans, network, disk, load, and top processes.
///
/// Alerts stay off until enabled (`machine.alerts` default false) and use per-kind cooldowns
/// so brief spikes never spam the notch.
public enum SystemTelemetryAlerts {
    public static let alertsSettingID = "machine.alerts"
    public static let cpuThresholdSettingID = "machine.alertCPUThreshold"
    public static let gpuThresholdSettingID = "machine.alertGPUThreshold"
    public static let memoryThresholdSettingID = "machine.alertMemoryThreshold"
    public static let tempThresholdSettingID = "machine.alertTempThreshold"
    public static let batteryTempThresholdSettingID = "machine.alertBatteryTempThreshold"
    public static let diskLowGBSettingID = "machine.alertDiskLowGB"
    public static let excludedDiskVolumesSettingID = "machine.excludedDiskVolumes"

    public static let cpuThresholdChoices: [String] = ["80%", "85%", "90%", "92%", "95%"]
    public static let gpuThresholdChoices: [String] = ["80%", "85%", "90%", "92%", "95%"]
    public static let memoryThresholdChoices: [String] = ["80%", "85%", "90%", "95%"]
    public static let tempThresholdChoices: [String] = ["85°C", "90°C", "95°C", "100°C"]
    public static let batteryTempThresholdChoices: [String] = ["40°C", "43°C", "45°C", "48°C", "Off"]
    public static let diskLowGBChoices: [String] = ["5 GB", "10 GB", "20 GB", "50 GB", "Off"]

    public struct DiskVolume: Equatable, Sendable, Identifiable {
        public var id: String { mountPath }
        public var name: String
        public var mountPath: String
        public var freeBytes: UInt64
        public var totalBytes: UInt64
        public var isInternal: Bool

        public init(
            name: String,
            mountPath: String,
            freeBytes: UInt64,
            totalBytes: UInt64,
            isInternal: Bool = true
        ) {
            self.name = name
            self.mountPath = mountPath
            self.freeBytes = freeBytes
            self.totalBytes = totalBytes
            self.isInternal = isInternal
        }

        public var usedFraction: Double {
            guard totalBytes > 0 else { return 0 }
            let used = totalBytes >= freeBytes ? (totalBytes - freeBytes) : 0
            return min(1.0, max(0.0, Double(used) / Double(totalBytes)))
        }
    }

    public static func parseExcludedVolumes(_ raw: String) -> Set<String> {
        Set(
            raw.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "\n" })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
    }

    public static func filterVolumes(_ volumes: [DiskVolume], excludedRaw: String) -> [DiskVolume] {
        let excluded = parseExcludedVolumes(excludedRaw)
        guard !excluded.isEmpty else { return volumes }
        return volumes.filter { vol in
            !excluded.contains(vol.name.lowercased()) && !excluded.contains(vol.mountPath.lowercased())
        }
    }

    public struct ProcessSummary: Equatable, Sendable, Identifiable {
        public var id: Int32 { pid }
        public var pid: Int32
        public var name: String
        public var memoryBytes: UInt64
        public var cpuPercent: Double

        public init(pid: Int32, name: String, memoryBytes: UInt64, cpuPercent: Double = 0) {
            self.pid = pid
            self.name = name
            self.memoryBytes = memoryBytes
            self.cpuPercent = cpuPercent
        }
    }

    public struct BatteryHealth: Equatable, Sendable {
        public var cycleCount: Int?
        public var maxCapacityPercent: Int?
        public var powerWatts: Double?
        public var minutesRemaining: Int?
        public var condition: String?
        public var temperatureCelsius: Double?

        public init(
            cycleCount: Int? = nil,
            maxCapacityPercent: Int? = nil,
            powerWatts: Double? = nil,
            minutesRemaining: Int? = nil,
            condition: String? = nil,
            temperatureCelsius: Double? = nil
        ) {
            self.cycleCount = cycleCount
            self.maxCapacityPercent = maxCapacityPercent
            self.powerWatts = powerWatts
            self.minutesRemaining = minutesRemaining
            self.condition = condition
            self.temperatureCelsius = temperatureCelsius
        }
    }

    public struct Sample: Equatable, Sendable {
        public var cpuPercent: Int?
        public var perCoreCPU: [Double]
        public var gpuPercent: Int?
        public var fanRPM: Int?
        public var fans: [FanControlPolicy.FanReading]
        public var temperatureCelsius: Double?
        public var cpuTemperatureCelsius: Double?
        public var gpuTemperatureCelsius: Double?
        public var batteryTemperatureCelsius: Double?
        public var memoryPercent: Int?
        public var memoryPressureLevel: Int
        public var swapUsedBytes: UInt64?
        public var swapTotalBytes: UInt64?
        public var networkDownBytesPerSec: Double?
        public var networkUpBytesPerSec: Double?
        public var networkSessionDownBytes: UInt64
        public var networkSessionUpBytes: UInt64
        public var networkInterface: String?
        public var networkOnline: Bool
        public var localIP: String?
        public var diskFreeBytes: UInt64?
        public var diskTotalBytes: UInt64?
        public var diskVolumes: [DiskVolume]
        public var diskReadBytesPerSec: Double?
        public var diskWriteBytesPerSec: Double?
        public var batteryHealth: BatteryHealth
        public var topProcesses: [ProcessSummary]

        public init(
            cpuPercent: Int? = nil,
            perCoreCPU: [Double] = [],
            gpuPercent: Int? = nil,
            fanRPM: Int? = nil,
            fans: [FanControlPolicy.FanReading] = [],
            temperatureCelsius: Double? = nil,
            cpuTemperatureCelsius: Double? = nil,
            gpuTemperatureCelsius: Double? = nil,
            batteryTemperatureCelsius: Double? = nil,
            memoryPercent: Int? = nil,
            memoryPressureLevel: Int = 1,
            swapUsedBytes: UInt64? = nil,
            swapTotalBytes: UInt64? = nil,
            networkDownBytesPerSec: Double? = nil,
            networkUpBytesPerSec: Double? = nil,
            networkSessionDownBytes: UInt64 = 0,
            networkSessionUpBytes: UInt64 = 0,
            networkInterface: String? = nil,
            networkOnline: Bool = true,
            localIP: String? = nil,
            diskFreeBytes: UInt64? = nil,
            diskTotalBytes: UInt64? = nil,
            diskVolumes: [DiskVolume] = [],
            diskReadBytesPerSec: Double? = nil,
            diskWriteBytesPerSec: Double? = nil,
            batteryHealth: BatteryHealth = BatteryHealth(),
            topProcesses: [ProcessSummary] = []
        ) {
            self.cpuPercent = cpuPercent
            self.perCoreCPU = perCoreCPU
            self.gpuPercent = gpuPercent
            self.fanRPM = fanRPM
            self.fans = fans
            self.temperatureCelsius = temperatureCelsius
            self.cpuTemperatureCelsius = cpuTemperatureCelsius
            self.gpuTemperatureCelsius = gpuTemperatureCelsius
            self.batteryTemperatureCelsius = batteryTemperatureCelsius
            self.memoryPercent = memoryPercent
            self.memoryPressureLevel = memoryPressureLevel
            self.swapUsedBytes = swapUsedBytes
            self.swapTotalBytes = swapTotalBytes
            self.networkDownBytesPerSec = networkDownBytesPerSec
            self.networkUpBytesPerSec = networkUpBytesPerSec
            self.networkSessionDownBytes = networkSessionDownBytes
            self.networkSessionUpBytes = networkSessionUpBytes
            self.networkInterface = networkInterface
            self.networkOnline = networkOnline
            self.localIP = localIP
            self.diskFreeBytes = diskFreeBytes
            self.diskTotalBytes = diskTotalBytes
            self.diskVolumes = diskVolumes
            self.diskReadBytesPerSec = diskReadBytesPerSec
            self.diskWriteBytesPerSec = diskWriteBytesPerSec
            self.batteryHealth = batteryHealth
            self.topProcesses = topProcesses
        }
    }

    public enum AlertKind: String, Equatable, Hashable, Sendable {
        case highCPU
        case highGPU
        case highFan
        case highThermal
        case highBatteryThermal
        case networkOffline
        case highMemoryPressure
        case lowDiskSpace
    }

    public struct Alert: Equatable, Sendable {
        public var kind: AlertKind
        public var title: String
        public var detail: String

        public init(kind: AlertKind, title: String, detail: String) {
            self.kind = kind
            self.title = title
            self.detail = detail
        }
    }

    public struct Thresholds: Equatable, Sendable {
        public var cpuPercent: Int
        public var gpuPercent: Int
        public var fanRPM: Int
        public var temperatureCelsius: Double
        public var batteryTempCelsius: Double?
        public var memoryPercent: Int
        public var diskLowBytes: UInt64
        public var cooldownSeconds: TimeInterval
        public var sustainedSamples: Int

        public init(
            cpuPercent: Int = 92,
            gpuPercent: Int = 92,
            fanRPM: Int = 5200,
            temperatureCelsius: Double = 95,
            batteryTempCelsius: Double? = nil,
            memoryPercent: Int = 90,
            diskLowBytes: UInt64 = 10 * 1_073_741_824,
            cooldownSeconds: TimeInterval = 300,
            sustainedSamples: Int = 1
        ) {
            self.cpuPercent = cpuPercent
            self.gpuPercent = gpuPercent
            self.fanRPM = fanRPM
            self.temperatureCelsius = temperatureCelsius
            self.batteryTempCelsius = batteryTempCelsius
            self.memoryPercent = memoryPercent
            self.diskLowBytes = diskLowBytes
            self.cooldownSeconds = cooldownSeconds
            self.sustainedSamples = max(1, sustainedSamples)
        }

        public static let standard = Thresholds()
    }

    public static func parsePercent(_ raw: String, fallback: Int) -> Int {
        let digits = raw.filter(\.isNumber)
        guard let v = Int(digits), v >= 50, v <= 100 else { return fallback }
        return v
    }

    public static func parseTemperatureC(_ raw: String, fallback: Double) -> Double {
        let digits = raw.filter(\.isNumber)
        guard let v = Double(digits), v >= 65, v <= 110 else { return fallback }
        return v
    }

    public static func parseBatteryTempC(_ raw: String) -> Double? {
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "off" { return nil }
        let digits = raw.filter(\.isNumber)
        guard let v = Double(digits), v >= 35, v <= 60 else { return 45 }
        return v
    }

    public static func parseDiskLowBytes(_ raw: String) -> UInt64 {
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "off" { return 0 }
        let digits = raw.filter(\.isNumber)
        guard let gb = UInt64(digits), gb > 0, gb <= 500 else { return 10 * 1_073_741_824 }
        return gb * 1_073_741_824
    }

    public static func formatMinutesRemaining(_ minutes: Int?) -> String? {
        guard let minutes, minutes > 0, minutes < 72 * 60 else { return nil }
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    public struct Evaluator: Equatable, Sendable {
        public var thresholds: Thresholds
        private var lastFired: [AlertKind: Date] = [:]
        private var streaks: [AlertKind: Int] = [:]
        private var wasOnline = true

        public init(thresholds: Thresholds = .standard) {
            self.thresholds = thresholds
        }

        public mutating func evaluate(
            _ sample: Sample,
            enabled: Bool,
            at now: Date
        ) -> [Alert] {
            defer { wasOnline = sample.networkOnline }
            guard enabled else {
                streaks.removeAll()
                return []
            }
            var emitted: [Alert] = []

            if recordStreak(.highCPU, exceeded: sample.cpuPercent.map { $0 >= thresholds.cpuPercent } ?? false),
               let cpu = sample.cpuPercent, canFire(.highCPU, at: now) {
                lastFired[.highCPU] = now
                emitted.append(Alert(kind: .highCPU, title: "High CPU load", detail: "\(cpu)%"))
            }
            if recordStreak(.highGPU, exceeded: sample.gpuPercent.map { $0 >= thresholds.gpuPercent } ?? false),
               let gpu = sample.gpuPercent, canFire(.highGPU, at: now) {
                lastFired[.highGPU] = now
                emitted.append(Alert(kind: .highGPU, title: "High GPU load", detail: "\(gpu)%"))
            }
            if recordStreak(.highFan, exceeded: sample.fanRPM.map { $0 >= thresholds.fanRPM } ?? false),
               let rpm = sample.fanRPM, canFire(.highFan, at: now) {
                lastFired[.highFan] = now
                emitted.append(Alert(kind: .highFan, title: "Fans running high", detail: "\(rpm) RPM"))
            }
            if recordStreak(.highThermal, exceeded: sample.temperatureCelsius.map { $0.isFinite && $0 >= thresholds.temperatureCelsius } ?? false),
               let temp = sample.temperatureCelsius, temp.isFinite, canFire(.highThermal, at: now) {
                lastFired[.highThermal] = now
                let safeTemp = Int(min(max(temp.rounded(), -1000), 1000))
                emitted.append(Alert(kind: .highThermal, title: "Mac running hot", detail: "\(safeTemp)°C"))
            }
            let batTemp = sample.batteryTemperatureCelsius ?? sample.batteryHealth.temperatureCelsius
            let batExceeded = thresholds.batteryTempCelsius.flatMap { limit in
                batTemp.map { $0.isFinite && $0 >= limit }
            } ?? false
            if recordStreak(.highBatteryThermal, exceeded: batExceeded),
               let bt = batTemp, bt.isFinite, canFire(.highBatteryThermal, at: now) {
                lastFired[.highBatteryThermal] = now
                let safeBat = Int(min(max(bt.rounded(), -1000), 1000))
                emitted.append(Alert(kind: .highBatteryThermal, title: "Battery running warm", detail: "\(safeBat)°C"))
            }
            let memHigh = sample.memoryPressureLevel >= 4
                || (sample.memoryPercent.map { $0 >= thresholds.memoryPercent } ?? false)
            if recordStreak(.highMemoryPressure, exceeded: memHigh), canFire(.highMemoryPressure, at: now) {
                lastFired[.highMemoryPressure] = now
                let detail = sample.memoryPercent.map { "\($0)% used" } ?? "Critical pressure"
                emitted.append(Alert(kind: .highMemoryPressure, title: "High memory pressure", detail: detail))
            }
            let diskLow = thresholds.diskLowBytes > 0
                && (sample.diskTotalBytes ?? 0) > 0
                && (sample.diskFreeBytes.map { $0 <= thresholds.diskLowBytes } ?? false)
            if recordStreak(.lowDiskSpace, exceeded: diskLow),
               let free = sample.diskFreeBytes, canFire(.lowDiskSpace, at: now) {
                lastFired[.lowDiskSpace] = now
                emitted.append(Alert(kind: .lowDiskSpace, title: "Low disk space", detail: "\(formatBytes(free)) free"))
            }
            if wasOnline && !sample.networkOnline && canFire(.networkOffline, at: now) {
                lastFired[.networkOffline] = now
                emitted.append(Alert(kind: .networkOffline, title: "Network offline", detail: "Connection lost"))
            }
            return emitted
        }

        private mutating func recordStreak(_ kind: AlertKind, exceeded: Bool) -> Bool {
            if exceeded {
                let next = (streaks[kind] ?? 0) + 1
                streaks[kind] = next
                return next >= max(1, thresholds.sustainedSamples)
            } else {
                streaks[kind] = 0
                return false
            }
        }

        private func canFire(_ kind: AlertKind, at now: Date) -> Bool {
            guard let previous = lastFired[kind] else { return true }
            let elapsed = now.timeIntervalSince(previous)
            return elapsed < 0 || elapsed >= max(0, thresholds.cooldownSeconds)
        }
    }

    /// Formats a byte-per-second throughput rate concisely (e.g. "0 B/s", "42 KB/s", "12.4 MB/s").
    public static func formatRate(_ bytesPerSec: Double?) -> String {
        guard let bytesPerSec, bytesPerSec.isFinite, bytesPerSec >= 0 else { return "0 B/s" }
        if bytesPerSec >= 1_048_576 {
            return String(format: "%.1f MB/s", bytesPerSec / 1_048_576)
        }
        if bytesPerSec >= 1_024 {
            return String(format: "%.0f KB/s", bytesPerSec / 1_024)
        }
        return "\(Int(bytesPerSec.rounded())) B/s"
    }

    /// Formats byte counts cleanly for disk free / process memory readouts.
    public static func formatBytes(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value >= 1_073_741_824 {
            return String(format: "%.1f GB", value / 1_073_741_824)
        }
        if value >= 1_048_576 {
            return String(format: "%.0f MB", value / 1_048_576)
        }
        return String(format: "%.0f KB", value / 1_024)
    }
}

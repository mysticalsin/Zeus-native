import Foundation

/// Pure telemetry model and alert policy for GPU, fans, network, disk, load, and top processes.
///
/// Alerts stay off until enabled (`machine.alerts` default false) and use per-kind cooldowns
/// so brief spikes never spam the notch.
public enum SystemTelemetryAlerts {
    public static let alertsSettingID = "machine.alerts"

    public struct ProcessSummary: Equatable, Sendable, Identifiable {
        public var id: Int32 { pid }
        public var pid: Int32
        public var name: String
        public var memoryBytes: UInt64

        public init(pid: Int32, name: String, memoryBytes: UInt64) {
            self.pid = pid
            self.name = name
            self.memoryBytes = memoryBytes
        }
    }

    public struct Sample: Equatable, Sendable {
        public var cpuPercent: Int?
        public var gpuPercent: Int?
        public var fanRPM: Int?
        public var temperatureCelsius: Double?
        public var networkDownBytesPerSec: Double?
        public var networkUpBytesPerSec: Double?
        public var networkOnline: Bool
        public var localIP: String?
        public var diskFreeBytes: UInt64?
        public var diskTotalBytes: UInt64?
        public var topProcesses: [ProcessSummary]

        public init(
            cpuPercent: Int? = nil,
            gpuPercent: Int? = nil,
            fanRPM: Int? = nil,
            temperatureCelsius: Double? = nil,
            networkDownBytesPerSec: Double? = nil,
            networkUpBytesPerSec: Double? = nil,
            networkOnline: Bool = true,
            localIP: String? = nil,
            diskFreeBytes: UInt64? = nil,
            diskTotalBytes: UInt64? = nil,
            topProcesses: [ProcessSummary] = []
        ) {
            self.cpuPercent = cpuPercent
            self.gpuPercent = gpuPercent
            self.fanRPM = fanRPM
            self.temperatureCelsius = temperatureCelsius
            self.networkDownBytesPerSec = networkDownBytesPerSec
            self.networkUpBytesPerSec = networkUpBytesPerSec
            self.networkOnline = networkOnline
            self.localIP = localIP
            self.diskFreeBytes = diskFreeBytes
            self.diskTotalBytes = diskTotalBytes
            self.topProcesses = topProcesses
        }
    }

    public enum AlertKind: String, Equatable, Hashable, Sendable {
        case highCPU
        case highGPU
        case highFan
        case highThermal
        case networkOffline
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
        public var cooldownSeconds: TimeInterval

        public var sustainedSamples: Int

        public init(
            cpuPercent: Int = 92,
            gpuPercent: Int = 92,
            fanRPM: Int = 5200,
            temperatureCelsius: Double = 95,
            cooldownSeconds: TimeInterval = 300,
            sustainedSamples: Int = 1
        ) {
            self.cpuPercent = cpuPercent
            self.gpuPercent = gpuPercent
            self.fanRPM = fanRPM
            self.temperatureCelsius = temperatureCelsius
            self.cooldownSeconds = cooldownSeconds
            self.sustainedSamples = max(1, sustainedSamples)
        }

        public static let standard = Thresholds()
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
               let temp = sample.temperatureCelsius, canFire(.highThermal, at: now) {
                lastFired[.highThermal] = now
                emitted.append(Alert(kind: .highThermal, title: "Mac running hot", detail: "\(Int(temp.rounded()))°C"))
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
            return now.timeIntervalSince(previous) >= thresholds.cooldownSeconds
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

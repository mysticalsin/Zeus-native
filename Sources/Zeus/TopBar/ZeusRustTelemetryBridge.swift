import CZeusVisual
import Foundation
import os
import ZeusCore

/// Safe RAII Swift wrappers over the Rust `zeus-utils` Wave 2 fan curve DSP,
/// telemetry ring buffers, and sustained alert engine.
final class RustFanController: @unchecked Sendable {
    struct EvalResult: Equatable, Sendable {
        var targetRPM: Double
        var fraction: Double
        var releaseToAuto: Bool
        var safetyTripped: Bool
    }

    private let lock = OSAllocatedUnfairLock()
    private let raw: OpaquePointer

    init() {
        raw = zeus_utils_fan_new()
    }

    deinit {
        zeus_utils_fan_free(raw)
    }

    func reset() {
        lock.withLockUnchecked {
            zeus_utils_fan_reset(raw)
        }
    }

    func configure(
        mode: FanControlPolicy.Mode,
        manualRPM: Double,
        hysteresisC: Double = 2.0,
        safetyCutoffC: Double = 95.0,
        staleTimeoutSeconds: Double = 15.0
    ) {
        lock.withLockUnchecked {
            zeus_utils_fan_configure(raw, mode.ffiCode, manualRPM, hysteresisC, safetyCutoffC, staleTimeoutSeconds)
        }
    }

    func setCurve(_ points: [(tempC: Double, fraction: Double)]) {
        let cPoints = points.map { ZeusFanCurvePoint(temp_c: $0.tempC, fraction: $0.fraction) }
        lock.withLockUnchecked {
            cPoints.withUnsafeBufferPointer { buf in
                zeus_utils_fan_set_curve(raw, buf.baseAddress, buf.count)
            }
        }
    }

    func eval(tempC: Double, sensorAgeSeconds: Double, minRPM: Double, maxRPM: Double) -> EvalResult {
        lock.withLockUnchecked { () -> EvalResult in
            let r = zeus_utils_fan_eval(raw, tempC, sensorAgeSeconds, minRPM, maxRPM)
            return EvalResult(
                targetRPM: r.target_rpm,
                fraction: r.fraction,
                releaseToAuto: r.release_to_auto != 0,
                safetyTripped: r.safety_tripped != 0
            )
        }
    }
}

final class RustTelemetryRing: @unchecked Sendable {
    enum Channel: Int32 {
        case cpu = 0
        case gpu = 1
        case memory = 2
        case temperature = 3
        case fanRPM = 4
        case netDown = 5
        case netUp = 6
    }

    private let lock = OSAllocatedUnfairLock()
    private let raw: OpaquePointer

    init() {
        raw = zeus_utils_telemetry_ring_new()
    }

    deinit {
        zeus_utils_telemetry_ring_free(raw)
    }

    func clear() {
        lock.withLockUnchecked {
            zeus_utils_telemetry_ring_clear(raw)
        }
    }

    func resetSession() {
        lock.withLockUnchecked {
            zeus_utils_telemetry_ring_reset_session(raw)
        }
    }

    func push(
        cpuPercent: Double?,
        gpuPercent: Double?,
        memoryPercent: Double?,
        temperatureC: Double?,
        fanRPM: Double?,
        netDownBPS: Double?,
        netUpBPS: Double?,
        deltaDownBytes: UInt64,
        deltaUpBytes: UInt64
    ) {
        lock.withLockUnchecked {
            zeus_utils_telemetry_ring_push(
                raw,
                cpuPercent ?? -1,
                gpuPercent ?? -1,
                memoryPercent ?? -1,
                temperatureC ?? -1,
                fanRPM ?? -1,
                netDownBPS ?? -1,
                netUpBPS ?? -1,
                deltaDownBytes,
                deltaUpBytes
            )
        }
    }

    func history(_ channel: Channel, maxCount: Int = 60) -> [Double] {
        let count = min(max(0, maxCount), 60)
        guard count > 0 else { return [] }
        return lock.withLockUnchecked { () -> [Double] in
            var buf = [Double](repeating: 0, count: count)
            let copied = buf.withUnsafeMutableBufferPointer { ptr -> Int in
                Int(zeus_utils_telemetry_ring_copy(raw, channel.rawValue, ptr.baseAddress, ptr.count))
            }
            return Array(buf.prefix(min(copied, count)))
        }
    }

    var sessionDownBytes: UInt64 {
        lock.withLockUnchecked { () -> UInt64 in zeus_utils_telemetry_ring_session_down(raw) }
    }

    var sessionUpBytes: UInt64 {
        lock.withLockUnchecked { () -> UInt64 in zeus_utils_telemetry_ring_session_up(raw) }
    }
}

final class RustAlertEngine: @unchecked Sendable {
    static let bitHighCPU: UInt32 = 1 << 0
    static let bitHighGPU: UInt32 = 1 << 1
    static let bitHighFan: UInt32 = 1 << 2
    static let bitHighThermal: UInt32 = 1 << 3
    static let bitNetworkOffline: UInt32 = 1 << 4
    static let bitHighMemoryPressure: UInt32 = 1 << 5
    static let bitLowDiskSpace: UInt32 = 1 << 6

    private let lock = OSAllocatedUnfairLock()
    private let raw: OpaquePointer

    init() {
        raw = zeus_utils_alert_engine_new()
    }

    deinit {
        zeus_utils_alert_engine_free(raw)
    }

    func reset() {
        lock.withLockUnchecked {
            zeus_utils_alert_engine_reset(raw)
        }
    }

    func setThresholds(_ t: SystemTelemetryAlerts.Thresholds) {
        let ct = ZeusAlertThresholds(
            cpu_percent: Double(t.cpuPercent),
            gpu_percent: Double(t.gpuPercent),
            fan_rpm: Double(t.fanRPM),
            temp_c: t.temperatureCelsius,
            memory_percent: Double(t.memoryPercent),
            disk_low_bytes: t.diskLowBytes,
            cooldown_s: t.cooldownSeconds,
            sustained_samples: UInt32(clamping: max(1, t.sustainedSamples))
        )
        lock.withLockUnchecked {
            zeus_utils_alert_engine_set_thresholds(raw, ct)
        }
    }

    func evaluate(_ sample: SystemTelemetryAlerts.Sample, enabled: Bool, nowUptime: TimeInterval) -> [SystemTelemetryAlerts.Alert] {
        let cs = ZeusAlertSample(
            cpu_percent: sample.cpuPercent.map(Double.init) ?? -1,
            gpu_percent: sample.gpuPercent.map(Double.init) ?? -1,
            fan_rpm: sample.fanRPM.map(Double.init) ?? -1,
            temp_c: sample.temperatureCelsius ?? -1,
            memory_percent: sample.memoryPercent.map(Double.init) ?? -1,
            memory_pressure_level: Int32(clamping: sample.memoryPressureLevel),
            disk_free_bytes: sample.diskFreeBytes ?? 0,
            disk_total_bytes: sample.diskFreeBytes == nil ? 0 : (sample.diskTotalBytes ?? 0),
            network_online: sample.networkOnline ? 1 : 0
        )
        let mask = lock.withLockUnchecked { () -> UInt32 in
            zeus_utils_alert_engine_eval(raw, cs, enabled ? 1 : 0, nowUptime)
        }
        guard mask != 0 else { return [] }
        var alerts: [SystemTelemetryAlerts.Alert] = []
        if (mask & Self.bitHighCPU) != 0, let cpu = sample.cpuPercent {
            alerts.append(.init(kind: .highCPU, title: "High CPU load", detail: "\(cpu)%"))
        }
        if (mask & Self.bitHighGPU) != 0, let gpu = sample.gpuPercent {
            alerts.append(.init(kind: .highGPU, title: "High GPU load", detail: "\(gpu)%"))
        }
        if (mask & Self.bitHighFan) != 0, let rpm = sample.fanRPM {
            alerts.append(.init(kind: .highFan, title: "Fans running high", detail: "\(rpm) RPM"))
        }
        if (mask & Self.bitHighThermal) != 0, let temp = sample.temperatureCelsius, temp.isFinite {
            let safeTemp = Int(min(max(temp.rounded(), -1000), 1000))
            alerts.append(.init(kind: .highThermal, title: "Mac running hot", detail: "\(safeTemp)°C"))
        }
        if (mask & Self.bitHighMemoryPressure) != 0 {
            let detail = sample.memoryPercent.map { "\($0)% used" } ?? "Critical pressure"
            alerts.append(.init(kind: .highMemoryPressure, title: "High memory pressure", detail: detail))
        }
        if (mask & Self.bitLowDiskSpace) != 0, let free = sample.diskFreeBytes {
            alerts.append(.init(kind: .lowDiskSpace, title: "Low disk space", detail: "\(SystemTelemetryAlerts.formatBytes(free)) free"))
        }
        if (mask & Self.bitNetworkOffline) != 0 {
            alerts.append(.init(kind: .networkOffline, title: "Network offline", detail: "Connection lost"))
        }
        return alerts
    }
}

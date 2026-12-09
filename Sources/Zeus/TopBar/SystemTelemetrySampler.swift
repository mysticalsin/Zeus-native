import Darwin
import Foundation
import IOKit
import Network
import ZeusCore

/// Live read-only macOS hardware telemetry sampler (CPU, GPU, memory pressure, AppleSMC temperature
/// & multi-fan sensors, AppleSmartBattery health/watts/time, network throughput & interface,
/// disk free, CPU/memory top processes, and user-initiated `networkQuality` speed test).
///
/// Runs only while `MachinePage` is visible, Menu Bar extended meters are active, or opt-in
/// `machine.alerts` / `fan.controlEnabled` is enabled; never polls at launch while off.
enum SystemTelemetrySampler {
    struct NetworkCounters: Sendable {
        var bytesIn: UInt64
        var bytesOut: UInt64
        var timestamp: TimeInterval
        var interfaceName: String?
        var localIP: String?
        var online: Bool
    }

    struct SpeedTestResult: Equatable, Sendable {
        var downloadMbps: Double
        var uploadMbps: Double
        var responsivenessRPM: Int?
        var interfaceName: String?
        var measuredAt: Date
    }

    /// Reads GPU Device Utilization % from IOKit `IOAccelerator` `PerformanceStatistics`.
    nonisolated static func gpuUtilizationPercent() -> Int? {
        guard let matching = IOServiceMatching("IOAccelerator") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var best: Int?
        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(
                service,
                "PerformanceStatistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any] else { continue }
            for key in ["Device Utilization %", "Renderer Utilization %", "Tiler Utilization %"] {
                if let value = stats[key] as? Int {
                    best = max(best ?? 0, min(100, max(0, value)))
                    break
                }
                if let value = stats[key] as? NSNumber {
                    best = max(best ?? 0, min(100, max(0, value.intValue)))
                    break
                }
            }
        }
        return best
    }

    /// Reads Darwin VM memory pressure level (`1` = normal, `2` = warn, `4` = critical).
    nonisolated static func memoryPressureLevel() -> Int {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            return Int(level)
        }
        return 1
    }

    /// Reads battery health (cycle count, max capacity %, live power Watts, time remaining) from `AppleSmartBattery`.
    nonisolated static func batteryHealth() -> SystemTelemetryAlerts.BatteryHealth {
        guard let matching = IOServiceMatching("AppleSmartBattery") else { return .init() }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return .init() }
        defer { IOObjectRelease(service) }

        func readInt(_ key: String) -> Int? {
            guard let val = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
                return nil
            }
            if let num = val as? NSNumber { return num.intValue }
            return nil
        }

        let cycles = readInt("CycleCount")
        let design = readInt("DesignCapacity") ?? 0
        let rawMax = readInt("AppleRawMaxCapacity") ?? readInt("NominalChargeCapacity") ?? 0
        let healthPct: Int? = (design > 0 && rawMax > 0) ? min(100, max(1, Int((Double(rawMax) / Double(design) * 100.0).rounded()))) : nil

        let voltageMV = readInt("Voltage") ?? 0
        let ampMA = readInt("InstantAmperage") ?? readInt("Amperage") ?? 0
        let watts: Double? = (voltageMV > 0 && ampMA != 0)
            ? (abs(Double(voltageMV)) * abs(Double(ampMA)) / 1_000_000.0)
            : nil

        let isCharging = (readInt("IsCharging") ?? 0) != 0
        let external = (readInt("ExternalConnected") ?? 0) != 0
        let rawMinutes = isCharging ? (readInt("AvgTimeToFull") ?? readInt("TimeRemaining")) : (readInt("AvgTimeToEmpty") ?? readInt("TimeRemaining"))
        let minutes: Int? = rawMinutes.flatMap { ($0 > 0 && $0 < 60_000) ? $0 : nil }

        let condition: String?
        if let healthPct {
            condition = healthPct >= 80 ? "Normal" : "Service recommended"
        } else if external && !isCharging {
            condition = "Plugged in"
        } else {
            condition = nil
        }

        let rawTemp = readInt("Temperature") ?? readInt("VirtualTemperature")
        let batteryTempC: Double? = rawTemp.flatMap { raw in
            let c = Double(raw) / 100.0
            return (c >= 5.0 && c <= 95.0) ? c : nil
        }

        return SystemTelemetryAlerts.BatteryHealth(
            cycleCount: cycles,
            maxCapacityPercent: healthPct,
            powerWatts: watts,
            minutesRemaining: minutes,
            condition: condition,
            temperatureCelsius: batteryTempC
        )
    }

    struct PerCoreTicks: Sendable {
        var active: UInt64
        var total: UInt64
    }

    /// Reads per-core CPU ticks via `host_processor_info` (`PROCESSOR_CPU_LOAD_INFO`).
    nonisolated static func perCoreCPUTicks() -> [PerCoreTicks] {
        var cpuCount: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let status = host_processor_info(
            host,
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &cpuInfo,
            &infoCount
        )
        guard status == KERN_SUCCESS, let info = cpuInfo else { return [] }
        defer {
            let byteCount = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), byteCount)
        }
        let stride = Int(CPU_STATE_MAX)
        var out: [PerCoreTicks] = []
        out.reserveCapacity(Int(cpuCount))
        for i in 0..<Int(cpuCount) {
            let base = i * stride
            guard base + Int(CPU_STATE_NICE) < Int(infoCount) else { break }
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            let active = user &+ system &+ nice
            let total = active &+ idle
            out.append(PerCoreTicks(active: active, total: total))
        }
        return out
    }

    nonisolated static func perCoreCPUPercents(from prior: [PerCoreTicks], to latest: [PerCoreTicks]) -> [Double] {
        guard prior.count == latest.count, !latest.isEmpty else { return [] }
        return zip(prior, latest).map { prev, curr in
            let dTotal = curr.total >= prev.total ? (curr.total - prev.total) : 0
            guard dTotal > 0 else { return 0 }
            let dActive = curr.active >= prev.active ? (curr.active - prev.active) : 0
            return min(100.0, max(0.0, (Double(dActive) / Double(dTotal)) * 100.0))
        }
    }

    /// Reads Darwin VM swap usage (`vm.swapusage` -> `xsw_usage`).
    nonisolated static func swapUsage() -> (used: UInt64, total: UInt64)? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return (used: usage.xsu_used, total: usage.xsu_total)
    }

    /// Reads mounted local volumes (filtering excluded names/paths from settings).
    nonisolated static func mountedDiskVolumes(excludedRaw: String) -> [SystemTelemetryAlerts.DiskVolume] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsInternalKey, .volumeIsBrowsableKey]
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else { return [] }
        var volumes: [SystemTelemetryAlerts.DiskVolume] = []
        for url in urls {
            let vals = try? url.resourceValues(forKeys: Set(keys))
            if vals?.volumeIsBrowsable == false && url.path != "/" { continue }
            var info = statfs()
            guard statfs(url.path, &info) == 0 else { continue }
            let block = UInt64(info.f_bsize)
            let total = UInt64(info.f_blocks) &* block
            let free = UInt64(info.f_bavail) &* block
            guard total > 0 else { continue }
            let name = vals?.volumeName ?? (url.path == "/" ? "Macintosh HD" : url.lastPathComponent)
            volumes.append(SystemTelemetryAlerts.DiskVolume(
                name: name,
                mountPath: url.path,
                freeBytes: free,
                totalBytes: total,
                isInternal: vals?.volumeIsInternal ?? (url.path == "/")
            ))
        }
        return SystemTelemetryAlerts.filterVolumes(volumes, excludedRaw: excludedRaw)
    }

    struct DiskIOCounters: Sendable {
        var bytesRead: UInt64
        var bytesWritten: UInt64
        var timestamp: TimeInterval
    }

    /// Reads cumulative block storage read/write bytes via `IOBlockStorageDriver`.
    nonisolated static func diskIOCounters() -> DiskIOCounters {
        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0
        if let matching = IOServiceMatching("IOBlockStorageDriver") {
            var iterator: io_iterator_t = 0
            if IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS {
                defer { IOObjectRelease(iterator) }
                while case let service = IOIteratorNext(iterator), service != 0 {
                    defer { IOObjectRelease(service) }
                    guard let stats = IORegistryEntryCreateCFProperty(
                        service,
                        "Statistics" as CFString,
                        kCFAllocatorDefault,
                        0
                    )?.takeRetainedValue() as? [String: Any] else { continue }
                    if let r = stats["Bytes (Read)"] as? NSNumber { totalRead &+= r.uint64Value }
                    if let w = stats["Bytes (Write)"] as? NSNumber { totalWrite &+= w.uint64Value }
                }
            }
        }
        return DiskIOCounters(
            bytesRead: totalRead,
            bytesWritten: totalWrite,
            timestamp: ProcessInfo.processInfo.systemUptime
        )
    }

    /// Reads total bytes in/out across active non-loopback interfaces and the primary IPv4 address via `getifaddrs`.
    nonisolated static func networkCounters() -> NetworkCounters {
        var bytesIn: UInt64 = 0
        var bytesOut: UInt64 = 0
        var enIP: String?
        var enName: String?
        var fallbackIP: String?
        var fallbackName: String?
        var online = false

        var head: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&head) == 0, let first = head {
            defer { freeifaddrs(first) }
            var current: UnsafeMutablePointer<ifaddrs>? = first
            while let ptr = current {
                let addr = ptr.pointee
                let flags = Int32(addr.ifa_flags)
                let up = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0
                let loopback = (flags & IFF_LOOPBACK) != 0
                let name = addr.ifa_name.map { String(cString: $0) } ?? ""
                if up && !loopback, let sa = addr.ifa_addr {
                    let family = Int32(sa.pointee.sa_family)
                    if family == AF_LINK, let data = addr.ifa_data?.assumingMemoryBound(to: if_data.self) {
                        bytesIn &+= UInt64(data.pointee.ifi_ibytes)
                        bytesOut &+= UInt64(data.pointee.ifi_obytes)
                    } else if family == AF_INET {
                        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                        if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                            let ip = String(decoding: buffer.prefix(while: { $0 != 0 }).map(UInt8.init(bitPattern:)), as: UTF8.self)
                            let isLinkLocal = ip.hasPrefix("169.254.")
                            let isVirtualTunnel = name.hasPrefix("utun") || name.hasPrefix("awdl") || name.hasPrefix("llw")
                            if !isLinkLocal && !isVirtualTunnel {
                                online = true
                                if enIP == nil {
                                    if name.hasPrefix("en") {
                                        enIP = ip
                                        enName = name
                                    } else if fallbackIP == nil {
                                        fallbackIP = ip
                                        fallbackName = name
                                    }
                                }
                            }
                        }
                    }
                }
                current = addr.ifa_next
            }
        }
        return NetworkCounters(
            bytesIn: bytesIn,
            bytesOut: bytesOut,
            timestamp: ProcessInfo.processInfo.systemUptime,
            interfaceName: enName ?? fallbackName,
            localIP: enIP ?? fallbackIP,
            online: online
        )
    }

    /// Reads free and total capacity of the root volume via `statfs`.
    nonisolated static func diskCapacity() -> (free: UInt64, total: UInt64)? {
        var info = statfs()
        guard statfs("/", &info) == 0 else { return nil }
        let block = UInt64(info.f_bsize)
        return (free: UInt64(info.f_bavail) &* block, total: UInt64(info.f_blocks) &* block)
    }

    /// Reads all Mac fans (RPM, min, max, manual mode) via AppleSMC (`FNum`, `F{i}Ac`/`F{i}Mn`/`F{i}Mx`/`F{i}Md`).
    nonisolated static func fanReadings() -> [FanControlPolicy.FanReading] {
        guard MemoryLayout<SMCKeyData>.size == 80 else { return [] }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return [] }
        defer { IOObjectRelease(service) }
        var conn: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS else { return [] }
        defer { IOServiceClose(conn) }

        let countRaw = readSMCNumber(conn: conn, keyName: "FNum").map { Int($0.rounded()) } ?? 0
        let fanCount = countRaw > 0 ? min(countRaw, 8) : 2
        var readings: [FanControlPolicy.FanReading] = []
        for idx in 0..<fanCount {
            guard let actual = readSMCNumber(conn: conn, keyName: "F\(idx)Ac"), actual >= 0 else { continue }
            let minVal = readSMCNumber(conn: conn, keyName: "F\(idx)Mn") ?? 1000
            let maxVal = readSMCNumber(conn: conn, keyName: "F\(idx)Mx") ?? 6000
            let modeVal = readSMCNumber(conn: conn, keyName: "F\(idx)Md") ?? 0
            let label = fanCount == 1 ? "Main Fan" : (idx == 0 ? "Left Fan" : (idx == 1 ? "Right Fan" : "Fan \(idx + 1)"))
            readings.append(FanControlPolicy.FanReading(
                index: idx,
                label: label,
                currentRPM: Int(actual.rounded()),
                minRPM: max(0, Int(minVal.rounded())),
                maxRPM: max(1000, Int(maxVal.rounded())),
                isForced: modeVal >= 1.0
            ))
        }
        return readings
    }

    /// Reads peak fan RPM via AppleSMC, falling back to IOKit `AppleSMCFan` / `IOHWSensor`. Returns nil on fanless Macs.
    nonisolated static func fanRPM() -> Int? {
        let readings = fanReadings()
        if let peak = readings.map(\.currentRPM).max() {
            return peak
        }
        for className in ["AppleSMCFan", "IOHWSensor"] {
            guard let matching = IOServiceMatching(className) else { continue }
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iterator) }
            while true {
                let service = IOIteratorNext(iterator)
                if service == 0 { break }
                defer { IOObjectRelease(service) }
                if let rpm = IORegistryEntryCreateCFProperty(service, "CurrentSpeed" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber {
                    return max(0, rpm.intValue)
                }
                if let type = IORegistryEntryCreateCFProperty(service, "type" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
                   type == "fanspeed",
                   let value = IORegistryEntryCreateCFProperty(service, "current-value" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber {
                    return max(0, value.intValue >> 16)
                }
            }
        }
        return nil
    }

    /// Reads live hardware SoC/CPU temperature in Celsius from AppleSMC sensors, falling back to thermalState estimate.
    nonisolated static func hardwareTemperatureCelsius() -> Double? {
        let detail = detailedTemperatures()
        return detail.hottest ?? thermalTemperatureEstimate()
    }

    /// Reads separate CPU, GPU, and overall hottest AppleSMC temperatures (M1-M4 + Intel keys).
    nonisolated static func detailedTemperatures() -> (cpu: Double?, gpu: Double?, hottest: Double?) {
        guard MemoryLayout<SMCKeyData>.size == 80 else { return (nil, nil, nil) }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return (nil, nil, nil) }
        defer { IOObjectRelease(service) }
        var conn: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS else { return (nil, nil, nil) }
        defer { IOServiceClose(conn) }

        let cpuKeys = ["Tp09", "Tp0T", "Tp01", "Te05", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b", "TC0P", "TC0D", "TC0E", "TC0F"]
        let gpuKeys = ["Tg05", "Tg0D", "Tg0L", "Tg0T", "Tg0f", "Tg0j", "TG0D", "TG0P"]
        var cpuMax: Double?
        for key in cpuKeys {
            if let temp = readSMCNumber(conn: conn, keyName: key), temp >= 15.0, temp <= 125.0 {
                cpuMax = max(cpuMax ?? temp, temp)
            }
        }
        var gpuMax: Double?
        for key in gpuKeys {
            if let temp = readSMCNumber(conn: conn, keyName: key), temp >= 15.0, temp <= 125.0 {
                gpuMax = max(gpuMax ?? temp, temp)
            }
        }
        var hottest = [cpuMax, gpuMax].compactMap { $0 }.max()
        if hottest == nil, let tb = readSMCNumber(conn: conn, keyName: "TB0T"), tb >= 15.0, tb <= 125.0 {
            hottest = tb
        }
        return (cpuMax, gpuMax, hottest)
    }

    /// AppleSMC kernel interface layout (matches Darwin `SMCKeyData_t`, exact 80 bytes).
    private struct SMCKeyData {
        struct Vers { var major: UInt8 = 0; var minor: UInt8 = 0; var build: UInt8 = 0; var reserved: UInt8 = 0; var release: UInt16 = 0 }
        struct PLimitData { var version: UInt16 = 0; var length: UInt16 = 0; var cpuPLimit: UInt32 = 0; var gpuPLimit: UInt32 = 0; var memPLimit: UInt32 = 0 }
        struct KeyInfo {
            var dataSize: UInt32 = 0
            var dataType: UInt32 = 0
            var dataAttributes: UInt8 = 0
            var pad0: UInt8 = 0
            var pad1: UInt8 = 0
            var pad2: UInt8 = 0
        }
        var key: UInt32 = 0
        var vers = Vers()
        var pLimitData = PLimitData()
        var keyInfo = KeyInfo()
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (
            0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
        )
    }

    private nonisolated static func fourCC(_ s: String) -> UInt32 {
        var result: UInt32 = 0
        for b in s.utf8.prefix(4) { result = (result << 8) | UInt32(b) }
        return result
    }

    private nonisolated static func readSMCNumber(conn: io_connect_t, keyName: String) -> Double? {
        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = fourCC(keyName)
        input.data8 = 9 // kSMCGetKeyInfo
        var outSize = MemoryLayout<SMCKeyData>.size
        guard IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<SMCKeyData>.size, &output, &outSize) == KERN_SUCCESS,
              output.result == 0,
              output.keyInfo.dataSize > 0 else { return nil }
        let dataSize = output.keyInfo.dataSize
        let dataType = output.keyInfo.dataType
        input.keyInfo.dataSize = dataSize
        input.data8 = 5 // kSMCReadKey
        output = SMCKeyData()
        outSize = MemoryLayout<SMCKeyData>.size
        guard IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<SMCKeyData>.size, &output, &outSize) == KERN_SUCCESS,
              output.result == 0 else { return nil }
        let b = output.bytes
        if dataType == fourCC("flt ") && dataSize == 4 {
            let bits = UInt32(b.0) | (UInt32(b.1) << 8) | (UInt32(b.2) << 16) | (UInt32(b.3) << 24)
            let val = Float(bitPattern: bits)
            return val.isFinite ? Double(val) : nil
        }
        if dataType == fourCC("fpe2") && dataSize == 2 {
            let raw = (UInt16(b.0) << 8) | UInt16(b.1)
            return Double(raw) / 4.0
        }
        if dataType == fourCC("sp78") && dataSize == 2 {
            let signed = Int16(bitPattern: (UInt16(b.0) << 8) | UInt16(b.1))
            return Double(signed) / 256.0
        }
        if (dataType == fourCC("ui8 ") || dataType == fourCC("flag")) && dataSize >= 1 {
            return Double(b.0)
        }
        if dataType == fourCC("ui16") && dataSize == 2 {
            return Double((UInt16(b.0) << 8) | UInt16(b.1))
        }
        return nil
    }

    /// Maps `ProcessInfo.thermalState` into an approximate temperature estimate when direct sensors are absent.
    nonisolated static func thermalTemperatureEstimate() -> Double? {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return nil
        case .fair: return 72
        case .serious: return 88
        case .critical: return 98
        @unknown default: return nil
        }
    }

    /// Lists top user processes with both RSS memory and delta CPU % (using `proc_listpids` + `proc_pidinfo`).
    nonisolated static func topProcesses(
        limit: Int = 6,
        previousCPUTimes: [pid_t: UInt64] = [:],
        elapsedSeconds: Double = 0
    ) -> (processes: [SystemTelemetryAlerts.ProcessSummary], cpuTimes: [pid_t: UInt64]) {
        let countBytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard countBytes > 0 else { return ([], [:]) }
        let capacity = Int(countBytes) / MemoryLayout<pid_t>.size + 16
        var pids = [pid_t](repeating: 0, count: capacity)
        let filledBytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, Int32(capacity * MemoryLayout<pid_t>.size))
        guard filledBytes > 0 else { return ([], [:]) }
        let count = Int(filledBytes) / MemoryLayout<pid_t>.size

        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let numer = Double(max(1, timebase.numer))
        let denom = Double(max(1, timebase.denom))

        var items: [SystemTelemetryAlerts.ProcessSummary] = []
        items.reserveCapacity(min(count, 64))
        var nextCPUTimes: [pid_t: UInt64] = [:]
        var taskInfo = proc_taskallinfo()
        let infoSize = Int32(MemoryLayout<proc_taskallinfo>.size)
        for index in 0..<count {
            let pid = pids[index]
            guard pid > 1 else { continue }
            let got = proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &taskInfo, infoSize)
            guard got == infoSize else { continue }
            let rss = UInt64(taskInfo.ptinfo.pti_resident_size)
            let cpuTotal = taskInfo.ptinfo.pti_total_user &+ taskInfo.ptinfo.pti_total_system
            nextCPUTimes[pid] = cpuTotal
            var cpuPct = 0.0
            if elapsedSeconds > 0.1, let prev = previousCPUTimes[pid], cpuTotal >= prev {
                let deltaNS = Double(cpuTotal - prev) * numer / denom
                cpuPct = min(800.0, max(0.0, (deltaNS / (elapsedSeconds * 1_000_000_000.0)) * 100.0))
            }
            guard rss > 16 * 1_048_576 || cpuPct >= 1.0 else { continue }
            let name = withUnsafePointer(to: &taskInfo.pbsd.pbi_name) { ptr -> String in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN) * 2) { cstr in
                    String(cString: cstr)
                }
            }
            guard !name.isEmpty else { continue }
            items.append(SystemTelemetryAlerts.ProcessSummary(
                pid: pid,
                name: name,
                memoryBytes: rss,
                cpuPercent: cpuPct
            ))
        }
        items.sort { ($0.cpuPercent, $0.memoryBytes) > ($1.cpuPercent, $1.memoryBytes) }
        return (Array(items.prefix(max(1, limit * 2))), nextCPUTimes)
    }

    /// Runs macOS built-in `/usr/bin/networkQuality -c` strictly on explicit user click.
    /// Never runs automatically or during tests/snapshots.
    nonisolated static func runSpeedTest() async -> SpeedTestResult? {
        let executable = "/usr/bin/networkQuality"
        guard FileManager.default.isExecutableFile(atPath: executable) else { return nil }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-c"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let completed: Bool = await withCheckedContinuation { continuation in
            process.terminationHandler = { proc in
                continuation.resume(returning: proc.terminationStatus == 0)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(returning: false)
            }
        }
        guard completed else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let dlBps = (obj["dl_throughput"] as? NSNumber)?.doubleValue ?? 0
        let ulBps = (obj["ul_throughput"] as? NSNumber)?.doubleValue ?? 0
        let rpm = (obj["responsiveness"] as? NSNumber)?.intValue
        let iface = obj["interface_name"] as? String
        return SpeedTestResult(
            downloadMbps: max(0, dlBps / 1_000_000.0),
            uploadMbps: max(0, ulBps / 1_000_000.0),
            responsivenessRPM: rpm,
            interfaceName: iface,
            measuredAt: Date()
        )
    }
}

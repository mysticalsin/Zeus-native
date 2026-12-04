import Darwin
import Foundation
import IOKit
import Network
import ZeusCore

/// Live read-only macOS hardware telemetry sampler (GPU, network throughput, disk, local IP, top processes,
/// thermal state, and SMC fan RPM when available). Runs only while `MachinePage` is visible or when opt-in
/// `machine.alerts` is enabled; never starts at launch while off.
enum SystemTelemetrySampler {
    struct NetworkCounters: Sendable {
        var bytesIn: UInt64
        var bytesOut: UInt64
        var timestamp: TimeInterval
        var localIP: String?
        var online: Bool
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

    /// Reads total bytes in/out across active non-loopback interfaces and the primary IPv4 address via `getifaddrs`.
    nonisolated static func networkCounters() -> NetworkCounters {
        var bytesIn: UInt64 = 0
        var bytesOut: UInt64 = 0
        var enIP: String?
        var fallbackIP: String?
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
                                    } else if fallbackIP == nil {
                                        fallbackIP = ip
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

    /// Reads fan RPM via AppleSMC (`F0Ac`/`F1Ac` on Apple Silicon & Intel Macs), falling back to
    /// IOKit `AppleSMCFan` / `IOHWSensor` properties. Returns nil on fanless Macs.
    nonisolated static func fanRPM() -> Int? {
        if let smcRPM = readAppleSMCFanRPM() {
            return smcRPM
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

    /// AppleSMC kernel interface layout (matches Darwin `SMCKeyData_t`, exact 80 bytes).
    private struct SMCKeyData {
        struct Vers { var major: UInt8 = 0; var minor: UInt8 = 0; var build: UInt8 = 0; var reserved: UInt8 = 0; var release: UInt16 = 0 }
        struct PLimitData { var version: UInt16 = 0; var length: UInt16 = 0; var cpuPLimit: UInt32 = 0; var gpuPLimit: UInt32 = 0; var memPLimit: UInt32 = 0 }
        struct KeyInfo {
            var dataSize: UInt32 = 0
            var dataType: UInt32 = 0
            var dataAttributes: UInt8 = 0
            // Explicit tail padding matching C sizeof(SMCKeyData_keyInfo_t) == 12 so `result` sits at byte 40 and `bytes` at byte 48.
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

    private nonisolated static func readAppleSMCFanRPM() -> Int? {
        guard MemoryLayout<SMCKeyData>.size == 80 else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var conn: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS else { return nil }
        defer { IOServiceClose(conn) }

        var maxRPM: Int?
        for keyName in ["F0Ac", "F1Ac"] {
            var input = SMCKeyData()
            var output = SMCKeyData()
            input.key = fourCC(keyName)
            input.data8 = 9 // kSMCGetKeyInfo
            var outSize = MemoryLayout<SMCKeyData>.size
            guard IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<SMCKeyData>.size, &output, &outSize) == KERN_SUCCESS,
                  output.result == 0,
                  output.keyInfo.dataSize > 0 else { continue }
            let dataSize = output.keyInfo.dataSize
            let dataType = output.keyInfo.dataType
            input.keyInfo.dataSize = dataSize
            input.data8 = 5 // kSMCReadKey
            output = SMCKeyData()
            outSize = MemoryLayout<SMCKeyData>.size
            guard IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<SMCKeyData>.size, &output, &outSize) == KERN_SUCCESS,
                  output.result == 0 else { continue }
            let b = output.bytes
            let rpm: Double?
            if dataType == fourCC("flt ") && dataSize == 4 {
                let bits = UInt32(b.0) | (UInt32(b.1) << 8) | (UInt32(b.2) << 16) | (UInt32(b.3) << 24)
                let val = Float(bitPattern: bits)
                rpm = val.isFinite ? Double(val) : nil
            } else if dataType == fourCC("fpe2") && dataSize == 2 {
                let raw = (UInt16(b.0) << 8) | UInt16(b.1)
                rpm = Double(raw) / 4.0
            } else {
                rpm = nil
            }
            if let rpm, rpm >= 0 {
                let rounded = Int(rpm.rounded())
                maxRPM = max(maxRPM ?? 0, rounded)
            }
        }
        return maxRPM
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

    /// Lists the top `limit` user processes by resident memory using `proc_listpids` and `proc_pidinfo`.
    nonisolated static func topProcesses(limit: Int = 5) -> [SystemTelemetryAlerts.ProcessSummary] {
        let countBytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard countBytes > 0 else { return [] }
        let capacity = Int(countBytes) / MemoryLayout<pid_t>.size + 16
        var pids = [pid_t](repeating: 0, count: capacity)
        let filledBytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, Int32(capacity * MemoryLayout<pid_t>.size))
        guard filledBytes > 0 else { return [] }
        let count = Int(filledBytes) / MemoryLayout<pid_t>.size

        var items: [SystemTelemetryAlerts.ProcessSummary] = []
        items.reserveCapacity(min(count, 64))
        var taskInfo = proc_taskallinfo()
        let infoSize = Int32(MemoryLayout<proc_taskallinfo>.size)
        for index in 0..<count {
            let pid = pids[index]
            guard pid > 1 else { continue }
            let got = proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &taskInfo, infoSize)
            guard got == infoSize else { continue }
            let rss = UInt64(taskInfo.ptinfo.pti_resident_size)
            guard rss > 16 * 1_048_576 else { continue }
            let name = withUnsafePointer(to: &taskInfo.pbsd.pbi_name) { ptr -> String in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN) * 2) { cstr in
                    String(cString: cstr)
                }
            }
            guard !name.isEmpty else { continue }
            items.append(SystemTelemetryAlerts.ProcessSummary(pid: pid, name: name, memoryBytes: rss))
        }
        items.sort { $0.memoryBytes > $1.memoryBytes }
        return Array(items.prefix(max(1, limit)))
    }
}

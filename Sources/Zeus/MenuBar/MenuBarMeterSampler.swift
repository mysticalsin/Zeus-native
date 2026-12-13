import Darwin
import Foundation
import IOKit.ps
import ZeusCore

/// One read of the machine for the menu-bar meters.
///
/// CPU and memory come from the public host statistics. Battery uses the same power-source
/// description Zeus already reads for keep-awake. Nothing here is polled on its own.
enum MenuBarMeterSampler {
    /// `HOST_CPU_LOAD_INFO_COUNT` and `HOST_VM_INFO64_COUNT` are C macros. Swift does not import them.
    /// Each is `sizeof(struct) / sizeof(integer_t)`, the count `host_statistics` expects.
    private static func hostInfoCount<T>(_: T.Type) -> mach_msg_type_number_t {
        mach_msg_type_number_t(MemoryLayout<T>.size / MemoryLayout<integer_t>.size)
    }

    struct Memory: Sendable {
        var usedBytes: UInt64
        var totalBytes: UInt64
    }

    struct Battery: Sendable {
        var percent: Int?
        var charging: Bool
        var onBattery: Bool
    }

    static func cpuTicks() -> MenuBarCPUTicks? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var load = host_cpu_load_info()
        var count = hostInfoCount(host_cpu_load_info.self)
        let result = withUnsafeMutablePointer(to: &count) { countPointer in
            withUnsafeMutablePointer(to: &load) { loadPointer in
                loadPointer.withMemoryRebound(to: integer_t.self, capacity: Int(countPointer.pointee)) {
                    host_statistics(host, HOST_CPU_LOAD_INFO, $0, countPointer)
                }
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = load.cpu_ticks
        return MenuBarCPUTicks(user: UInt64(ticks.0), system: UInt64(ticks.1), idle: UInt64(ticks.2), nice: UInt64(ticks.3))
    }

    static func memory() -> Memory? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var stats = vm_statistics64()
        var count = hostInfoCount(vm_statistics64.self)
        let result = withUnsafeMutablePointer(to: &count) { countPointer in
            withUnsafeMutablePointer(to: &stats) { statsPointer in
                statsPointer.withMemoryRebound(to: integer_t.self, capacity: Int(countPointer.pointee)) {
                    host_statistics64(host, HOST_VM_INFO64, $0, countPointer)
                }
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        // In use: active, wired and compressor pages. The panel also shows the machine's physical total.
        // The counts are in kernel pages. `host_page_size` writes that size into a local. Reading
        // `vm_kernel_page_size` is not concurrency-safe: it is a shared mutable Darwin variable.
        guard let pageSize = cachedKernelPageSize else { return nil }
        let counts = MenuBarMemoryCounts(
            activePages: UInt64(stats.active_count),
            wiredPages: UInt64(stats.wire_count),
            compressorPages: UInt64(stats.compressor_page_count),
            pageSize: pageSize
        )
        guard let used = MenuBarMemoryCounts.usedBytes(counts) else { return nil }
        return Memory(usedBytes: used, totalBytes: ProcessInfo.processInfo.physicalMemory)
    }

    /// Kernel page size for the host statistics, cached once at first use (invariant for the boot).
    /// A failed or zero read stays nil, so the meter shows memory as unavailable.
    private static let cachedKernelPageSize: UInt64? = {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var size: vm_size_t = 0
        guard host_page_size(host, &size) == KERN_SUCCESS, size > 0 else { return nil }
        return UInt64(size)
    }()

    /// The internal battery. A desktop Mac, or a failed read, has no percent.
    static func battery() -> Battery {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return Battery(percent: nil, charging: false, onBattery: false)
        }
        for source in list {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (info[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let max = info[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return Battery(
                percent: current * 100 / max,
                charging: info[kIOPSIsChargingKey] as? Bool ?? false,
                onBattery: (info[kIOPSPowerSourceStateKey] as? String) == kIOPSBatteryPowerValue
            )
        }
        return Battery(percent: nil, charging: false, onBattery: false)
    }
}

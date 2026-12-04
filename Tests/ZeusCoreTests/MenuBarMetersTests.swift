import Testing
@testable import ZeusCore

@Suite("Menu bar meters")
struct MenuBarMetersTests {
    private let full = MenuBarReading(
        cpuPercent: 12.4,
        memoryUsedBytes: 1_610_612_736,
        memoryTotalBytes: 17_179_869_184,
        batteryPercent: 86,
        batteryCharging: true,
        onBattery: false
    )

    @Test func aFullReadingDrawsCpuMemoryAndBattery() {
        let readout = MenuBarReadout.make(reading: full, switches: .allOn)
        #expect(readout.title == ["12%", "1.5G", "86%+"].joined(separator: MenuBarMeters.titleSeparator))
        #expect(readout.accessibilityLabel == "Zeus meters, CPU 12 percent, memory 1.5 gigabytes of 16 gigabytes, battery 86 percent, charging")
        #expect(!readout.isPlaceholder)
        #expect(readout.rows.map(\.meter) == [.cpu, .memory, .battery])
        #expect(readout.rows.map(\.value) == ["12%", "1.5 GB", "86%"])
        #expect(readout.rows.map(\.detail) == ["", "of 16 GB", "Charging"])
        #expect(readout.rows.allSatisfy { $0.enabled })
    }

    @Test func eachMeterCanLeaveTheMenuBar() {
        let cpuOff = MenuBarMeterSwitches.allOn.setting(.cpu, on: false)
        let memoryOff = cpuOff.setting(.memory, on: false)
        let none = memoryOff.setting(.battery, on: false)
        #expect(MenuBarReadout.make(reading: full, switches: cpuOff).title == ["1.5G", "86%+"].joined(separator: MenuBarMeters.titleSeparator))
        #expect(MenuBarReadout.make(reading: full, switches: memoryOff).title == "86%+")
        let hidden = MenuBarReadout.make(reading: full, switches: none)
        #expect(hidden.title == "Zeus")
        #expect(hidden.isPlaceholder)
        #expect(hidden.accessibilityLabel == "Zeus meters")
        #expect(hidden.rows.map(\.value) == ["Off", "Off", "Off"])
        #expect(hidden.rows.allSatisfy { !$0.enabled })
        #expect(MenuBarMeterSwitches.allOn.cpu)
    }

    @Test func aMissingStoredChoiceStaysOff() {
        #expect(MenuBarMeterSwitches.resolved(cpu: nil, memory: nil, battery: nil) == .allOff)
        let stored = MenuBarMeterSwitches.resolved(cpu: false, memory: nil, battery: true)
        #expect(stored == MenuBarMeterSwitches(cpu: false, memory: false, battery: true))
        #expect(MenuBarMeter.cpu.storageKey == "meters.menuBar.cpu")
        #expect(MenuBarMeter.memory.storageKey == "meters.menuBar.memory")
        #expect(MenuBarMeter.battery.storageKey == "meters.menuBar.battery")
    }

    @Test func missingAndWildSamplesStayHonest() {
        let empty = MenuBarReadout.make(reading: MenuBarReading(), switches: .allOn)
        let mark = MenuBarMeters.unavailableMark
        #expect(empty.title == [mark, mark, mark].joined(separator: MenuBarMeters.titleSeparator))
        #expect(empty.rows.map(\.value) == ["Unavailable", "Unavailable", "No battery"])
        #expect(empty.accessibilityLabel == "Zeus meters, CPU unavailable, memory unavailable, battery no battery")

        let wild = MenuBarReading(cpuPercent: .nan, memoryUsedBytes: nil, memoryTotalBytes: 1_073_741_824,
                                  batteryPercent: 140, batteryCharging: false, onBattery: true)
        let readout = MenuBarReadout.make(reading: wild, switches: .allOn)
        #expect(readout.rows[0].value == "Unavailable")
        #expect(readout.rows[1].value == "Unavailable")
        #expect(readout.rows[2].value == "100%")
        #expect(readout.rows[2].detail == "On battery")
        #expect(readout.title == [MenuBarMeters.unavailableMark, MenuBarMeters.unavailableMark, "100%"].joined(separator: MenuBarMeters.titleSeparator))

        let low = MenuBarReading(cpuPercent: -4, memoryUsedBytes: 1_048_576, batteryPercent: -2, onBattery: false)
        let clamped = MenuBarReadout.make(reading: low, switches: .allOn)
        #expect(clamped.title == ["0%", "1M", "0%"].joined(separator: MenuBarMeters.titleSeparator))
        #expect(clamped.rows[1].value == "1 MB")
        #expect(clamped.rows[1].accessibilityLabel == "Memory, 1 megabyte")
        #expect(clamped.rows[2].detail == "Plugged in")
        #expect(clamped.accessibilityLabel.contains("battery 0 percent, plugged in"))
    }

    @Test func memoryRoundsAtTheGigabyteBoundary() {
        let justUnder = MenuBarReading(memoryUsedBytes: 1_073_741_824 - 1_000, memoryTotalBytes: 1_073_741_824)
        let readout = MenuBarReadout.make(reading: justUnder, switches: MenuBarMeterSwitches(cpu: false, memory: true, battery: false))
        #expect(readout.title == "1G")
        #expect(readout.rows[1].value == "1 GB")
        #expect(readout.rows[1].detail == "of 1 GB")
        let quarter: UInt64 = 4_294_967_296 + 268_435_456
        let four = MenuBarReadout.make(
            reading: MenuBarReading(memoryUsedBytes: quarter),
            switches: MenuBarMeterSwitches(cpu: false, memory: true, battery: false)
        )
        #expect(four.title == "4.3G")
        #expect(four.rows[1].detail == "")
        #expect(four.accessibilityLabel == "Zeus meters, memory 4.3 gigabytes")
    }

    @Test func cpuPercentIsTheBusyShareOfTheInterval() {
        let start = MenuBarCPUTicks(user: 10, system: 5, idle: 80, nice: 5)
        let half = MenuBarCPUTicks(user: 40, system: 15, idle: 130, nice: 15)
        #expect(MenuBarCPUTicks.percent(from: start, to: half) == 50.0)
        #expect(MenuBarCPUTicks.percent(from: start, to: start) == nil)
        let backwards = MenuBarCPUTicks(user: 0, system: 0, idle: 0, nice: 0)
        #expect(MenuBarCPUTicks.percent(from: start, to: backwards) == nil)
        let pegged = MenuBarCPUTicks(user: 110, system: 5, idle: 80, nice: 5)
        #expect(MenuBarCPUTicks.percent(from: start, to: pegged) == 100.0)
    }

    @Test func usedMemoryIsActiveWiredAndCompressor() {
        let counts = MenuBarMemoryCounts(activePages: 100, wiredPages: 10, compressorPages: 5, pageSize: 4096)
        #expect(MenuBarMemoryCounts.usedBytes(counts) == UInt64(115 * 4096))
        #expect(MenuBarMemoryCounts.usedBytes(MenuBarMemoryCounts(activePages: 1, wiredPages: 0, compressorPages: 0, pageSize: 0)) == nil)
        let overflow = MenuBarMemoryCounts(activePages: .max, wiredPages: 1, compressorPages: 0, pageSize: 4096)
        #expect(MenuBarMemoryCounts.usedBytes(overflow) == nil)
        let product = MenuBarMemoryCounts(activePages: .max / 2, wiredPages: 0, compressorPages: 0, pageSize: 8)
        #expect(MenuBarMemoryCounts.usedBytes(product) == nil)
    }

    @Test func theRefreshStaysOffTheDisplayLink() {
        #expect(MenuBarMeters.refreshInterval == 2)
    }
}

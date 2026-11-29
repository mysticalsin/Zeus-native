import Testing
@testable import ZeusCore

@Suite("Machine glance")
struct MachineGlanceTests {
    @Test func theGlanceIsCpuMemoryAndBatteryOnly() {
        let glance = MachineGlance.make(MenuBarReading())
        #expect(glance.title == "Machine")
        #expect(glance.rows.map(\.id) == ["cpu", "memory", "battery"])
        #expect(glance.rows.map(\.title) == ["CPU", "Memory", "Battery"])
        #expect(glance.rows.count == 3)
    }

    @Test func theWordsMatchTheMeterReadout() {
        let reading = MenuBarReading(
            cpuPercent: 12.4,
            memoryUsedBytes: 536_870_912,
            memoryTotalBytes: 8_589_934_592,
            batteryPercent: 40,
            batteryCharging: true,
            onBattery: false
        )
        let glance = MachineGlance.make(reading)
        let meters = MenuBarReadout.make(reading: reading, switches: .allOn)
        #expect(glance.rows.map(\.value) == meters.rows.map(\.value))
        #expect(glance.rows.map(\.detail) == meters.rows.map(\.detail))
        #expect(glance.rows.map(\.accessibilityLabel) == meters.rows.map(\.accessibilityLabel))
    }

    @Test func aMissingSampleStaysUnavailable() {
        let glance = MachineGlance.make(MenuBarReading())
        let meters = MenuBarReadout.make(reading: MenuBarReading(), switches: .allOn)
        #expect(glance.rows.map(\.value) == meters.rows.map(\.value))
        #expect(glance.rows.map(\.value) == ["Unavailable", "Unavailable", "No battery"])
    }
}

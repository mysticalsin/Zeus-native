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

@Suite("Machine glance readout")
struct MachineGlanceReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(MachineGlanceReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(MachineGlanceReadout.blankScalars.count == 5)
        #expect(MachineGlanceReadout.blankScalars.contains(" "))
        #expect(MachineGlanceReadout.blankScalars.contains("\t"))
        #expect(MachineGlanceReadout.blankScalars.contains("\n"))
        #expect(MachineGlanceReadout.blankScalars.contains("\r"))
        #expect(MachineGlanceReadout.blankScalars.contains("\u{00A0}"))
        #expect(!MachineGlanceReadout.blankScalars.contains("\u{200B}"))
        #expect(!MachineGlanceReadout.blankScalars.contains("\u{000B}"))
        #expect(!MachineGlanceReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(MachineGlanceReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(MachineGlanceReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(MachineGlanceReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(MachineGlanceReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(MachineGlanceReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(MachineGlanceReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(MachineGlanceReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(MachineGlanceReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(MachineGlanceReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(MachineGlanceReadout.trimmedNote("a\nb") == "a\nb")
        #expect(MachineGlanceReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(MachineGlanceReadout.trimmedNote("") == "")
        #expect(MachineGlanceReadout.trimmedNote(" lid ") == "lid")
        #expect(MachineGlanceReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anEmptyGlanceStaysQuiet() {
        #expect(MachineGlanceReadout.title(rowTitles: [], note: "Secret Buds") == "")
        #expect(MachineGlanceReadout.title(rowTitles: [" ", "\t"], note: "\u{200B}") == "")
        #expect(MachineGlanceReadout.title(rowTitles: ["\n", "\r", "\u{00A0}"], note: "lid") == "")
        let quiet = MachineGlance(title: "Machine", rows: []).spoken(note: "Secret Buds")
        #expect(quiet == "")
        #expect(!quiet.contains("Secret"))
    }

    @Test func rowTitlesAreSpokenAndABlankNoteIsDropped() {
        #expect(MachineGlanceReadout.title(rowTitles: ["CPU", "Memory", "Battery"], note: "") == "CPU, Memory, Battery")
        #expect(MachineGlanceReadout.title(rowTitles: ["CPU", "Memory", "Battery"], note: " \t\n\r\u{00A0}") == "CPU, Memory, Battery")
        #expect(MachineGlanceReadout.title(rowTitles: [" CPU ", "\tMemory\n"], note: "\u{00A0}") == "CPU, Memory")
        let glance = MachineGlance.make(MenuBarReading())
        #expect(glance.spoken() == "CPU, Memory, Battery")
        #expect(glance.spoken(note: " \t\n\r\u{00A0}") == "CPU, Memory, Battery")
    }

    @Test func aNoteKeepsTheThreeScalars() {
        #expect(MachineGlanceReadout.title(rowTitles: ["CPU"], note: "\u{200B}") == "CPU \u{200B}")
        #expect(MachineGlanceReadout.title(rowTitles: ["CPU"], note: " \u{200B} ") == "CPU \u{200B}")
        #expect(MachineGlanceReadout.title(rowTitles: ["CPU"], note: "\t\u{200B}\n") == "CPU \u{200B}")
        #expect(MachineGlanceReadout.title(rowTitles: ["CPU"], note: "\u{000B}") == "CPU \u{000B}")
        #expect(MachineGlanceReadout.title(rowTitles: ["CPU"], note: "\u{3000}") == "CPU \u{3000}")
        #expect(MachineGlanceReadout.title(rowTitles: ["\u{200B}"], note: "") == "\u{200B}")
        #expect(MachineGlanceReadout.title(rowTitles: ["\u{00A0}\u{3000}\u{00A0}"], note: "") == "\u{3000}")
        #expect(MachineGlanceReadout.title(rowTitles: ["CPU"], note: "\n\u{200B}\r") == "CPU \u{200B}")
        let glance = MachineGlance.make(MenuBarReading())
        #expect(glance.spoken(note: "\u{000B}lid") == "CPU, Memory, Battery \u{000B}lid")
    }
}

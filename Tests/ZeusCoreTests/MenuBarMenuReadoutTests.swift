import Testing
@testable import ZeusCore

@Suite("Menu bar menu readout")
struct MenuBarMenuReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(MenuBarMenuReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(MenuBarMenuReadout.blankScalars.count == 5)
        #expect(MenuBarMenuReadout.blankScalars.contains(" "))
        #expect(MenuBarMenuReadout.blankScalars.contains("\t"))
        #expect(MenuBarMenuReadout.blankScalars.contains("\n"))
        #expect(MenuBarMenuReadout.blankScalars.contains("\r"))
        #expect(MenuBarMenuReadout.blankScalars.contains("\u{00A0}"))
        #expect(!MenuBarMenuReadout.blankScalars.contains("\u{200B}"))
        #expect(!MenuBarMenuReadout.blankScalars.contains("\u{000B}"))
        #expect(!MenuBarMenuReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(MenuBarMenuReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(MenuBarMenuReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(MenuBarMenuReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(MenuBarMenuReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(MenuBarMenuReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(MenuBarMenuReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(MenuBarMenuReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(MenuBarMenuReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(MenuBarMenuReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(MenuBarMenuReadout.trimmedNote("a\nb") == "a\nb")
        #expect(MenuBarMenuReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(MenuBarMenuReadout.trimmedNote("") == "")
        #expect(MenuBarMenuReadout.trimmedNote(" lid ") == "lid")
        #expect(MenuBarMenuReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aMenuWithNoMeterStaysQuietAndTheNameIsNotRead() {
        let full = MenuBarReading(cpuPercent: 12.4, memoryUsedBytes: 1_048_576, batteryPercent: 86)
        let off = MenuBarMeterSwitches(cpu: false, memory: false, battery: false)
        #expect(MenuBarMenuReadout.title(enabledCount: 0, readableCount: 3, note: "MacBook") == "")
        #expect(MenuBarMenuReadout.title(enabledCount: 0, readableCount: 0, note: "\u{200B}") == "")
        #expect(MenuBarMenuReadout.title(enabledCount: -1, readableCount: 1, note: "MacBook") == "")
        #expect(MenuBarMeters.menuReadout(reading: full, switches: off, note: "MacBook") == "")
        let shown = MenuBarMenuReadout.title(enabledCount: 1, readableCount: 1, note: "")
        #expect(shown == "Shown")
        #expect(!shown.contains("MacBook"))
        #expect(MenuBarReadout.make(reading: full, switches: off).title == "Zeus")
    }

    @Test func anUnreadMenuSpeaksUnread() {
        #expect(MenuBarMenuReadout.title(enabledCount: 3, readableCount: 0, note: "") == "Unread")
        #expect(MenuBarMenuReadout.title(enabledCount: 1, readableCount: 0, note: "lid") == "Unread lid")
        #expect(MenuBarMenuReadout.title(enabledCount: 2, readableCount: 0, note: " \t\n\r\u{00A0}") == "Unread")
        #expect(MenuBarMenuReadout.title(enabledCount: 3, readableCount: 0, note: "\u{200B}") == "Unread \u{200B}")
        #expect(MenuBarMenuReadout.title(enabledCount: 3, readableCount: -1, note: " \u{200B} ") == "Unread \u{200B}")
        let empty = MenuBarReading()
        #expect(MenuBarMeters.menuReadout(reading: empty, switches: .allOn, note: "\t\u{200B}\n") == "Unread \u{200B}")
    }

    @Test func aPartialMenuSpeaksMixed() {
        #expect(MenuBarMenuReadout.title(enabledCount: 2, readableCount: 1, note: "") == "Mixed")
        #expect(MenuBarMenuReadout.title(enabledCount: 3, readableCount: 1, note: "lid") == "Mixed lid")
        #expect(MenuBarMenuReadout.title(enabledCount: 3, readableCount: 2, note: " \t\n\r\u{00A0}") == "Mixed")
        #expect(MenuBarMenuReadout.title(enabledCount: 3, readableCount: 2, note: "\u{000B}") == "Mixed \u{000B}")
        #expect(MenuBarMenuReadout.title(enabledCount: 3, readableCount: 1, note: "\n\u{200B}\r") == "Mixed \u{200B}")
        let wild = MenuBarReading(cpuPercent: .nan, batteryPercent: 140, batteryCharging: false, onBattery: true)
        #expect(MenuBarMeters.menuReadout(reading: wild, switches: .allOn, note: "\u{000B}lid") == "Mixed \u{000B}lid")
    }

    @Test func theWordsMatchTheMeterMenu() {
        let full = MenuBarReading(
            cpuPercent: 12.4,
            memoryUsedBytes: 1_610_612_736,
            memoryTotalBytes: 17_179_869_184,
            batteryPercent: 86,
            batteryCharging: true,
            onBattery: false
        )
        #expect(MenuBarMeters.menuReadout(reading: full, switches: .allOn, note: "") == "Shown")
        let hidden = MenuBarMeterSwitches(cpu: false, memory: false, battery: false)
        #expect(MenuBarReadout.make(reading: full, switches: hidden).isPlaceholder)
        #expect(MenuBarMeters.menuReadout(reading: full, switches: hidden, note: "") == "")
        let empty = MenuBarReading()
        let unread = MenuBarReadout.make(reading: empty, switches: .allOn)
        #expect(unread.rows.map(\.value) == ["Unavailable", "Unavailable", "No battery"])
        #expect(MenuBarMeters.menuReadout(reading: empty, switches: .allOn, note: "") == "Unread")
        let memoryOnly = MenuBarReading(memoryUsedBytes: 1_048_576)
        let memorySwitch = MenuBarMeterSwitches(cpu: false, memory: true, battery: false)
        #expect(MenuBarMeters.menuReadout(reading: memoryOnly, switches: memorySwitch, note: "") == "Shown")
        let noBattery = MenuBarMeterSwitches(cpu: false, memory: false, battery: true)
        #expect(MenuBarMeters.menuReadout(reading: MenuBarReading(), switches: noBattery, note: "") == "Unread")
        let low = MenuBarReading(cpuPercent: -4, memoryUsedBytes: 1_048_576, batteryPercent: -2, onBattery: false)
        #expect(MenuBarMeters.menuReadout(reading: low, switches: .allOn, note: "") == "Shown")
    }

    @Test func aFullMenuSpeaksShown() {
        #expect(MenuBarMenuReadout.title(enabledCount: 3, readableCount: 3, note: "") == "Shown")
        #expect(MenuBarMenuReadout.title(enabledCount: 1, readableCount: 1, note: "lid") == "Shown lid")
        #expect(MenuBarMenuReadout.title(enabledCount: 3, readableCount: 3, note: " \t\n\r\u{00A0}") == "Shown")
        #expect(MenuBarMenuReadout.title(enabledCount: 2, readableCount: 2, note: "\u{3000}") == "Shown \u{3000}")
        #expect(MenuBarMenuReadout.title(enabledCount: 2, readableCount: 5, note: "\u{00A0}\u{3000}\u{00A0}") == "Shown \u{3000}")
        let full = MenuBarReading(cpuPercent: 12.4, memoryUsedBytes: 1_048_576, batteryPercent: 86)
        #expect(MenuBarMeters.menuReadout(reading: full, switches: .allOn, note: "\u{3000}lid") == "Shown \u{3000}lid")
    }
}

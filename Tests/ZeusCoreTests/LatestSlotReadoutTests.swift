import Testing
@testable import ZeusCore

@Suite("Latest slot readout")
struct LatestSlotReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(LatestSlotReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(LatestSlotReadout.blankScalars.count == 5)
        #expect(LatestSlotReadout.blankScalars.contains(" "))
        #expect(LatestSlotReadout.blankScalars.contains("\t"))
        #expect(LatestSlotReadout.blankScalars.contains("\n"))
        #expect(LatestSlotReadout.blankScalars.contains("\r"))
        #expect(LatestSlotReadout.blankScalars.contains("\u{00A0}"))
        #expect(!LatestSlotReadout.blankScalars.contains("\u{200B}"))
        #expect(!LatestSlotReadout.blankScalars.contains("\u{000B}"))
        #expect(!LatestSlotReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(LatestSlotReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(LatestSlotReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(LatestSlotReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(LatestSlotReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(LatestSlotReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(LatestSlotReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(LatestSlotReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(LatestSlotReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(LatestSlotReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(LatestSlotReadout.trimmedNote("a\nb") == "a\nb")
        #expect(LatestSlotReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(LatestSlotReadout.trimmedNote("") == "")
        #expect(LatestSlotReadout.trimmedNote(" lid ") == "lid")
        #expect(LatestSlotReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anIdleSlotStaysQuietAndTheSampleIsNotRead() {
        #expect(LatestSlotReadout.title(offered: false, started: true, note: "secret sample") == "")
        #expect(LatestSlotReadout.title(offered: false, started: false, note: "\u{200B}") == "")
        #expect(LatestValueSlot<String>.slotReadout(offered: false, started: true, note: "secret sample") == "")
        let start = LatestSlotReadout.title(offered: true, started: true, note: "")
        #expect(start == "Start")
        #expect(!start.contains("secret"))
    }

    @Test func aFirstSampleSpeaksStartAndANoteKeepsTheThreeScalars() {
        #expect(LatestSlotReadout.title(offered: true, started: true, note: " \t\n\r\u{00A0}") == "Start")
        #expect(LatestSlotReadout.title(offered: true, started: true, note: " lid ") == "Start lid")
        #expect(LatestSlotReadout.title(offered: true, started: true, note: "\u{200B}") == "Start \u{200B}")
        #expect(LatestSlotReadout.title(offered: true, started: true, note: " \u{200B} ") == "Start \u{200B}")
        #expect(LatestValueSlot<String>.slotReadout(offered: true, started: true, note: "\t\u{200B}\n") == "Start \u{200B}")
    }

    @Test func aBusyDrainSpeaksWaiting() {
        #expect(LatestSlotReadout.title(offered: true, started: false, note: "") == "Waiting")
        #expect(LatestSlotReadout.title(offered: true, started: false, note: " \t\n\r\u{00A0}") == "Waiting")
        #expect(LatestSlotReadout.title(offered: true, started: false, note: "\u{000B}") == "Waiting \u{000B}")
        #expect(LatestSlotReadout.title(offered: true, started: false, note: "\n\u{200B}\r") == "Waiting \u{200B}")
        #expect(LatestValueSlot<String>.slotReadout(offered: true, started: false, note: "\u{000B}lid") == "Waiting \u{000B}lid")
        #expect(LatestSlotReadout.title(offered: true, started: false, note: "\u{3000}") == "Waiting \u{3000}")
        #expect(LatestSlotReadout.title(offered: true, started: false, note: "\u{00A0}\u{3000}\u{00A0}") == "Waiting \u{3000}")
        #expect(LatestValueSlot<String>.slotReadout(offered: true, started: false, note: "\u{3000}lid") == "Waiting \u{3000}lid")
    }
}

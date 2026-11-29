import Testing
@testable import ZeusCore

@Suite("Canopy charge readout")
struct CanopyChargeReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(CanopyChargeReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(CanopyChargeReadout.blankScalars.count == 5)
        #expect(CanopyChargeReadout.blankScalars.contains(" "))
        #expect(CanopyChargeReadout.blankScalars.contains("\t"))
        #expect(CanopyChargeReadout.blankScalars.contains("\n"))
        #expect(CanopyChargeReadout.blankScalars.contains("\r"))
        #expect(CanopyChargeReadout.blankScalars.contains("\u{00A0}"))
        #expect(!CanopyChargeReadout.blankScalars.contains("\u{200B}"))
        #expect(!CanopyChargeReadout.blankScalars.contains("\u{000B}"))
        #expect(!CanopyChargeReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(CanopyChargeReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(CanopyChargeReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(CanopyChargeReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(CanopyChargeReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(CanopyChargeReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(CanopyChargeReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(CanopyChargeReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(CanopyChargeReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CanopyChargeReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(CanopyChargeReadout.trimmedNote("a\nb") == "a\nb")
        #expect(CanopyChargeReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(CanopyChargeReadout.trimmedNote("") == "")
        #expect(CanopyChargeReadout.trimmedNote(" lid ") == "lid")
        #expect(CanopyChargeReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aShownChargeStaysQuietAndTheDeviceNameIsNotRead() {
        #expect(CanopyChargeReadout.title(closed: false, raw: 80, age: 0, note: "Secret Buds") == "")
        #expect(CanopyChargeReadout.title(closed: false, raw: 1, age: 0, note: "\u{200B}") == "")
        #expect(CanopyChargeReadout.title(closed: false, raw: 100, age: -1, note: "Secret Buds") == "")
        #expect(CanopyChargeReadout.title(closed: false, raw: 50, age: CanopyChargeReadout.lastKnownLifetime - 0.001, note: "lid") == "")
        #expect(EarbudsCuePolicyBox.canopyChargeReadout(closed: false, raw: 40, age: 0.001, note: "Secret Buds") == "")
        let closed = CanopyChargeReadout.title(closed: true, raw: 80, age: 0, note: "")
        #expect(closed == "Closed")
        #expect(!closed.contains("Secret"))
        #expect(!closed.contains("0"))
    }

    @Test func aClosedRouteWinsAndANoteKeepsTheThreeScalars() {
        #expect(CanopyChargeReadout.title(closed: true, raw: 0, age: CanopyChargeReadout.lastKnownLifetime, note: " \t\n\r\u{00A0}") == "Closed")
        #expect(CanopyChargeReadout.title(closed: true, raw: 80, age: 0, note: " lid ") == "Closed lid")
        #expect(CanopyChargeReadout.title(closed: true, raw: 80, age: 0, note: "\u{200B}") == "Closed \u{200B}")
        #expect(CanopyChargeReadout.title(closed: true, raw: 1, age: 4, note: " \u{200B} ") == "Closed \u{200B}")
        #expect(EarbudsCuePolicyBox.canopyChargeReadout(closed: true, raw: 80, age: 0, note: "\t\u{200B}\n") == "Closed \u{200B}")
    }

    @Test func anUnreadableNumberStaysQuietAndNeverSaysZero() {
        #expect(CanopyChargeReadout.title(closed: false, raw: nil, age: 0, note: "") == "Quiet")
        #expect(CanopyChargeReadout.title(closed: false, raw: 0, age: 0, note: "") == "Quiet")
        #expect(CanopyChargeReadout.title(closed: false, raw: -1, age: 0, note: "") == "Quiet")
        #expect(CanopyChargeReadout.title(closed: false, raw: 101, age: 0, note: "") == "Quiet")
        #expect(CanopyChargeReadout.title(closed: false, raw: 255, age: CanopyChargeReadout.lastKnownLifetime, note: "") == "Quiet")
        let zero = CanopyChargeReadout.title(closed: false, raw: 0, age: 0, note: "")
        #expect(!zero.contains("0"))
        #expect(CanopyChargeReadout.title(closed: false, raw: 0, age: 0, note: "\u{000B}") == "Quiet \u{000B}")
        #expect(CanopyChargeReadout.title(closed: false, raw: nil, age: 9, note: "\n\u{200B}\r") == "Quiet \u{200B}")
        #expect(EarbudsCuePolicyBox.canopyChargeReadout(closed: false, raw: 0, age: 0, note: "\u{000B}lid") == "Quiet \u{000B}lid")
    }

    @Test func anExpiredStampSaysUnknown() {
        #expect(CanopyChargeReadout.lastKnownLifetime == BatteryBook.lastKnownLifetime)
        #expect(CanopyChargeReadout.title(closed: false, raw: 50, age: CanopyChargeReadout.lastKnownLifetime, note: "") == "Unknown")
        #expect(CanopyChargeReadout.title(closed: false, raw: 1, age: CanopyChargeReadout.lastKnownLifetime + 1, note: "lid") == "Unknown lid")
        #expect(CanopyChargeReadout.title(closed: false, raw: 100, age: CanopyChargeReadout.lastKnownLifetime, note: "\u{3000}") == "Unknown \u{3000}")
        #expect(CanopyChargeReadout.title(closed: false, raw: 80, age: 1800, note: "\u{00A0}\u{3000}\u{00A0}") == "Unknown \u{3000}")
        #expect(EarbudsCuePolicyBox.canopyChargeReadout(closed: false, raw: 80, age: CanopyChargeReadout.lastKnownLifetime, note: "\u{3000}lid") == "Unknown \u{3000}lid")
    }
}

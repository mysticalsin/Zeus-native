import Testing
@testable import ZeusCore

@Suite("Display desk write readout")
struct DisplayDeskWriteReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(DisplayDeskWriteReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(DisplayDeskWriteReadout.blankScalars.count == 5)
        #expect(DisplayDeskWriteReadout.blankScalars.contains(" "))
        #expect(DisplayDeskWriteReadout.blankScalars.contains("\t"))
        #expect(DisplayDeskWriteReadout.blankScalars.contains("\n"))
        #expect(DisplayDeskWriteReadout.blankScalars.contains("\r"))
        #expect(DisplayDeskWriteReadout.blankScalars.contains("\u{00A0}"))
        #expect(!DisplayDeskWriteReadout.blankScalars.contains("\u{200B}"))
        #expect(!DisplayDeskWriteReadout.blankScalars.contains("\u{000B}"))
        #expect(!DisplayDeskWriteReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(DisplayDeskWriteReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(DisplayDeskWriteReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(DisplayDeskWriteReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(DisplayDeskWriteReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(DisplayDeskWriteReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(DisplayDeskWriteReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(DisplayDeskWriteReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(DisplayDeskWriteReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(DisplayDeskWriteReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(DisplayDeskWriteReadout.trimmedNote("a\nb") == "a\nb")
        #expect(DisplayDeskWriteReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(DisplayDeskWriteReadout.trimmedNote("") == "")
        #expect(DisplayDeskWriteReadout.trimmedNote(" lid ") == "lid")
        #expect(DisplayDeskWriteReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUnknownDisplayOrBadUnitStaysQuietAndTheNameIsNotRead() {
        #expect(DisplayDeskWriteReadout.title(open: true, known: false, unit: 0.5, current: nil, note: "Built-in Retina") == "")
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: nil, current: 0.5, note: "Built-in Retina") == "")
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: .nan, current: nil, note: "\u{200B}") == "")
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: .infinity, current: 0, note: "Built-in Retina") == "")
        #expect(DisplayDeskWriteReadout.title(open: false, known: true, unit: -0.01, current: 0, note: "Built-in Retina") == "")
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: 1.01, current: 1, note: "Built-in Retina") == "")
        #expect(DisplayDesk.writeReadout(open: true, known: false, unit: 0.25, current: nil, note: "Built-in Retina") == "")
        let quiet = DisplayDeskWriteReadout.title(open: true, known: true, unit: 0, current: nil, note: "")
        #expect(quiet == "Write")
        #expect(!quiet.contains("Retina"))
    }

    @Test func anUnchangedAskSpeaksSame() {
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: 0.25, current: 0.25, note: "") == "Same")
        #expect(DisplayDeskWriteReadout.title(open: false, known: true, unit: 0, current: 0, note: "lid") == "Same lid")
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: 1, current: 1, note: " \t\n\r\u{00A0}") == "Same")
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: 0.5, current: 0.5, note: "\u{200B}") == "Same \u{200B}")
        #expect(DisplayDeskWriteReadout.title(open: false, known: true, unit: 0.5, current: 0.5, note: " \u{200B} ") == "Same \u{200B}")
        #expect(DisplayDesk.writeReadout(open: true, known: true, unit: 0.25, current: 0.25, note: "\t\u{200B}\n") == "Same \u{200B}")
    }

    @Test func aClosedDeskSpeaksHeld() {
        #expect(DisplayDeskWriteReadout.title(open: false, known: true, unit: 0.25, current: nil, note: "") == "Held")
        #expect(DisplayDeskWriteReadout.title(open: false, known: true, unit: 0, current: 1, note: "lid") == "Held lid")
        #expect(DisplayDeskWriteReadout.title(open: false, known: true, unit: 1, current: 0, note: " \t\n\r\u{00A0}") == "Held")
        #expect(DisplayDeskWriteReadout.title(open: false, known: true, unit: 0.5, current: nil, note: "\u{000B}") == "Held \u{000B}")
        #expect(DisplayDeskWriteReadout.title(open: false, known: true, unit: 0.5, current: 0, note: "\n\u{200B}\r") == "Held \u{200B}")
        #expect(DisplayDesk.writeReadout(open: false, known: true, unit: 0.25, current: 1, note: "\u{000B}lid") == "Held \u{000B}lid")
    }

    @Test func theWordsMatchAHardwareAskAndAShadeAsk() {
        let frame = DisplayDesk.Frame(x: 0, y: 0, width: 100, height: 80)
        let fact = DisplayDesk.Fact(id: "desk", name: "Desk", frame: frame, builtIn: true, main: true, hardware: 0.5)
        var state = DisplayDesk.State.closed()
        (state, _) = DisplayDesk.reduce(state, .displays([fact]))
        let held = DisplayDesk.reduce(state, .setHardware(id: "desk", unit: 0.25))
        #expect(held.1.isEmpty)
        #expect(held.0.panels[0].asked == 0.25)
        #expect(DisplayDesk.writeReadout(open: false, known: true, unit: 0.25, current: nil, note: "") == "Held")
        (state, _) = DisplayDesk.reduce(held.0, .opened)
        let written = DisplayDesk.reduce(state, .setShade(id: "desk", unit: 0.25))
        #expect(written.1 == [.writeShade(id: "desk", unit: 0.25)])
        #expect(DisplayDesk.writeReadout(open: true, known: true, unit: 0.25, current: 0, note: "") == "Write")
        let asked = written.0.panels[0].asked
        let same = DisplayDesk.reduce(written.0, .setHardware(id: "desk", unit: asked ?? -1))
        #expect(same.1.isEmpty)
        #expect(DisplayDesk.writeReadout(open: true, known: true, unit: asked, current: asked, note: "") == "Same")
        let missing = DisplayDesk.reduce(written.0, .setHardware(id: "other", unit: 0.5))
        #expect(missing.1.isEmpty)
        #expect(DisplayDesk.writeReadout(open: true, known: false, unit: 0.5, current: nil, note: "Desk") == "")
    }

    @Test func anOpenDeskSpeaksWrite() {
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: 0.25, current: nil, note: "") == "Write")
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: 0, current: 1, note: "lid") == "Write lid")
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: 1, current: 0, note: " \t\n\r\u{00A0}") == "Write")
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: 0.5, current: nil, note: "\u{3000}") == "Write \u{3000}")
        #expect(DisplayDeskWriteReadout.title(open: true, known: true, unit: 0.5, current: 0, note: "\u{00A0}\u{3000}\u{00A0}") == "Write \u{3000}")
        #expect(DisplayDesk.writeReadout(open: true, known: true, unit: 0, current: nil, note: "\u{3000}lid") == "Write \u{3000}lid")
    }
}

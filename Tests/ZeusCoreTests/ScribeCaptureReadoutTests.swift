import Testing
@testable import ZeusCore

/// A zero-width space stays on the capture note.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Scribe capture readout")
struct ScribeCaptureReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ScribeCaptureReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ScribeCaptureReadout.blankScalars.count == 5)
        #expect(ScribeCaptureReadout.blankScalars.contains(" "))
        #expect(ScribeCaptureReadout.blankScalars.contains("\t"))
        #expect(ScribeCaptureReadout.blankScalars.contains("\n"))
        #expect(ScribeCaptureReadout.blankScalars.contains("\r"))
        #expect(ScribeCaptureReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ScribeCaptureReadout.blankScalars.contains("\u{200B}"))
        #expect(!ScribeCaptureReadout.blankScalars.contains("\u{000B}"))
        #expect(!ScribeCaptureReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ScribeCaptureReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ScribeCaptureReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ScribeCaptureReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ScribeCaptureReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ScribeCaptureReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ScribeCaptureReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ScribeCaptureReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ScribeCaptureReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ScribeCaptureReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ScribeCaptureReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ScribeCaptureReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ScribeCaptureReadout.trimmedNote("") == "")
        #expect(ScribeCaptureReadout.trimmedNote(" lid ") == "lid")
        #expect(ScribeCaptureReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUnprovedBlockStaysQuiet() {
        #expect(ScribeCaptureReadout.title(start: nil, duration: 0.1, acknowledgedAt: 10, note: "Secret Buds") == "")
        #expect(ScribeCaptureReadout.title(start: 10, duration: 0.1, acknowledgedAt: nil, note: "Secret Buds") == "")
        #expect(ScribeCaptureReadout.title(start: .nan, duration: 0.1, acknowledgedAt: 10, note: "\u{200B}") == "")
        #expect(ScribeCaptureReadout.title(start: 10, duration: .infinity, acknowledgedAt: 10, note: "lid") == "")
        #expect(ScribeCaptureReadout.title(start: 10, duration: 0, acknowledgedAt: 10, note: "lid") == "")
        #expect(ScribeCaptureReadout.title(start: 10, duration: -1, acknowledgedAt: 10, note: "lid") == "")
        #expect(ScribeCaptureReadout.title(start: .infinity, duration: 0.1, acknowledgedAt: 10, note: "lid") == "")
        #expect(ScribeCaptureWindow.readout(start: nil, duration: 0.1, acknowledgedAt: 10, note: "Secret Buds") == "")
        let quiet = ScribeCaptureReadout.title(start: nil, duration: 0.1, acknowledgedAt: 10, note: "Secret Buds")
        #expect(!quiet.contains("Secret"))
    }

    @Test func aBlockBeforeAcknowledgementIsHeld() {
        #expect(ScribeCaptureReadout.title(start: 1, duration: 0.1, acknowledgedAt: 10, note: "") == "Held")
        #expect(ScribeCaptureReadout.title(start: 9.95, duration: 0.1, acknowledgedAt: 10, note: " \t\n\r\u{00A0}") == "Held")
        #expect(ScribeCaptureReadout.title(start: 1, duration: 0.1, acknowledgedAt: 10, note: " lid ") == "Held lid")
        #expect(ScribeCaptureReadout.title(start: 1, duration: 0.1, acknowledgedAt: 10, note: "\u{200B}") == "Held \u{200B}")
        #expect(ScribeCaptureReadout.title(start: 1, duration: 0.1, acknowledgedAt: 10, note: " \u{200B} ") == "Held \u{200B}")
        #expect(ScribeCaptureReadout.title(start: 1, duration: 0.1, acknowledgedAt: 10, note: "\u{000B}") == "Held \u{000B}")
        #expect(ScribeCaptureReadout.title(start: 1, duration: 0.1, acknowledgedAt: 10, note: "\u{3000}") == "Held \u{3000}")
        #expect(ScribeCaptureWindow.readout(start: 9.95, duration: 0.1, acknowledgedAt: 10, note: "\t\u{200B}\n") == "Held \u{200B}")
        let held = ScribeCaptureReadout.title(start: 1, duration: 0.1, acknowledgedAt: 10, note: "")
        #expect(!held.contains("Secret"))
    }

    @Test func aBlockInsideTheWindowIsIn() {
        #expect(ScribeCaptureReadout.title(start: 10, duration: 0.1, acknowledgedAt: 10, note: "") == "In")
        #expect(ScribeCaptureReadout.title(start: 10.1, duration: 0.1, acknowledgedAt: 10, note: "lid") == "In lid")
        #expect(ScribeCaptureReadout.title(start: 10, duration: 0.1, acknowledgedAt: 10, note: "\u{00A0}lid\u{00A0}") == "In lid")
        #expect(ScribeCaptureReadout.title(start: 10, duration: 0.1, acknowledgedAt: 10, note: "\n\u{200B}\r") == "In \u{200B}")
        #expect(ScribeCaptureReadout.title(start: 10, duration: 0.1, acknowledgedAt: 10, note: "\u{00A0}\u{3000}\u{00A0}") == "In \u{3000}")
        #expect(ScribeCaptureReadout.title(start: 10, duration: 0.1, acknowledgedAt: 10, note: "\u{000B}lid") == "In \u{000B}lid")
        #expect(ScribeCaptureWindow.readout(start: 10, duration: 0.1, acknowledgedAt: 10, note: "\u{3000}lid") == "In \u{3000}lid")
        #expect(ScribeCaptureWindow.admits(start: 10, duration: 0.1, acknowledgedAt: 10))
        #expect(!ScribeCaptureWindow.admits(start: 9.95, duration: 0.1, acknowledgedAt: 10))
    }
}

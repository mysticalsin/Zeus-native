import Testing
@testable import ZeusCore

@Suite("Right Option hold readout")
struct RightOptionHoldReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(RightOptionHoldReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(RightOptionHoldReadout.blankScalars.count == 5)
        #expect(RightOptionHoldReadout.blankScalars.contains(" "))
        #expect(RightOptionHoldReadout.blankScalars.contains("\t"))
        #expect(RightOptionHoldReadout.blankScalars.contains("\n"))
        #expect(RightOptionHoldReadout.blankScalars.contains("\r"))
        #expect(RightOptionHoldReadout.blankScalars.contains("\u{00A0}"))
        #expect(!RightOptionHoldReadout.blankScalars.contains("\u{200B}"))
        #expect(!RightOptionHoldReadout.blankScalars.contains("\u{000B}"))
        #expect(!RightOptionHoldReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(RightOptionHoldReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(RightOptionHoldReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(RightOptionHoldReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(RightOptionHoldReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(RightOptionHoldReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(RightOptionHoldReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(RightOptionHoldReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(RightOptionHoldReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(RightOptionHoldReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(RightOptionHoldReadout.trimmedNote("a\nb") == "a\nb")
        #expect(RightOptionHoldReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(RightOptionHoldReadout.trimmedNote("") == "")
        #expect(RightOptionHoldReadout.trimmedNote(" lid ") == "lid")
        #expect(RightOptionHoldReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anIdleHoldStaysQuietAndTheKeyCodeIsNotRead() {
        #expect(RightOptionHoldReadout.title(.idle, note: "61") == "")
        #expect(RightOptionHoldReadout.title(.idle, note: "\u{200B}") == "")
        #expect(RightOptionHoldReadout.title(.idle, note: "Right Option") == "")
        #expect(RightOptionHold.holdReadout(.idle, note: "61") == "")
        let shown = RightOptionHoldReadout.title(.shown(since: 61), note: "")
        #expect(shown == "Shown")
        #expect(!shown.contains("61"))
    }

    @Test func aShownBarSpeaksShownAndKeepsTheThreeScalars() {
        #expect(RightOptionHoldReadout.title(.shown(since: 0), note: " \t\n\r\u{00A0}") == "Shown")
        #expect(RightOptionHoldReadout.title(.shown(since: 1), note: " lid ") == "Shown lid")
        #expect(RightOptionHoldReadout.title(.shown(since: 0), note: "\u{200B}") == "Shown \u{200B}")
        #expect(RightOptionHoldReadout.title(.shown(since: 0), note: " \u{200B} ") == "Shown \u{200B}")
        #expect(RightOptionHold.holdReadout(.shown(since: 0), note: "\t\u{200B}\n") == "Shown \u{200B}")
        #expect(RightOptionHoldReadout.title(.shown(since: 0), note: "\u{3000}") == "Shown \u{3000}")
        #expect(RightOptionHoldReadout.title(.shown(since: 0), note: "\u{00A0}\u{3000}\u{00A0}") == "Shown \u{3000}")
        #expect(RightOptionHold.holdReadout(.shown(since: 0), note: "\u{3000}lid") == "Shown \u{3000}lid")
    }

    @Test func anOpenMicrophoneSpeaksListening() {
        #expect(RightOptionHoldReadout.title(.listening(since: 0), note: "") == "Listening")
        #expect(RightOptionHoldReadout.title(.listening(since: 0.25), note: "lid") == "Listening lid")
        #expect(RightOptionHoldReadout.title(.listening(since: 0), note: "\u{000B}") == "Listening \u{000B}")
        #expect(RightOptionHoldReadout.title(.listening(since: 0), note: "\n\u{200B}\r") == "Listening \u{200B}")
        #expect(RightOptionHold.holdReadout(.listening(since: 0), note: "\u{000B}lid") == "Listening \u{000B}lid")
        #expect(!RightOptionHold.holdReadout(.listening(since: 61), note: "").contains("61"))
    }
}

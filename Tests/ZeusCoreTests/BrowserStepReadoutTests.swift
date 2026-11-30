import Testing
@testable import ZeusCore

@Suite("Browser step readout")
struct BrowserStepReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(BrowserStepReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(BrowserStepReadout.blankScalars.count == 5)
        #expect(BrowserStepReadout.blankScalars.contains(" "))
        #expect(BrowserStepReadout.blankScalars.contains("\t"))
        #expect(BrowserStepReadout.blankScalars.contains("\n"))
        #expect(BrowserStepReadout.blankScalars.contains("\r"))
        #expect(BrowserStepReadout.blankScalars.contains("\u{00A0}"))
        #expect(!BrowserStepReadout.blankScalars.contains("\u{200B}"))
        #expect(!BrowserStepReadout.blankScalars.contains("\u{000B}"))
        #expect(!BrowserStepReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(BrowserStepReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(BrowserStepReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(BrowserStepReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(BrowserStepReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(BrowserStepReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(BrowserStepReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(BrowserStepReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(BrowserStepReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(BrowserStepReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(BrowserStepReadout.trimmedNote("a\nb") == "a\nb")
        #expect(BrowserStepReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(BrowserStepReadout.trimmedNote("") == "")
        #expect(BrowserStepReadout.trimmedNote(" lid ") == "lid")
        #expect(BrowserStepReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aLookStaysQuietAndThePageIsNotRead() {
        #expect(BrowserStepReadout.title(action: "", note: "hunter2") == "")
        #expect(BrowserStepReadout.title(action: "Looking at the page", note: "\u{200B}") == "")
        #expect(BrowserStepReadout.title(action: " \t\n\r\u{00A0}", note: "hunter2") == "")
        #expect(BrowserAgentStepBeat.beatReadout(action: "Looking at the page", note: "hunter2") == "")
        let waiting = BrowserStepReadout.title(action: "Waiting for your OK hunter2", note: "")
        #expect(waiting == "Needs you")
        #expect(!waiting.contains("hunter2"))
    }

    @Test func aWaitSpeaksNeedsYouAndANoteKeepsTheThreeScalars() {
        #expect(BrowserStepReadout.title(action: "Waiting for your OK", note: " \t\n\r\u{00A0}") == "Needs you")
        #expect(BrowserStepReadout.title(action: "Waiting for your OK", note: " lid ") == "Needs you lid")
        #expect(BrowserStepReadout.title(action: "Waiting for your OK", note: "\u{200B}") == "Needs you \u{200B}")
        #expect(BrowserStepReadout.title(action: "Waiting for your OK", note: " \u{200B} ") == "Needs you \u{200B}")
        #expect(BrowserAgentStepBeat.beatReadout(action: "Waiting for your OK", note: "\t\u{200B}\n") == "Needs you \u{200B}")
    }

    @Test func aStepSpeaksStepAndDoesNotReadTheAction() {
        let typed = BrowserStepReadout.title(action: "Type password hunter2", note: "")
        #expect(typed == "Step")
        #expect(!typed.contains("hunter2"))
        #expect(!typed.contains("password"))
        #expect(BrowserStepReadout.title(action: "Click Save", note: "lid") == "Step lid")
        #expect(BrowserStepReadout.title(action: "Click Save", note: "\u{000B}") == "Step \u{000B}")
        #expect(BrowserStepReadout.title(action: "Click Save", note: "\n\u{200B}\r") == "Step \u{200B}")
        #expect(BrowserAgentStepBeat.beatReadout(action: "Type password hunter2", note: "\u{000B}lid") == "Step \u{000B}lid")
    }

    @Test func aWaitKeepsAnIdeographicSpace() {
        #expect(BrowserStepReadout.title(action: "Waiting for your OK", note: "\u{3000}") == "Needs you \u{3000}")
        #expect(BrowserStepReadout.title(action: "Waiting for your OK", note: "\u{00A0}\u{3000}\u{00A0}") == "Needs you \u{3000}")
        let spoken = BrowserAgentStepBeat.beatReadout(action: "Waiting for your OK hunter2", note: "\u{3000}lid")
        #expect(spoken == "Needs you \u{3000}lid")
        #expect(!spoken.contains("hunter2"))
    }
}

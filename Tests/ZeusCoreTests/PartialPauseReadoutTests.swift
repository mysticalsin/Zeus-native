import Testing
@testable import ZeusCore

@Suite("Partial pause readout")
struct PartialPauseReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PartialPauseReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PartialPauseReadout.blankScalars.count == 5)
        #expect(PartialPauseReadout.blankScalars.contains(" "))
        #expect(PartialPauseReadout.blankScalars.contains("\t"))
        #expect(PartialPauseReadout.blankScalars.contains("\n"))
        #expect(PartialPauseReadout.blankScalars.contains("\r"))
        #expect(PartialPauseReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PartialPauseReadout.blankScalars.contains("\u{200B}"))
        #expect(!PartialPauseReadout.blankScalars.contains("\u{000B}"))
        #expect(!PartialPauseReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PartialPauseReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PartialPauseReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PartialPauseReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PartialPauseReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PartialPauseReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PartialPauseReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PartialPauseReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PartialPauseReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PartialPauseReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PartialPauseReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PartialPauseReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PartialPauseReadout.trimmedNote("") == "")
        #expect(PartialPauseReadout.trimmedNote(" lid ") == "lid")
        #expect(PartialPauseReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anIdlePauseStaysQuietAndTheWaitIsNotRead() {
        #expect(PartialPauseReadout.title(running: false, heldKey: "", nextKey: "", note: "Secret") == "")
        #expect(PartialPauseReadout.title(running: false, heldKey: "why", nextKey: "", note: "\u{200B}") == "")
        #expect(PartialPauseReadout.title(running: false, heldKey: "why", nextKey: "", note: "Secret") == "")
        #expect(PartialPause.pauseReadout(running: false, heldKey: "", nextKey: "", note: "Secret") == "")
        let kept = PartialPauseReadout.title(running: true, heldKey: "why", nextKey: "why", note: "")
        #expect(kept == "Keep")
        #expect(!kept.contains("Secret"))
        #expect(PartialPause.pauseMs == 700)
    }

    @Test func aNewPhraseSpeaksRestartAndANoteKeepsTheThreeScalars() {
        #expect(PartialPauseReadout.title(running: false, heldKey: "", nextKey: "why", note: " \t\n\r\u{00A0}") == "Restart")
        #expect(PartialPauseReadout.title(running: true, heldKey: "why", nextKey: "blue", note: " lid ") == "Restart lid")
        #expect(PartialPauseReadout.title(running: false, heldKey: "", nextKey: "why", note: "\u{200B}") == "Restart \u{200B}")
        #expect(PartialPauseReadout.title(running: false, heldKey: "", nextKey: "why", note: " \u{200B} ") == "Restart \u{200B}")
        #expect(PartialPause.pauseReadout(running: true, heldKey: "why", nextKey: "blue", note: "\t\u{200B}\n") == "Restart \u{200B}")
    }

    @Test func anEmptyPhraseWhileRunningSpeaksCancel() {
        #expect(PartialPauseReadout.title(running: true, heldKey: "why", nextKey: "", note: "") == "Cancel")
        #expect(PartialPauseReadout.title(running: true, heldKey: "why", nextKey: "", note: "lid") == "Cancel lid")
        #expect(PartialPauseReadout.title(running: true, heldKey: "why", nextKey: "", note: "\u{000B}") == "Cancel \u{000B}")
        #expect(PartialPauseReadout.title(running: true, heldKey: "why", nextKey: "", note: "\n\u{200B}\r") == "Cancel \u{200B}")
        #expect(PartialPause.pauseReadout(running: true, heldKey: "why", nextKey: "", note: "\u{000B}lid") == "Cancel \u{000B}lid")
    }

    @Test func theSamePhraseSpeaksKeep() {
        #expect(PartialPauseReadout.title(running: true, heldKey: "why", nextKey: "why", note: "") == "Keep")
        #expect(PartialPauseReadout.title(running: true, heldKey: "why", nextKey: "why", note: " \t\n\r\u{00A0}") == "Keep")
        #expect(PartialPauseReadout.title(running: true, heldKey: "why", nextKey: "why", note: "\u{3000}") == "Keep \u{3000}")
        #expect(PartialPauseReadout.title(running: true, heldKey: "why", nextKey: "why", note: "\u{00A0}\u{3000}\u{00A0}") == "Keep \u{3000}")
        #expect(PartialPause.pauseReadout(running: true, heldKey: "why", nextKey: "why", note: "\u{3000}lid") == "Keep \u{3000}lid")
    }
}

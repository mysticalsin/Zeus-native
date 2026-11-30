import Testing
@testable import ZeusCore

@Suite("Selection edit readout")
struct SelectionEditReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(SelectionEditReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(SelectionEditReadout.blankScalars.count == 5)
        #expect(SelectionEditReadout.blankScalars.contains(" "))
        #expect(SelectionEditReadout.blankScalars.contains("\t"))
        #expect(SelectionEditReadout.blankScalars.contains("\n"))
        #expect(SelectionEditReadout.blankScalars.contains("\r"))
        #expect(SelectionEditReadout.blankScalars.contains("\u{00A0}"))
        #expect(!SelectionEditReadout.blankScalars.contains("\u{200B}"))
        #expect(!SelectionEditReadout.blankScalars.contains("\u{000B}"))
        #expect(!SelectionEditReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(SelectionEditReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(SelectionEditReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(SelectionEditReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(SelectionEditReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(SelectionEditReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(SelectionEditReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(SelectionEditReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(SelectionEditReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(SelectionEditReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(SelectionEditReadout.trimmedNote("a\nb") == "a\nb")
        #expect(SelectionEditReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(SelectionEditReadout.trimmedNote("") == "")
        #expect(SelectionEditReadout.trimmedNote(" lid ") == "lid")
        #expect(SelectionEditReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aHiddenEditStaysQuietAndTheClipboardIsNotRead() {
        #expect(SelectionEditReadout.title(shown: false, kind: .replace, accepted: true, note: "Secret clipboard") == "")
        #expect(SelectionEditReadout.title(shown: false, kind: .draft, accepted: false, note: "\u{200B}") == "")
        #expect(SelectionEditReadout.title(shown: false, kind: .insert, accepted: true, note: "before after") == "")
        #expect(SelectionRewrite.editReadout(shown: false, kind: .draft, accepted: true, note: "Secret clipboard") == "")
        let quiet = SelectionEditReadout.title(shown: false, kind: .replace, accepted: false, note: "")
        #expect(quiet == "")
        #expect(!quiet.contains("Secret"))
    }

    @Test func anOpenEditSpeaksItsKindAndADraftNeverSaysSend() {
        #expect(SelectionEditReadout.title(shown: true, kind: .replace, accepted: false, note: "") == "Replace")
        #expect(SelectionEditReadout.title(shown: true, kind: .draft, accepted: false, note: "") == "Draft")
        #expect(SelectionEditReadout.title(shown: true, kind: .insert, accepted: false, note: "") == "Insert")
        #expect(SelectionEditReadout.title(shown: true, kind: .draft, accepted: false, note: " \t\n\r\u{00A0}") == "Draft")
        #expect(SelectionEditReadout.title(shown: true, kind: .replace, accepted: false, note: " lid ") == "Replace lid")
        #expect(SelectionEditReadout.title(shown: true, kind: .draft, accepted: false, note: "\u{200B}") == "Draft \u{200B}")
        #expect(SelectionEditReadout.title(shown: true, kind: .insert, accepted: false, note: " \u{200B} ") == "Insert \u{200B}")
        let draft = SelectionEditReadout.title(shown: true, kind: .draft, accepted: false, note: "")
        #expect(!draft.contains("Send"))
        #expect(SelectionRewrite.editReadout(shown: true, kind: .draft, accepted: false, note: "\t\u{200B}\n") == "Draft \u{200B}")
    }

    @Test func returnSpeaksAcceptedAndADraftStillDoesNotSend() {
        #expect(SelectionEditReadout.title(shown: true, kind: .replace, accepted: true, note: "") == "Accepted")
        #expect(SelectionEditReadout.title(shown: true, kind: .draft, accepted: true, note: "") == "Accepted")
        #expect(SelectionEditReadout.title(shown: true, kind: .insert, accepted: true, note: "") == "Accepted")
        #expect(SelectionEditReadout.title(shown: true, kind: .draft, accepted: true, note: " \t\n\r\u{00A0}") == "Accepted")
        #expect(SelectionEditReadout.title(shown: true, kind: .replace, accepted: true, note: "\u{000B}") == "Accepted \u{000B}")
        #expect(SelectionEditReadout.title(shown: true, kind: .insert, accepted: true, note: "\n\u{200B}\r") == "Accepted \u{200B}")
        let accepted = SelectionEditReadout.title(shown: true, kind: .draft, accepted: true, note: "")
        #expect(accepted == "Accepted")
        #expect(!accepted.contains("Send"))
        #expect(SelectionRewrite.editReadout(shown: true, kind: .draft, accepted: true, note: "\u{000B}") == "Accepted \u{000B}")
    }

    @Test func anEmptyNoteDropsAndAnIdeographicSpaceStays() {
        #expect(SelectionEditReadout.title(shown: true, kind: .replace, accepted: false, note: "") == "Replace")
        #expect(SelectionEditReadout.title(shown: true, kind: .insert, accepted: false, note: " \t\n\r\u{00A0}") == "Insert")
        #expect(SelectionEditReadout.title(shown: true, kind: .draft, accepted: false, note: "\u{3000}") == "Draft \u{3000}")
        #expect(SelectionEditReadout.title(shown: true, kind: .replace, accepted: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Accepted \u{3000}")
        #expect(SelectionRewrite.editReadout(shown: true, kind: .insert, accepted: false, note: "\u{3000}lid") == "Insert \u{3000}lid")
    }
}

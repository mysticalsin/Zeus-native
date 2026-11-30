import Testing
@testable import ZeusCore

@Suite("Snippet save readout")
struct SnippetSaveReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(SnippetSaveReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(SnippetSaveReadout.blankScalars.count == 5)
        #expect(SnippetSaveReadout.blankScalars.contains(" "))
        #expect(SnippetSaveReadout.blankScalars.contains("\t"))
        #expect(SnippetSaveReadout.blankScalars.contains("\n"))
        #expect(SnippetSaveReadout.blankScalars.contains("\r"))
        #expect(SnippetSaveReadout.blankScalars.contains("\u{00A0}"))
        #expect(!SnippetSaveReadout.blankScalars.contains("\u{200B}"))
        #expect(!SnippetSaveReadout.blankScalars.contains("\u{000B}"))
        #expect(!SnippetSaveReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(SnippetSaveReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(SnippetSaveReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(SnippetSaveReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(SnippetSaveReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(SnippetSaveReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(SnippetSaveReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(SnippetSaveReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(SnippetSaveReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(SnippetSaveReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(SnippetSaveReadout.trimmedNote("a\nb") == "a\nb")
        #expect(SnippetSaveReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(SnippetSaveReadout.trimmedNote("") == "")
        #expect(SnippetSaveReadout.trimmedNote(" lid ") == "lid")
        #expect(SnippetSaveReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aSaveThatLandsStaysQuietAndThePasteIsNotRead() {
        #expect(SnippetSaveReadout.title(trigger: "sig", body: "hello", note: "Secret Paste") == "")
        #expect(SnippetSaveReadout.title(trigger: "sig", body: "hello", note: "\u{200B}") == "")
        #expect(SnippetSaveReadout.title(trigger: " sig ", body: " hello ", note: "Secret Paste") == "")
        #expect(SnippetDesk.saveReadout(trigger: "sig", body: "hello", note: "Secret Paste") == "")
        let blank = SnippetSaveReadout.title(trigger: " \t\n\r\u{00A0}", body: "hello", note: "")
        #expect(blank == "No name")
        #expect(!blank.contains("Secret"))
    }

    @Test func aBlankNameSpeaksAndANoteKeepsTheThreeScalars() {
        #expect(SnippetSaveReadout.title(trigger: " \t\n\r\u{00A0}", body: "hello", note: " \t\n\r\u{00A0}") == "No name")
        #expect(SnippetSaveReadout.title(trigger: "", body: "hello", note: " lid ") == "No name lid")
        #expect(SnippetSaveReadout.title(trigger: " ", body: "hello", note: "\u{200B}") == "No name \u{200B}")
        #expect(SnippetSaveReadout.title(trigger: "\t", body: "hello", note: " \u{200B} ") == "No name \u{200B}")
        #expect(SnippetDesk.saveReadout(trigger: "\n", body: "hello", note: "\t\u{200B}\n") == "No name \u{200B}")
    }

    @Test func aSplitNameSpeaksSplit() {
        #expect(SnippetSaveReadout.title(trigger: "my sig", body: "hello", note: "") == "Split")
        #expect(SnippetSaveReadout.title(trigger: "my sig", body: "hello", note: "lid") == "Split lid")
        #expect(SnippetSaveReadout.title(trigger: "my sig", body: "hello", note: "\u{000B}") == "Split \u{000B}")
        #expect(SnippetSaveReadout.title(trigger: "my sig", body: "hello", note: "\n\u{200B}\r") == "Split \u{200B}")
        #expect(SnippetDesk.saveReadout(trigger: "my sig", body: "hello", note: "\u{000B}lid") == "Split \u{000B}lid")
    }

    @Test func anEmptyBodySpeaksEmpty() {
        #expect(SnippetSaveReadout.title(trigger: "sig", body: "", note: "") == "Empty")
        #expect(SnippetSaveReadout.title(trigger: "sig", body: " \t\n\r\u{00A0}", note: " \t\n\r\u{00A0}") == "Empty")
        #expect(SnippetSaveReadout.title(trigger: "sig", body: " ", note: "\u{3000}") == "Empty \u{3000}")
        #expect(SnippetSaveReadout.title(trigger: "sig", body: "\t", note: "\u{00A0}\u{3000}\u{00A0}") == "Empty \u{3000}")
        #expect(SnippetDesk.saveReadout(trigger: "sig", body: "", note: "\u{3000}lid") == "Empty \u{3000}lid")
    }
}

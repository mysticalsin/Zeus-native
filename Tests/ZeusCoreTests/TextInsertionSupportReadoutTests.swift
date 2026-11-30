import Testing
@testable import ZeusCore

@Suite("Text insertion support readout")
struct TextInsertionSupportReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(TextInsertionSupportReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(TextInsertionSupportReadout.blankScalars.count == 5)
        #expect(TextInsertionSupportReadout.blankScalars.contains(" "))
        #expect(TextInsertionSupportReadout.blankScalars.contains("\t"))
        #expect(TextInsertionSupportReadout.blankScalars.contains("\n"))
        #expect(TextInsertionSupportReadout.blankScalars.contains("\r"))
        #expect(TextInsertionSupportReadout.blankScalars.contains("\u{00A0}"))
        #expect(!TextInsertionSupportReadout.blankScalars.contains("\u{200B}"))
        #expect(!TextInsertionSupportReadout.blankScalars.contains("\u{000B}"))
        #expect(!TextInsertionSupportReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(TextInsertionSupportReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(TextInsertionSupportReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(TextInsertionSupportReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(TextInsertionSupportReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(TextInsertionSupportReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(TextInsertionSupportReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(TextInsertionSupportReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(TextInsertionSupportReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TextInsertionSupportReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(TextInsertionSupportReadout.trimmedNote("a\nb") == "a\nb")
        #expect(TextInsertionSupportReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(TextInsertionSupportReadout.trimmedNote("") == "")
        #expect(TextInsertionSupportReadout.trimmedNote(" lid ") == "lid")
        #expect(TextInsertionSupportReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aRoleThatCannotTakeTextStaysQuietAndTheFieldTextIsNotRead() {
        #expect(TextInsertionSupportReadout.title(role: nil, subrole: .absent, canSelectRange: true, canReplaceSelection: true, note: "Secret Buds") == "")
        #expect(TextInsertionSupportReadout.title(role: "AXSecureTextField", subrole: .absent, canSelectRange: true, canReplaceSelection: true, note: "\u{200B}") == "")
        #expect(TextInsertionSupportReadout.title(role: "AXTextField", subrole: .absent, canSelectRange: false, canReplaceSelection: true, note: "Secret Buds") == "")
        #expect(TextInsertionReceipt.supportReadout(role: "AXStaticText", subrole: .absent, canSelectRange: true, canReplaceSelection: true, note: "Secret Buds") == "")
        let field = TextInsertionSupportReadout.title(role: "AXTextField", subrole: .absent, canSelectRange: true, canReplaceSelection: true, note: "")
        #expect(field == "Field")
        #expect(!field.contains("Secret"))
    }

    @Test func anOrdinaryFieldSpeaksField() {
        #expect(TextInsertionSupportReadout.title(role: "AXTextField", subrole: .absent, canSelectRange: true, canReplaceSelection: true, note: "") == "Field")
        #expect(TextInsertionSupportReadout.title(role: "AXTextArea", subrole: .absent, canSelectRange: true, canReplaceSelection: true, note: "lid") == "Field lid")
        #expect(TextInsertionSupportReadout.title(role: "AXTextField", subrole: .absent, canSelectRange: true, canReplaceSelection: true, note: " \t\n\r\u{00A0}") == "Field")
        #expect(TextInsertionSupportReadout.title(role: "AXTextField", subrole: .absent, canSelectRange: true, canReplaceSelection: true, note: "\u{200B}") == "Field \u{200B}")
        #expect(TextInsertionSupportReadout.title(role: "AXTextArea", subrole: .absent, canSelectRange: true, canReplaceSelection: true, note: " \u{200B} ") == "Field \u{200B}")
        #expect(TextInsertionReceipt.supportReadout(role: "AXTextField", subrole: .absent, canSelectRange: true, canReplaceSelection: true, note: "\t\u{200B}\n") == "Field \u{200B}")
    }

    @Test func aSearchFieldSpeaksSearch() {
        #expect(TextInsertionSupportReadout.title(role: "AXTextField", subrole: .named("AXSearchField"), canSelectRange: true, canReplaceSelection: true, note: "") == "Search")
        #expect(TextInsertionSupportReadout.title(role: "AXTextField", subrole: .named("AXSearchField"), canSelectRange: true, canReplaceSelection: true, note: "lid") == "Search lid")
        #expect(TextInsertionSupportReadout.title(role: "AXTextField", subrole: .named("AXSearchField"), canSelectRange: true, canReplaceSelection: true, note: "\u{000B}") == "Search \u{000B}")
        #expect(TextInsertionSupportReadout.title(role: "AXTextField", subrole: .named("AXSearchField"), canSelectRange: true, canReplaceSelection: true, note: "\n\u{200B}\r") == "Search \u{200B}")
        #expect(TextInsertionReceipt.supportReadout(role: "AXTextField", subrole: .named("AXSearchField"), canSelectRange: true, canReplaceSelection: true, note: "\u{000B}lid") == "Search \u{000B}lid")
    }

    @Test func aRefusedSubroleSpeaksRefused() {
        #expect(TextInsertionSupportReadout.title(role: "AXTextField", subrole: .unreadable, canSelectRange: true, canReplaceSelection: true, note: "") == "Refused")
        #expect(TextInsertionSupportReadout.title(role: "AXTextField", subrole: .named("AXSecureTextField"), canSelectRange: true, canReplaceSelection: true, note: " \t\n\r\u{00A0}") == "Refused")
        #expect(TextInsertionSupportReadout.title(role: "AXTextArea", subrole: .named("AXSearchField"), canSelectRange: true, canReplaceSelection: true, note: "\u{3000}") == "Refused \u{3000}")
        #expect(TextInsertionSupportReadout.title(role: "AXTextField", subrole: .unreadable, canSelectRange: true, canReplaceSelection: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Refused \u{3000}")
        #expect(TextInsertionReceipt.supportReadout(role: "AXTextField", subrole: .named(""), canSelectRange: true, canReplaceSelection: true, note: "\u{3000}lid") == "Refused \u{3000}lid")
    }
}

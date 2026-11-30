import Testing
@testable import ZeusCore

@Suite("Local answer readout")
struct LocalAnswerReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(LocalAnswerReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(LocalAnswerReadout.blankScalars.count == 5)
        #expect(LocalAnswerReadout.blankScalars.contains(" "))
        #expect(LocalAnswerReadout.blankScalars.contains("\t"))
        #expect(LocalAnswerReadout.blankScalars.contains("\n"))
        #expect(LocalAnswerReadout.blankScalars.contains("\r"))
        #expect(LocalAnswerReadout.blankScalars.contains("\u{00A0}"))
        #expect(!LocalAnswerReadout.blankScalars.contains("\u{200B}"))
        #expect(!LocalAnswerReadout.blankScalars.contains("\u{000B}"))
        #expect(!LocalAnswerReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(LocalAnswerReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(LocalAnswerReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(LocalAnswerReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(LocalAnswerReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(LocalAnswerReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(LocalAnswerReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(LocalAnswerReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(LocalAnswerReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(LocalAnswerReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(LocalAnswerReadout.trimmedNote("a\nb") == "a\nb")
        #expect(LocalAnswerReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(LocalAnswerReadout.trimmedNote("") == "")
        #expect(LocalAnswerReadout.trimmedNote(" lid ") == "lid")
        #expect(LocalAnswerReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aBlankAnswerStaysQuietAndDoesNotReadTheNote() {
        #expect(LocalAnswerReadout.title(answer: "", note: "Secret City") == "")
        #expect(LocalAnswerReadout.title(answer: "   ", note: "Secret City") == "")
        #expect(LocalAnswerReadout.title(answer: " \t\n\r\u{00A0}", note: "Secret City") == "")
        let quiet = LocalAnswerDraw.answerReadout(answer: " \t\n\r\u{00A0}", note: "Secret City")
        #expect(quiet == "")
        #expect(!quiet.contains("Secret"))
        #expect(!quiet.contains("City"))
    }

    @Test func aKeptScalarMakesAnAnswerAndABlankNoteStaysOffTheLine() {
        #expect(LocalAnswerReadout.title(answer: "\u{200B}", note: "") == "Answer")
        #expect(LocalAnswerReadout.title(answer: "\u{000B}", note: "") == "Answer")
        #expect(LocalAnswerReadout.title(answer: "\u{3000}", note: "") == "Answer")
        #expect(LocalAnswerReadout.title(answer: " \u{200B} ", note: " \t\n\r\u{00A0}") == "Answer")
        #expect(LocalAnswerReadout.title(answer: "Canberra", note: "") == "Answer")
        let spoken = LocalAnswerDraw.answerReadout(answer: "Canberra. A planned city", note: "")
        #expect(spoken == "Answer")
        #expect(!spoken.contains("Canberra"))
        #expect(!spoken.contains("planned"))
    }

    @Test func aNoteKeepsTheThreeScalars() {
        #expect(LocalAnswerReadout.title(answer: "Canberra", note: " lid ") == "Answer lid")
        #expect(LocalAnswerReadout.title(answer: "Canberra", note: "\u{200B}") == "Answer \u{200B}")
        #expect(LocalAnswerReadout.title(answer: "Canberra", note: " \u{200B} ") == "Answer \u{200B}")
        #expect(LocalAnswerReadout.title(answer: "Canberra", note: "\t\u{200B}\n") == "Answer \u{200B}")
        #expect(LocalAnswerReadout.title(answer: "Canberra", note: "\u{000B}") == "Answer \u{000B}")
        #expect(LocalAnswerReadout.title(answer: "Canberra", note: "\u{3000}") == "Answer \u{3000}")
        #expect(LocalAnswerReadout.title(answer: "Canberra", note: "\n\u{200B}\r") == "Answer \u{200B}")
        #expect(LocalAnswerReadout.title(answer: "Canberra", note: "\u{00A0}\u{200B}\u{00A0}") == "Answer \u{200B}")
        #expect(LocalAnswerReadout.title(answer: "Canberra", note: "\u{00A0}\u{3000}\u{00A0}") == "Answer \u{3000}")
        #expect(LocalAnswerDraw.answerReadout(answer: "Here", note: "\u{000B}lid") == "Answer \u{000B}lid")
    }
}

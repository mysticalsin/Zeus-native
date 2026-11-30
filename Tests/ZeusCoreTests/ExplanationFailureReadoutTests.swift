import Testing
@testable import ZeusCore

@Suite("Explanation failure readout")
struct ExplanationFailureReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ExplanationFailureReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ExplanationFailureReadout.blankScalars.count == 5)
        #expect(ExplanationFailureReadout.blankScalars.contains(" "))
        #expect(ExplanationFailureReadout.blankScalars.contains("\t"))
        #expect(ExplanationFailureReadout.blankScalars.contains("\n"))
        #expect(ExplanationFailureReadout.blankScalars.contains("\r"))
        #expect(ExplanationFailureReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ExplanationFailureReadout.blankScalars.contains("\u{200B}"))
        #expect(!ExplanationFailureReadout.blankScalars.contains("\u{000B}"))
        #expect(!ExplanationFailureReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ExplanationFailureReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ExplanationFailureReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ExplanationFailureReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ExplanationFailureReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ExplanationFailureReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ExplanationFailureReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ExplanationFailureReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ExplanationFailureReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ExplanationFailureReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ExplanationFailureReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ExplanationFailureReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ExplanationFailureReadout.trimmedNote("") == "")
        #expect(ExplanationFailureReadout.trimmedNote(" lid ") == "lid")
        #expect(ExplanationFailureReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func eachCountedFailureHasASpokenWord() {
        #expect(ExplanationFailureReadout.title(failure: .input) == "Input")
        #expect(ExplanationFailureReadout.title(failure: .provider) == "Provider")
        #expect(ExplanationFailureReadout.title(failure: .invalidEvent) == "Invalid event")
        #expect(ExplanationFailureReadout.title(failure: .rendering) == "Rendering")
        #expect(ExplanationFailureReadout.title(failure: .audio) == "Audio")
        #expect(ExplanationFailureReadout.title(failure: .persistence) == "Persistence")
        #expect(ExplanationFailureReadout.title(failure: .other) == "Other")
        #expect(ExplanationDiagnostics.spokenFailure(.audio) == "Audio")
    }

    @Test func aBlankNoteStaysTheWordAndAKeptScalarStays() {
        #expect(ExplanationFailureReadout.title(failure: .input, note: " \t\n\r\u{00A0}") == "Input")
        #expect(ExplanationFailureReadout.title(failure: .input, note: "") == "Input")
        #expect(ExplanationFailureReadout.title(failure: .provider, note: " lid ") == "Provider lid")
        #expect(ExplanationFailureReadout.title(failure: .rendering, note: "\u{200B}") == "Rendering \u{200B}")
        #expect(ExplanationFailureReadout.title(failure: .audio, note: " \u{200B} ") == "Audio \u{200B}")
        #expect(ExplanationFailureReadout.title(failure: .persistence, note: "\u{000B}") == "Persistence \u{000B}")
        #expect(ExplanationFailureReadout.title(failure: .other, note: "\u{3000}") == "Other \u{3000}")
        #expect(ExplanationFailureReadout.title(failure: .invalidEvent, note: "\n\u{200B}\r") == "Invalid event \u{200B}")
        #expect(ExplanationDiagnostics.spokenFailure(.other, note: "\u{00A0}\u{3000}\u{00A0}") == "Other \u{3000}")
        #expect(ExplanationDiagnostics.spokenFailure(.input, note: "\t\u{000B}\n") == "Input \u{000B}")
    }
}

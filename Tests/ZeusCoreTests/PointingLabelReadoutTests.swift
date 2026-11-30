import Testing
@testable import ZeusCore

@Suite("Pointing label readout")
struct PointingLabelReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PointingLabelReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PointingLabelReadout.blankScalars.count == 5)
        #expect(PointingLabelReadout.blankScalars.contains(" "))
        #expect(PointingLabelReadout.blankScalars.contains("\t"))
        #expect(PointingLabelReadout.blankScalars.contains("\n"))
        #expect(PointingLabelReadout.blankScalars.contains("\r"))
        #expect(PointingLabelReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PointingLabelReadout.blankScalars.contains("\u{200B}"))
        #expect(!PointingLabelReadout.blankScalars.contains("\u{000B}"))
        #expect(!PointingLabelReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PointingLabelReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PointingLabelReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PointingLabelReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PointingLabelReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PointingLabelReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PointingLabelReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PointingLabelReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PointingLabelReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PointingLabelReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PointingLabelReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PointingLabelReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PointingLabelReadout.trimmedNote("") == "")
        #expect(PointingLabelReadout.trimmedNote(" lid ") == "lid")
        #expect(PointingLabelReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anEmptyOrUnrevealedLabelStaysQuietAndTheWordsAreNotRead() {
        let empty = CompanionPointingLabel(text: "", beganAt: 0, reduceMotion: false)
        #expect(PointingLabelReadout.title(hasWords: false, revealed: false, complete: true, note: "Secret Buds") == "")
        #expect(empty.labelReadout(note: "Secret Buds") == "")
        let hidden = CompanionPointingLabel(text: "Secret Buds", beganAt: 0, reduceMotion: false)
        #expect(hidden.visibleCount == 0)
        #expect(PointingLabelReadout.title(hasWords: true, revealed: false, complete: false, note: "Secret Buds") == "")
        #expect(hidden.labelReadout(note: "\u{200B}") == "")
        let spoken = hidden.labelReadout(note: "Secret Buds")
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("Buds"))
    }

    @Test func aPartialRevealSpeaksReadingAndKeepsTheThreeScalars() {
        var label = CompanionPointingLabel(text: "Secret Buds", beganAt: 0, reduceMotion: false)
        label.advance(at: 0.12, reduceMotion: false, characterDelay: 0.05)
        #expect(label.visibleCount == 1)
        #expect(label.labelReadout(note: "") == "Reading")
        #expect(PointingLabelReadout.title(hasWords: true, revealed: true, complete: false, note: " \t\n\r\u{00A0}") == "Reading")
        #expect(PointingLabelReadout.title(hasWords: true, revealed: true, complete: false, note: " lid ") == "Reading lid")
        #expect(PointingLabelReadout.title(hasWords: true, revealed: true, complete: false, note: "\u{200B}") == "Reading \u{200B}")
        #expect(PointingLabelReadout.title(hasWords: true, revealed: true, complete: false, note: " \u{200B} ") == "Reading \u{200B}")
        #expect(label.labelReadout(note: "\t\u{200B}\n") == "Reading \u{200B}")
        let spoken = label.labelReadout(note: "")
        #expect(spoken == "Reading")
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("Buds"))
    }

    @Test func aFinishedLabelSpeaksShown() {
        let done = CompanionPointingLabel(text: "Secret Buds", beganAt: 0, reduceMotion: true)
        #expect(done.isComplete)
        #expect(done.labelReadout(note: "") == "Shown")
        #expect(PointingLabelReadout.title(hasWords: true, revealed: true, complete: true, note: "") == "Shown")
        #expect(PointingLabelReadout.title(hasWords: true, revealed: true, complete: true, note: "lid") == "Shown lid")
        #expect(PointingLabelReadout.title(hasWords: true, revealed: true, complete: true, note: "\u{000B}") == "Shown \u{000B}")
        #expect(PointingLabelReadout.title(hasWords: true, revealed: true, complete: true, note: "\n\u{200B}\r") == "Shown \u{200B}")
        #expect(done.labelReadout(note: "\u{000B}lid") == "Shown \u{000B}lid")
        let spoken = done.labelReadout(note: "")
        #expect(spoken == "Shown")
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("Buds"))
    }

    @Test func aShownNoteKeepsAnIdeographicSpace() {
        let done = CompanionPointingLabel(text: "A", beganAt: 0, reduceMotion: true)
        #expect(PointingLabelReadout.title(hasWords: true, revealed: true, complete: true, note: "\u{3000}") == "Shown \u{3000}")
        #expect(PointingLabelReadout.title(hasWords: true, revealed: true, complete: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Shown \u{3000}")
        #expect(done.labelReadout(note: "\u{3000}lid") == "Shown \u{3000}lid")
        #expect(PointingLabelReadout.title(hasWords: true, revealed: true, complete: true, note: " \t\n\r\u{00A0}") == "Shown")
        #expect(done.labelReadout(note: " \t\n\r\u{00A0}") == "Shown")
    }
}

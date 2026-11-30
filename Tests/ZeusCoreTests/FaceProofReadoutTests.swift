import Testing
@testable import ZeusCore

@Suite("Face proof readout")
struct FaceProofReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(FaceProofReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(FaceProofReadout.blankScalars.count == 5)
        #expect(FaceProofReadout.blankScalars.contains(" "))
        #expect(FaceProofReadout.blankScalars.contains("\t"))
        #expect(FaceProofReadout.blankScalars.contains("\n"))
        #expect(FaceProofReadout.blankScalars.contains("\r"))
        #expect(FaceProofReadout.blankScalars.contains("\u{00A0}"))
        #expect(!FaceProofReadout.blankScalars.contains("\u{200B}"))
        #expect(!FaceProofReadout.blankScalars.contains("\u{000B}"))
        #expect(!FaceProofReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(FaceProofReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(FaceProofReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(FaceProofReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(FaceProofReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(FaceProofReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(FaceProofReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(FaceProofReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(FaceProofReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(FaceProofReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(FaceProofReadout.trimmedNote("a\nb") == "a\nb")
        #expect(FaceProofReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(FaceProofReadout.trimmedNote("") == "")
        #expect(FaceProofReadout.trimmedNote(" lid ") == "lid")
        #expect(FaceProofReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anAbsentPersonStaysQuietAndTheNameIsNotRead() {
        let absent = FaceTemplateProof.synthetic(.save, userPresent: false)
        #expect(FaceProofReadout.title(present: false, operation: .save, note: "hunter2") == "")
        #expect(FaceProofReadout.title(present: false, operation: .read, note: "\u{200B}") == "")
        #expect(FaceProofReadout.title(present: false, operation: .save, note: " \t\n\r\u{00A0}") == "")
        #expect(absent.proofReadout(note: "hunter2") == "")
        #expect(!absent.allowsErase)
        let save = FaceProofReadout.title(present: true, operation: .save, note: "")
        #expect(save == "Save")
        #expect(!save.contains("hunter2"))
    }

    @Test func aReadSpeaksReadAndANoteKeepsTheThreeScalars() {
        #expect(FaceProofReadout.title(present: true, operation: .read, note: " \t\n\r\u{00A0}") == "Read")
        #expect(FaceProofReadout.title(present: true, operation: .read, note: " lid ") == "Read lid")
        #expect(FaceProofReadout.title(present: true, operation: .read, note: "\u{200B}") == "Read \u{200B}")
        #expect(FaceProofReadout.title(present: true, operation: .read, note: " \u{200B} ") == "Read \u{200B}")
        #expect(FaceTemplateProof.synthetic(.read, userPresent: true).proofReadout(note: "\t\u{200B}\n") == "Read \u{200B}")
    }

    @Test func aSaveSpeaksSaveAndDoesNotReadTheVault() {
        let saved = FaceProofReadout.title(present: true, operation: .save, note: "")
        #expect(saved == "Save")
        #expect(!saved.contains("hunter2"))
        #expect(!saved.contains("Read"))
        let proof = FaceTemplateProof.synthetic(.save, userPresent: true)
        #expect(proof.allowsErase)
        #expect(FaceProofReadout.title(present: true, operation: .save, note: "lid") == "Save lid")
        #expect(FaceProofReadout.title(present: true, operation: .save, note: "\u{000B}") == "Save \u{000B}")
        #expect(FaceProofReadout.title(present: true, operation: .save, note: "\n\u{200B}\r") == "Save \u{200B}")
        #expect(proof.proofReadout(note: "\u{000B}lid") == "Save \u{000B}lid")
    }

    @Test func aReadKeepsAnIdeographicSpace() {
        #expect(FaceProofReadout.title(present: true, operation: .read, note: "\u{3000}") == "Read \u{3000}")
        #expect(FaceProofReadout.title(present: true, operation: .read, note: "\u{00A0}\u{3000}\u{00A0}") == "Read \u{3000}")
        let spoken = FaceTemplateProof.synthetic(.read, userPresent: true).proofReadout(note: "\u{3000}lid")
        #expect(spoken == "Read \u{3000}lid")
        #expect(!spoken.contains("hunter2"))
    }
}

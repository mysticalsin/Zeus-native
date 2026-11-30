import Testing
@testable import ZeusCore

@Suite("Assistant beam readout")
struct AssistantBeamReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(AssistantBeamReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(AssistantBeamReadout.blankScalars.count == 5)
        #expect(AssistantBeamReadout.blankScalars.contains(" "))
        #expect(AssistantBeamReadout.blankScalars.contains("\t"))
        #expect(AssistantBeamReadout.blankScalars.contains("\n"))
        #expect(AssistantBeamReadout.blankScalars.contains("\r"))
        #expect(AssistantBeamReadout.blankScalars.contains("\u{00A0}"))
        #expect(!AssistantBeamReadout.blankScalars.contains("\u{200B}"))
        #expect(!AssistantBeamReadout.blankScalars.contains("\u{000B}"))
        #expect(!AssistantBeamReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(AssistantBeamReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(AssistantBeamReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(AssistantBeamReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(AssistantBeamReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(AssistantBeamReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(AssistantBeamReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(AssistantBeamReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(AssistantBeamReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(AssistantBeamReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(AssistantBeamReadout.trimmedNote("a\nb") == "a\nb")
        #expect(AssistantBeamReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(AssistantBeamReadout.trimmedNote("") == "")
        #expect(AssistantBeamReadout.trimmedNote(" lid ") == "lid")
        #expect(AssistantBeamReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aHiddenGlowStaysQuietAndTheLevelIsNotRead() {
        #expect(AssistantBeamReadout.title(shown: false, processing: true, reduceMotion: false, note: "Secret Level") == "")
        #expect(AssistantBeamReadout.title(shown: false, processing: false, reduceMotion: true, note: "\u{200B}") == "")
        #expect(AssistantBeamReadout.title(shown: false, processing: false, reduceMotion: false, note: "Secret Level") == "")
        #expect(AssistantBeam.beamReadout(shown: false, processing: true, reduceMotion: false, note: "Secret Level") == "")
        let hidden = AssistantBeamReadout.title(shown: false, processing: true, reduceMotion: true, note: "Secret Level")
        #expect(hidden == "")
        #expect(!hidden.contains("Secret"))
        #expect(!hidden.contains("Level"))
    }

    @Test func reduceMotionSpeaksStillBeforeAGather() {
        #expect(AssistantBeamReadout.title(shown: true, processing: true, reduceMotion: true, note: " \t\n\r\u{00A0}") == "Still")
        #expect(AssistantBeamReadout.title(shown: true, processing: false, reduceMotion: true, note: " lid ") == "Still lid")
        #expect(AssistantBeamReadout.title(shown: true, processing: true, reduceMotion: true, note: "\u{200B}") == "Still \u{200B}")
        #expect(AssistantBeamReadout.title(shown: true, processing: true, reduceMotion: true, note: " \u{200B} ") == "Still \u{200B}")
        #expect(AssistantBeam.beamReadout(shown: true, processing: true, reduceMotion: true, note: "\t\u{200B}\n") == "Still \u{200B}")
        let spoken = AssistantBeam.beamReadout(shown: true, processing: true, reduceMotion: true, note: "")
        #expect(spoken == "Still")
        #expect(!spoken.contains("Gathering"))
    }

    @Test func processingSpeaksGathering() {
        #expect(AssistantBeamReadout.title(shown: true, processing: true, reduceMotion: false, note: "") == "Gathering")
        #expect(AssistantBeamReadout.title(shown: true, processing: true, reduceMotion: false, note: "lid") == "Gathering lid")
        #expect(AssistantBeamReadout.title(shown: true, processing: true, reduceMotion: false, note: "\u{000B}") == "Gathering \u{000B}")
        #expect(AssistantBeamReadout.title(shown: true, processing: true, reduceMotion: false, note: "\n\u{200B}\r") == "Gathering \u{200B}")
        #expect(AssistantBeam.beamReadout(shown: true, processing: true, reduceMotion: false, note: "\u{000B}lid") == "Gathering \u{000B}lid")
    }

    @Test func aRestingGlowSpeaksGlow() {
        #expect(AssistantBeamReadout.title(shown: true, processing: false, reduceMotion: false, note: "") == "Glow")
        #expect(AssistantBeamReadout.title(shown: true, processing: false, reduceMotion: false, note: " \t\n\r\u{00A0}") == "Glow")
        #expect(AssistantBeamReadout.title(shown: true, processing: false, reduceMotion: false, note: "\u{3000}") == "Glow \u{3000}")
        #expect(AssistantBeamReadout.title(shown: true, processing: false, reduceMotion: false, note: "\u{00A0}\u{3000}\u{00A0}") == "Glow \u{3000}")
        #expect(AssistantBeam.beamReadout(shown: true, processing: false, reduceMotion: false, note: "\u{3000}lid") == "Glow \u{3000}lid")
    }
}

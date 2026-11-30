import Testing
@testable import ZeusCore

@Suite("Display cadence readout")
struct DisplayCadenceReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(DisplayCadenceReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(DisplayCadenceReadout.blankScalars.count == 5)
        #expect(DisplayCadenceReadout.blankScalars.contains(" "))
        #expect(DisplayCadenceReadout.blankScalars.contains("\t"))
        #expect(DisplayCadenceReadout.blankScalars.contains("\n"))
        #expect(DisplayCadenceReadout.blankScalars.contains("\r"))
        #expect(DisplayCadenceReadout.blankScalars.contains("\u{00A0}"))
        #expect(!DisplayCadenceReadout.blankScalars.contains("\u{200B}"))
        #expect(!DisplayCadenceReadout.blankScalars.contains("\u{000B}"))
        #expect(!DisplayCadenceReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(DisplayCadenceReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(DisplayCadenceReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(DisplayCadenceReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(DisplayCadenceReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(DisplayCadenceReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(DisplayCadenceReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(DisplayCadenceReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(DisplayCadenceReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(DisplayCadenceReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(DisplayCadenceReadout.trimmedNote("a\nb") == "a\nb")
        #expect(DisplayCadenceReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(DisplayCadenceReadout.trimmedNote("") == "")
        #expect(DisplayCadenceReadout.trimmedNote(" lid ") == "lid")
        #expect(DisplayCadenceReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUnknownScreenStaysQuietAndTheDisplayNameIsNotRead() {
        #expect(DisplayCadenceReadout.title(screenMaximum: 0, preferred: 240, note: "Secret Display") == "")
        #expect(DisplayCadenceReadout.title(screenMaximum: -1, preferred: 60, note: "\u{200B}") == "")
        #expect(DisplayCadenceReadout.title(screenMaximum: 120, preferred: 0, note: "Secret Display") == "")
        #expect(DisplayAnimationPolicy.cadenceReadout(screenMaximum: 0, preferred: 360, note: "Secret Display") == "")
        #expect(DisplayAnimationPolicy.requestedFramesPerSecond(screenMaximum: 0, preferred: 360) == 0)
        let ceiling = DisplayCadenceReadout.title(screenMaximum: 360, preferred: 360, note: "")
        #expect(ceiling == "Ceiling")
        #expect(!ceiling.contains("Secret"))
    }

    @Test func thePackagedCeilingSpeaksCeiling() {
        #expect(DisplayCadenceReadout.title(screenMaximum: 360, preferred: 360, note: " \t\n\r\u{00A0}") == "Ceiling")
        #expect(DisplayCadenceReadout.title(screenMaximum: 240, preferred: 241, note: " lid ") == "Ceiling lid")
        #expect(DisplayCadenceReadout.title(screenMaximum: 360, preferred: 300, note: "\u{200B}") == "Ceiling \u{200B}")
        #expect(DisplayCadenceReadout.title(screenMaximum: 500, preferred: 500, note: " \u{200B} ") == "Ceiling \u{200B}")
        #expect(DisplayAnimationPolicy.cadenceReadout(screenMaximum: 360, preferred: 480, note: "\t\u{200B}\n") == "Ceiling \u{200B}")
        #expect(DisplayAnimationPolicy.requestedFramesPerSecond(screenMaximum: 360, preferred: 480) == 240)
    }

    @Test func aLowerScreenSpeaksScreen() {
        #expect(DisplayCadenceReadout.title(screenMaximum: 120, preferred: 240, note: "") == "Screen")
        #expect(DisplayCadenceReadout.title(screenMaximum: 60, preferred: 144, note: "lid") == "Screen lid")
        #expect(DisplayCadenceReadout.title(screenMaximum: 144, preferred: 240, note: "\u{000B}") == "Screen \u{000B}")
        #expect(DisplayCadenceReadout.title(screenMaximum: 165, preferred: 240, note: "\n\u{200B}\r") == "Screen \u{200B}")
        #expect(DisplayAnimationPolicy.cadenceReadout(screenMaximum: 120, preferred: 240, note: "\u{000B}lid") == "Screen \u{000B}lid")
        #expect(DisplayAnimationPolicy.cadenceReadout(screenMaximum: 60) == "Screen")
        #expect(DisplayAnimationPolicy.requestedFramesPerSecond(screenMaximum: 60) == 60)
    }

    @Test func aPreferenceInsideBothLimitsSpeaksAsked() {
        #expect(DisplayCadenceReadout.title(screenMaximum: 240, preferred: 240, note: "") == "Asked")
        #expect(DisplayCadenceReadout.title(screenMaximum: 120, preferred: 60, note: " \t\n\r\u{00A0}") == "Asked")
        #expect(DisplayCadenceReadout.title(screenMaximum: 360, preferred: 240, note: "\u{3000}") == "Asked \u{3000}")
        #expect(DisplayCadenceReadout.title(screenMaximum: 165, preferred: 165, note: "\u{00A0}\u{3000}\u{00A0}") == "Asked \u{3000}")
        #expect(DisplayAnimationPolicy.cadenceReadout(screenMaximum: 240, preferred: 60, note: "\u{3000}lid") == "Asked \u{3000}lid")
        #expect(DisplayAnimationPolicy.cadenceReadout(screenMaximum: 360) == "Asked")
        #expect(DisplayAnimationPolicy.requestedFramesPerSecond(screenMaximum: 360) == 240)
    }
}

import Testing
@testable import ZeusCore

@Suite("Pointing ink readout")
struct PointingInkReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PointingInkReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PointingInkReadout.blankScalars.count == 5)
        #expect(PointingInkReadout.blankScalars.contains(" "))
        #expect(PointingInkReadout.blankScalars.contains("\t"))
        #expect(PointingInkReadout.blankScalars.contains("\n"))
        #expect(PointingInkReadout.blankScalars.contains("\r"))
        #expect(PointingInkReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PointingInkReadout.blankScalars.contains("\u{200B}"))
        #expect(!PointingInkReadout.blankScalars.contains("\u{000B}"))
        #expect(!PointingInkReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PointingInkReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PointingInkReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PointingInkReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PointingInkReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PointingInkReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PointingInkReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PointingInkReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PointingInkReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PointingInkReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PointingInkReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PointingInkReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PointingInkReadout.trimmedNote("") == "")
        #expect(PointingInkReadout.trimmedNote(" lid ") == "lid")
        #expect(PointingInkReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func ordinaryInkStaysQuietAndTheWidthIsNotRead() {
        #expect(PointingInkReadout.title(reduceMotion: false, reduceTransparency: false, note: "12") == "")
        #expect(PointingInkReadout.title(reduceMotion: false, reduceTransparency: false, note: "0.35") == "")
        #expect(PointingInkReadout.title(reduceMotion: false, reduceTransparency: false, note: "\u{200B}") == "")
        #expect(PointingInkVariant.inkReadout(reduceMotion: false, reduceTransparency: false, note: "12") == "")
        let spoken = PointingInkVariant.inkReadout(reduceMotion: false, reduceTransparency: false, note: "12")
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("12"))
        #expect(!spoken.contains("0.35"))
    }

    @Test func reduceMotionSpeaksStill() {
        #expect(PointingInkReadout.title(reduceMotion: true, reduceTransparency: false, note: "") == "Still")
        #expect(PointingInkReadout.title(reduceMotion: true, reduceTransparency: false, note: " \t\n\r\u{00A0}") == "Still")
        #expect(PointingInkReadout.title(reduceMotion: true, reduceTransparency: true, note: "") == "Still")
        #expect(!PointingInkReadout.title(reduceMotion: true, reduceTransparency: true, note: "").contains("Solid"))
        #expect(!PointingInkReadout.title(reduceMotion: true, reduceTransparency: false, note: "").contains("12"))
        #expect(PointingInkReadout.title(reduceMotion: true, reduceTransparency: false, note: "\u{200B}") == "Still \u{200B}")
        #expect(PointingInkReadout.title(reduceMotion: true, reduceTransparency: false, note: " \u{200B} ") == "Still \u{200B}")
        #expect(PointingInkReadout.title(reduceMotion: true, reduceTransparency: false, note: "\t\u{200B}\n") == "Still \u{200B}")
        #expect(PointingInkReadout.title(reduceMotion: true, reduceTransparency: true, note: "\u{000B}") == "Still \u{000B}")
        #expect(PointingInkReadout.title(reduceMotion: true, reduceTransparency: false, note: "\n\u{200B}\r") == "Still \u{200B}")
        #expect(PointingInkVariant.inkReadout(reduceMotion: true, reduceTransparency: false, note: "\t\u{200B}\n") == "Still \u{200B}")
        #expect(PointingInkReadout.title(reduceMotion: true, reduceTransparency: false, note: "lid") == "Still lid")
    }

    @Test func reduceTransparencySpeaksSolid() {
        #expect(PointingInkReadout.title(reduceMotion: false, reduceTransparency: true, note: "") == "Solid")
        #expect(PointingInkReadout.title(reduceMotion: false, reduceTransparency: true, note: "\u{3000}") == "Solid \u{3000}")
        #expect(PointingInkReadout.title(reduceMotion: false, reduceTransparency: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Solid \u{3000}")
        #expect(PointingInkReadout.title(reduceMotion: false, reduceTransparency: true, note: "\u{000B}") == "Solid \u{000B}")
        #expect(PointingInkVariant.inkReadout(reduceMotion: false, reduceTransparency: true, note: "\u{000B}lid") == "Solid \u{000B}lid")
        #expect(PointingInkReadout.title(reduceMotion: false, reduceTransparency: true, note: "\u{3000}lid") == "Solid \u{3000}lid")
        #expect(!PointingInkReadout.title(reduceMotion: false, reduceTransparency: true, note: "").contains("12"))
        #expect(!PointingInkReadout.title(reduceMotion: false, reduceTransparency: true, note: "").contains("0.35"))
    }
}

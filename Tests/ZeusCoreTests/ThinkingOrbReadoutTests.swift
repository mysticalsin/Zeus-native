import Testing
@testable import ZeusCore

@Suite("Thinking orb readout")
struct ThinkingOrbReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ThinkingOrbReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ThinkingOrbReadout.blankScalars.count == 5)
        #expect(ThinkingOrbReadout.blankScalars.contains(" "))
        #expect(ThinkingOrbReadout.blankScalars.contains("\t"))
        #expect(ThinkingOrbReadout.blankScalars.contains("\n"))
        #expect(ThinkingOrbReadout.blankScalars.contains("\r"))
        #expect(ThinkingOrbReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ThinkingOrbReadout.blankScalars.contains("\u{200B}"))
        #expect(!ThinkingOrbReadout.blankScalars.contains("\u{000B}"))
        #expect(!ThinkingOrbReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ThinkingOrbReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ThinkingOrbReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ThinkingOrbReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ThinkingOrbReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ThinkingOrbReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ThinkingOrbReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ThinkingOrbReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ThinkingOrbReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ThinkingOrbReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ThinkingOrbReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ThinkingOrbReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ThinkingOrbReadout.trimmedNote("") == "")
        #expect(ThinkingOrbReadout.trimmedNote(" lid ") == "lid")
        #expect(ThinkingOrbReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUndrawnInstantStaysQuietAndTheLevelIsNotRead() {
        #expect(ThinkingOrbReadout.title(phase: .listening, time: .nan, note: "Quiet Bud") == "")
        #expect(ThinkingOrbReadout.title(phase: .listening, time: .infinity, note: "\u{200B}") == "")
        #expect(ThinkingOrbReadout.title(phase: .working, time: -1, note: "Quiet Bud") == "")
        #expect(ThinkingOrbMath.orbReadout(mode: .listening(level: 0.73), time: .nan, note: "Quiet Bud") == "")
        let quiet = ThinkingOrbMath.orbReadout(mode: .listening(level: 0.73), time: .infinity, note: "Quiet Bud")
        #expect(quiet.isEmpty)
        #expect(!quiet.contains("0.73"))
        #expect(!quiet.contains("Quiet"))
        #expect(!quiet.contains("Bud"))
        #expect(!quiet.contains("nan"))
    }

    @Test func listeningSpeaksListeningAndDropsTheLevel() {
        #expect(ThinkingOrbReadout.title(phase: .listening, time: 0, note: " \t\n\r\u{00A0}") == "Listening")
        #expect(ThinkingOrbReadout.title(phase: .listening, time: 1, note: " lid ") == "Listening lid")
        #expect(ThinkingOrbReadout.title(phase: .listening, time: 1, note: "\u{200B}") == "Listening \u{200B}")
        #expect(ThinkingOrbReadout.title(phase: .listening, time: 1, note: " \u{200B} ") == "Listening \u{200B}")
        #expect(ThinkingOrbMath.orbReadout(mode: .listening(level: 0.73), time: 1, note: "\t\u{200B}\n") == "Listening \u{200B}")
        let spoken = ThinkingOrbMath.orbReadout(mode: .listening(level: 0.73), time: 2, note: "")
        #expect(spoken == "Listening")
        #expect(!spoken.contains("0.73"))
        #expect(!spoken.contains("73"))
        #expect(ThinkingOrbMath.orbReadout(mode: .listening(level: .nan), time: 1, note: "") == "Listening")
        let named = ThinkingOrbMath.orbReadout(mode: .listening(level: 0.73), time: 1, note: "")
        #expect(!named.contains("nan"))
    }

    @Test func workingSpeaksWorking() {
        #expect(ThinkingOrbReadout.title(phase: .working, time: 0, note: "") == "Working")
        #expect(ThinkingOrbReadout.title(phase: .working, time: 1, note: "\u{000B}") == "Working \u{000B}")
        #expect(ThinkingOrbReadout.title(phase: .working, time: 1, note: "\n\u{200B}\r") == "Working \u{200B}")
        #expect(ThinkingOrbMath.orbReadout(mode: .working, time: 1, note: "\u{000B}lid") == "Working \u{000B}lid")
        #expect(ThinkingOrbReadout.title(phase: .working, time: 1, note: "\u{3000}") == "Working \u{3000}")
        #expect(ThinkingOrbReadout.title(phase: .working, time: 1, note: "\u{00A0}\u{3000}\u{00A0}") == "Working \u{3000}")
    }
}

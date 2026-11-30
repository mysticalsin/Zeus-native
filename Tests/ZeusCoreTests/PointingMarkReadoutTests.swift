import Testing
@testable import ZeusCore

@Suite("Pointing mark readout")
struct PointingMarkReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PointingMarkReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PointingMarkReadout.blankScalars.count == 5)
        #expect(PointingMarkReadout.blankScalars.contains(" "))
        #expect(PointingMarkReadout.blankScalars.contains("\t"))
        #expect(PointingMarkReadout.blankScalars.contains("\n"))
        #expect(PointingMarkReadout.blankScalars.contains("\r"))
        #expect(PointingMarkReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PointingMarkReadout.blankScalars.contains("\u{200B}"))
        #expect(!PointingMarkReadout.blankScalars.contains("\u{000B}"))
        #expect(!PointingMarkReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PointingMarkReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PointingMarkReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PointingMarkReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PointingMarkReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PointingMarkReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PointingMarkReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PointingMarkReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PointingMarkReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PointingMarkReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PointingMarkReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PointingMarkReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PointingMarkReadout.trimmedNote("") == "")
        #expect(PointingMarkReadout.trimmedNote(" lid ") == "lid")
        #expect(PointingMarkReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aNonFiniteFrameStaysQuietAndThePlaceIsNotRead() {
        let broken = PointingStaleTarget(x: .nan, y: 200, width: 80, height: 30)
        #expect(broken.markReadout(note: "Secret Control") == "")
        #expect(PointingMarkReadout.title(phase: .fresh, frameReady: false, note: "100") == "")
        #expect(PointingMarkReadout.title(phase: .gone, frameReady: false, note: "\u{200B}") == "")
        let here = PointingStaleTarget(x: 100, y: 200, width: 80, height: 30).markReadout()
        #expect(here == "Here")
        #expect(!here.contains("100"))
        #expect(!here.contains("200"))
        #expect(!here.contains("80"))
    }

    @Test func aFreshMarkSaysHere() {
        let mark = PointingStaleTarget(x: 12, y: 24, width: 8, height: 6)
        #expect(mark.markReadout(note: "") == "Here")
        #expect(mark.markReadout(note: " \t\n\r\u{00A0}") == "Here")
        #expect(mark.markReadout(note: " lid ") == "Here lid")
        #expect(mark.markReadout(note: "\u{000B}") == "Here \u{000B}")
        #expect(PointingMarkReadout.title(phase: .fresh, frameReady: true, note: "\n\u{200B}\r") == "Here \u{200B}")
        #expect(!mark.markReadout(note: "lid").contains("12"))
    }

    @Test func lookingAndGoneKeepTheThreeScalars() {
        var mark = PointingStaleTarget(x: 100, y: 200, width: 80, height: 30)
        #expect(mark.send(.moved) == .hideAndReResolve)
        #expect(mark.markReadout(note: "\u{200B}") == "Looking \u{200B}")
        #expect(mark.markReadout(note: " \u{200B} ") == "Looking \u{200B}")
        #expect(mark.markReadout(note: " \t\n\r\u{00A0}") == "Looking")
        #expect(!mark.markReadout().contains("100"))
        #expect(mark.send(.destroyed) == .ask("That control is gone. Hold the keys and point at it again."))
        #expect(mark.markReadout(note: "\u{3000}") == "Gone \u{3000}")
        #expect(mark.markReadout(note: "\u{00A0}\u{3000}\u{00A0}") == "Gone \u{3000}")
        #expect(mark.markReadout(note: "\t\u{200B}\n") == "Gone \u{200B}")
        let gone = mark.markReadout()
        #expect(gone == "Gone")
        #expect(!gone.contains("control"))
    }

    @Test func aStaleReasonSpeaksWithoutThePlace() {
        #expect(PointingMarkReadout.title(phase: .stale(.moved), frameReady: true, note: "") == "Moved")
        #expect(PointingMarkReadout.title(phase: .stale(.resized), frameReady: true, note: " lid ") == "Resized lid")
        #expect(PointingMarkReadout.title(phase: .stale(.valueChanged), frameReady: true, note: "\u{000B}") == "Changed \u{000B}")
        #expect(PointingMarkReadout.title(phase: .stale(.destroyed), frameReady: true, note: "\u{3000}lid") == "Destroyed \u{3000}lid")
        let moved = PointingMarkReadout.title(phase: .stale(.moved), frameReady: true, note: "\u{00A0}100\u{00A0}")
        #expect(moved == "Moved 100")
        #expect(PointingMarkReadout.title(phase: .stale(.resized), frameReady: false, note: "100") == "")
    }
}

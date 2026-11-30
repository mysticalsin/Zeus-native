import Testing
@testable import ZeusCore

@Suite("Chime sound readout")
struct ChimeSoundReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ChimeSoundReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ChimeSoundReadout.blankScalars.count == 5)
        #expect(ChimeSoundReadout.blankScalars.contains(" "))
        #expect(ChimeSoundReadout.blankScalars.contains("\t"))
        #expect(ChimeSoundReadout.blankScalars.contains("\n"))
        #expect(ChimeSoundReadout.blankScalars.contains("\r"))
        #expect(ChimeSoundReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ChimeSoundReadout.blankScalars.contains("\u{200B}"))
        #expect(!ChimeSoundReadout.blankScalars.contains("\u{000B}"))
        #expect(!ChimeSoundReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ChimeSoundReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ChimeSoundReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ChimeSoundReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ChimeSoundReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ChimeSoundReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ChimeSoundReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ChimeSoundReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ChimeSoundReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ChimeSoundReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ChimeSoundReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ChimeSoundReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ChimeSoundReadout.trimmedNote("") == "")
        #expect(ChimeSoundReadout.trimmedNote(" lid ") == "lid")
        #expect(ChimeSoundReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aReadableFileStaysQuietAndThePathIsNotRead() {
        let path = "/tmp/Secret Buds.caf"
        #expect(ChimeSoundReadout.title(source: .customFile(path: path), fellBack: false, note: "Secret Buds") == "")
        #expect(ChimeSoundReadout.title(source: .customFile(path: path), fellBack: false, note: "\u{200B}") == "")
        #expect(ChimeSoundResolver.soundReadout(event: .close, path: path, readable: true, note: "Secret Buds") == "")
        let builtIn = ChimeSoundReadout.title(source: .synthesizedDefault, fellBack: false, note: "")
        #expect(builtIn == "Built-in")
        #expect(!builtIn.contains("Secret"))
        #expect(!builtIn.contains("caf"))
        #expect(!builtIn.contains("close"))
    }

    @Test func anEmptyPathSpeaksBuiltInAndANoteKeepsTheThreeScalars() {
        #expect(ChimeSoundReadout.title(source: .synthesizedDefault, fellBack: false, note: " \t\n\r\u{00A0}") == "Built-in")
        #expect(ChimeSoundReadout.title(source: .synthesizedDefault, fellBack: false, note: " lid ") == "Built-in lid")
        #expect(ChimeSoundReadout.title(source: .synthesizedDefault, fellBack: false, note: "\u{200B}") == "Built-in \u{200B}")
        #expect(ChimeSoundReadout.title(source: .synthesizedDefault, fellBack: false, note: " \u{200B} ") == "Built-in \u{200B}")
        #expect(ChimeSoundResolver.soundReadout(event: .open, path: nil, readable: false, note: "\t\u{200B}\n") == "Built-in \u{200B}")
        #expect(ChimeSoundResolver.soundReadout(event: .close, path: " \t\n\r\u{00A0}", readable: true, note: "") == "Built-in")
    }

    @Test func anUnreadableFileSpeaksMissing() {
        #expect(ChimeSoundReadout.title(source: .synthesizedDefault, fellBack: true, note: "") == "Missing")
        #expect(ChimeSoundReadout.title(source: .synthesizedDefault, fellBack: true, note: "lid") == "Missing lid")
        #expect(ChimeSoundReadout.title(source: .synthesizedDefault, fellBack: true, note: "\u{000B}") == "Missing \u{000B}")
        #expect(ChimeSoundReadout.title(source: .synthesizedDefault, fellBack: true, note: "\n\u{200B}\r") == "Missing \u{200B}")
        #expect(ChimeSoundResolver.soundReadout(event: .open, path: "/tmp/a.caf", readable: false, note: "\u{000B}lid") == "Missing \u{000B}lid")
    }

    @Test func anUnreadableFileKeepsIdeographicSpace() {
        #expect(ChimeSoundReadout.title(source: .synthesizedDefault, fellBack: true, note: "\u{3000}") == "Missing \u{3000}")
        #expect(ChimeSoundReadout.title(source: .synthesizedDefault, fellBack: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Missing \u{3000}")
        #expect(ChimeSoundResolver.soundReadout(event: .close, path: "\u{200B}", readable: false, note: "\u{3000}lid") == "Missing \u{3000}lid")
        let missing = ChimeSoundResolver.soundReadout(event: .close, path: "/tmp/Secret Buds.caf", readable: false, note: "")
        #expect(missing == "Missing")
        #expect(!missing.contains("Secret"))
        #expect(!missing.contains("caf"))
    }
}

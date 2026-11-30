import Testing
@testable import ZeusCore

@Suite("Warm field quiet readout")
struct WarmFieldQuietReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(WarmFieldQuietReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(WarmFieldQuietReadout.blankScalars.count == 5)
        #expect(WarmFieldQuietReadout.blankScalars.contains(" "))
        #expect(WarmFieldQuietReadout.blankScalars.contains("\t"))
        #expect(WarmFieldQuietReadout.blankScalars.contains("\n"))
        #expect(WarmFieldQuietReadout.blankScalars.contains("\r"))
        #expect(WarmFieldQuietReadout.blankScalars.contains("\u{00A0}"))
        #expect(!WarmFieldQuietReadout.blankScalars.contains("\u{200B}"))
        #expect(!WarmFieldQuietReadout.blankScalars.contains("\u{000B}"))
        #expect(!WarmFieldQuietReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(WarmFieldQuietReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(WarmFieldQuietReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(WarmFieldQuietReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(WarmFieldQuietReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(WarmFieldQuietReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(WarmFieldQuietReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(WarmFieldQuietReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(WarmFieldQuietReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(WarmFieldQuietReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(WarmFieldQuietReadout.trimmedNote("a\nb") == "a\nb")
        #expect(WarmFieldQuietReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(WarmFieldQuietReadout.trimmedNote("") == "")
        #expect(WarmFieldQuietReadout.trimmedNote(" lid ") == "lid")
        #expect(WarmFieldQuietReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aWriteThatMayProceedStaysQuietAndTheDictatedTextIsNotRead() {
        #expect(WarmFieldQuietReadout.title(secure: false, wordsEmpty: false, note: "open slack") == "")
        #expect(WarmFieldQuietReadout.title(secure: false, wordsEmpty: false, note: "\u{200B}") == "")
        #expect(WarmFieldInsertBox.quietReadout(text: "open slack", secure: false, note: "open slack") == "")
        #expect(WarmFieldInsertBox.quietReadout(text: "\u{200B}", secure: false, note: "") == "")
        let spoken = WarmFieldInsertBox.quietReadout(text: "open slack", secure: false, note: "password")
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("open"))
        #expect(!spoken.contains("slack"))
        #expect(!spoken.contains("password"))
    }

    @Test func aSecureFieldSpeaksSecretAndKeepsTheThreeScalars() {
        #expect(WarmFieldQuietReadout.title(secure: true, wordsEmpty: false, note: " \t\n\r\u{00A0}") == "Secret")
        #expect(WarmFieldQuietReadout.title(secure: true, wordsEmpty: true, note: " lid ") == "Secret lid")
        #expect(WarmFieldQuietReadout.title(secure: true, wordsEmpty: false, note: "\u{200B}") == "Secret \u{200B}")
        #expect(WarmFieldQuietReadout.title(secure: true, wordsEmpty: false, note: " \u{200B} ") == "Secret \u{200B}")
        #expect(WarmFieldQuietReadout.title(secure: true, wordsEmpty: false, note: "\u{000B}") == "Secret \u{000B}")
        #expect(WarmFieldQuietReadout.title(secure: true, wordsEmpty: false, note: "\u{3000}") == "Secret \u{3000}")
        #expect(WarmFieldQuietReadout.title(secure: true, wordsEmpty: false, note: "\u{00A0}\u{3000}\u{00A0}") == "Secret \u{3000}")
        #expect(WarmFieldInsertBox.quietReadout(text: "hunter2", secure: true, note: "\t\u{200B}\n") == "Secret \u{200B}")
        let spoken = WarmFieldInsertBox.quietReadout(text: "hunter2", secure: true, note: "")
        #expect(spoken == "Secret")
        #expect(!spoken.contains("hunter"))
    }

    @Test func emptyWordsSpeakQuietAndAVerticalTabInTheNoteStays() {
        #expect(WarmFieldQuietReadout.title(secure: false, wordsEmpty: true, note: "") == "Quiet")
        #expect(WarmFieldQuietReadout.title(secure: false, wordsEmpty: true, note: " \t\n\r\u{00A0}") == "Quiet")
        #expect(WarmFieldQuietReadout.title(secure: false, wordsEmpty: true, note: "\u{000B}") == "Quiet \u{000B}")
        #expect(WarmFieldQuietReadout.title(secure: false, wordsEmpty: true, note: "\n\u{200B}\r") == "Quiet \u{200B}")
        #expect(WarmFieldInsertBox.quietReadout(text: " \t\n\r\u{00A0}", secure: false, note: "") == "Quiet")
        #expect(WarmFieldInsertBox.quietReadout(text: "\u{000B}", secure: false, note: "\u{000B}lid") == "Quiet \u{000B}lid")
        #expect(WarmFieldInsertBox.quietReadout(text: "\u{3000}", secure: false, note: "\u{3000}") == "Quiet \u{3000}")
        let spoken = WarmFieldInsertBox.quietReadout(text: "   ", secure: false, note: "")
        #expect(spoken == "Quiet")
        #expect(!spoken.contains(" "))
    }
}

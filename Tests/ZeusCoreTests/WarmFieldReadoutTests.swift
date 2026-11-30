import Testing
@testable import ZeusCore

@Suite("Warm field readout")
struct WarmFieldReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(WarmFieldReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(WarmFieldReadout.blankScalars.count == 5)
        #expect(WarmFieldReadout.blankScalars.contains(" "))
        #expect(WarmFieldReadout.blankScalars.contains("\t"))
        #expect(WarmFieldReadout.blankScalars.contains("\n"))
        #expect(WarmFieldReadout.blankScalars.contains("\r"))
        #expect(WarmFieldReadout.blankScalars.contains("\u{00A0}"))
        #expect(!WarmFieldReadout.blankScalars.contains("\u{200B}"))
        #expect(!WarmFieldReadout.blankScalars.contains("\u{000B}"))
        #expect(!WarmFieldReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(WarmFieldReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(WarmFieldReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(WarmFieldReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(WarmFieldReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(WarmFieldReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(WarmFieldReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(WarmFieldReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(WarmFieldReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(WarmFieldReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(WarmFieldReadout.trimmedNote("a\nb") == "a\nb")
        #expect(WarmFieldReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(WarmFieldReadout.trimmedNote("") == "")
        #expect(WarmFieldReadout.trimmedNote(" lid ") == "lid")
        #expect(WarmFieldReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anEmptyOrSecretWriteStaysQuietAndTheWordsAreNotRead() {
        #expect(WarmFieldReadout.title(writing: false, atCaret: false, note: "secret words") == "")
        #expect(WarmFieldReadout.title(writing: false, atCaret: true, note: "\u{200B}") == "")
        let secure = WarmFieldInsert.warmFieldReadout(
            text: "secret words", current: "", valueSettable: true,
            selectedTextSettable: true, secure: true, note: "secret words"
        )
        #expect(secure == "")
        #expect(!secure.contains("secret"))
        #expect(!secure.contains("words"))
        let blank = WarmFieldInsert.warmFieldReadout(
            text: " \t\n\r\u{00A0}", current: "kept", valueSettable: true,
            selectedTextSettable: true, secure: false, note: "secret words"
        )
        #expect(blank == "")
        #expect(!blank.contains("secret"))
        let wideOnly = WarmFieldInsert.warmFieldReadout(
            text: "\u{3000}", current: "", valueSettable: true,
            selectedTextSettable: true, secure: false
        )
        #expect(wideOnly == "")
    }

    @Test func anEmptyFieldSpeaksReplaceAndANoteKeepsTheThreeScalars() {
        #expect(WarmFieldReadout.title(writing: true, atCaret: false, note: " \t\n\r\u{00A0}") == "Replace")
        #expect(WarmFieldReadout.title(writing: true, atCaret: false, note: " lid ") == "Replace lid")
        #expect(WarmFieldReadout.title(writing: true, atCaret: false, note: "\u{200B}") == "Replace \u{200B}")
        #expect(WarmFieldReadout.title(writing: true, atCaret: false, note: " \u{200B} ") == "Replace \u{200B}")
        #expect(WarmFieldReadout.title(writing: true, atCaret: false, note: "\u{000B}") == "Replace \u{000B}")
        let spoken = WarmFieldInsert.warmFieldReadout(
            text: "hello", current: "", valueSettable: true,
            selectedTextSettable: true, secure: false, note: "\t\u{200B}\n"
        )
        #expect(spoken == "Replace \u{200B}")
        #expect(!spoken.contains("hello"))
        let zwsp = WarmFieldInsert.warmFieldReadout(
            text: "\u{200B}", current: "", valueSettable: true,
            selectedTextSettable: false, secure: false, note: ""
        )
        #expect(zwsp == "Replace")
        #expect(!zwsp.contains("\u{200B}"))
    }

    @Test func aFieldThatAlreadyHoldsTextSpeaksCaret() {
        #expect(WarmFieldReadout.title(writing: true, atCaret: true, note: "") == "Caret")
        #expect(WarmFieldReadout.title(writing: true, atCaret: true, note: "lid") == "Caret lid")
        #expect(WarmFieldReadout.title(writing: true, atCaret: true, note: "\u{3000}") == "Caret \u{3000}")
        #expect(WarmFieldReadout.title(writing: true, atCaret: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Caret \u{3000}")
        #expect(WarmFieldReadout.title(writing: true, atCaret: true, note: "\n\u{200B}\r") == "Caret \u{200B}")
        let spoken = WarmFieldInsert.warmFieldReadout(
            text: "again", current: "hello", valueSettable: true,
            selectedTextSettable: true, secure: false, note: "\u{000B}lid"
        )
        #expect(spoken == "Caret \u{000B}lid")
        #expect(!spoken.contains("again"))
        #expect(!spoken.contains("hello"))
        let already = WarmFieldInsert.warmFieldReadout(
            text: "again", current: "\u{200B}", valueSettable: true,
            selectedTextSettable: true, secure: false, note: "\u{3000}"
        )
        #expect(already == "Caret \u{3000}")
    }

    @Test func aWholeValueFallbackSpeaksReplaceWhenTheCaretCannotTakeText() {
        let spoken = WarmFieldInsert.warmFieldReadout(
            text: "again", current: "hello", valueSettable: true,
            selectedTextSettable: false, secure: false, note: " \t\n\r\u{00A0}"
        )
        #expect(spoken == "Replace")
        #expect(!spoken.contains("again"))
        #expect(!spoken.contains("hello"))
        let neither = WarmFieldInsert.warmFieldReadout(
            text: "again", current: "", valueSettable: false,
            selectedTextSettable: false, secure: false, note: "lid"
        )
        #expect(neither == "")
        #expect(!neither.contains("again"))
    }
}

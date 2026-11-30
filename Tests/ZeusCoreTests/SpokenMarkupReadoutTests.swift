import Testing
@testable import ZeusCore

@Suite("Spoken markup readout")
struct SpokenMarkupReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(SpokenMarkupReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(SpokenMarkupReadout.blankScalars.count == 5)
        #expect(SpokenMarkupReadout.blankScalars.contains(" "))
        #expect(SpokenMarkupReadout.blankScalars.contains("\t"))
        #expect(SpokenMarkupReadout.blankScalars.contains("\n"))
        #expect(SpokenMarkupReadout.blankScalars.contains("\r"))
        #expect(SpokenMarkupReadout.blankScalars.contains("\u{00A0}"))
        #expect(!SpokenMarkupReadout.blankScalars.contains("\u{200B}"))
        #expect(!SpokenMarkupReadout.blankScalars.contains("\u{000B}"))
        #expect(!SpokenMarkupReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(SpokenMarkupReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(SpokenMarkupReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(SpokenMarkupReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(SpokenMarkupReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(SpokenMarkupReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(SpokenMarkupReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(SpokenMarkupReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(SpokenMarkupReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(SpokenMarkupReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(SpokenMarkupReadout.trimmedNote("a\nb") == "a\nb")
        #expect(SpokenMarkupReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(SpokenMarkupReadout.trimmedNote("") == "")
        #expect(SpokenMarkupReadout.trimmedNote(" lid ") == "lid")
        #expect(SpokenMarkupReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUnchangedUtteranceStaysQuietAndTheWordsAreNotRead() {
        #expect(SpokenMarkupReadout.title(changed: false, mark: .paragraph, note: "Secret words") == "")
        #expect(SpokenMarkupReadout.title(changed: false, mark: .kept, note: "\u{200B}") == "")
        let before = "The main point is speed"
        let after = SpokenDictationMarkup.apply(before)
        #expect(after == before)
        let quiet = SpokenDictationMarkup.markupReadout(before: before, after: after, note: "Secret words")
        #expect(quiet == "")
        #expect(!quiet.contains("Secret"))
        #expect(!quiet.contains("point"))
        #expect(SpokenDictationMarkup.markupReadout(before: "Secret words", after: "Secret words", note: "Secret words") == "")
    }

    @Test func aParagraphWinsAndANoteKeepsTheThreeScalars() {
        let before = "hello new paragraph world question mark"
        let after = SpokenDictationMarkup.apply(before)
        #expect(after == "hello\n\nworld?")
        #expect(SpokenMarkupReadout.landedMark(before: before, after: after) == .paragraph)
        #expect(SpokenDictationMarkup.markupReadout(before: before, after: after, note: " \t\n\r\u{00A0}") == "Paragraph")
        #expect(SpokenMarkupReadout.title(changed: true, mark: .paragraph, note: " lid ") == "Paragraph lid")
        #expect(SpokenMarkupReadout.title(changed: true, mark: .paragraph, note: "\u{200B}") == "Paragraph \u{200B}")
        #expect(SpokenMarkupReadout.title(changed: true, mark: .paragraph, note: " \u{200B} ") == "Paragraph \u{200B}")
        let spoken = SpokenDictationMarkup.markupReadout(before: before, after: after, note: "\t\u{200B}\n")
        #expect(spoken == "Paragraph \u{200B}")
        #expect(!spoken.contains("hello"))
        #expect(!spoken.contains("question"))
    }

    @Test func aLineAndAQuestionSpeak() {
        let lineBefore = "one new line two"
        let lineAfter = SpokenDictationMarkup.apply(lineBefore)
        #expect(lineAfter == "one\ntwo")
        #expect(SpokenMarkupReadout.landedMark(before: lineBefore, after: lineAfter) == .line)
        #expect(SpokenDictationMarkup.markupReadout(before: lineBefore, after: lineAfter, note: "") == "Line")
        #expect(SpokenMarkupReadout.title(changed: true, mark: .line, note: "\u{000B}") == "Line \u{000B}")
        #expect(SpokenDictationMarkup.markupReadout(before: lineBefore, after: lineAfter, note: "\n\u{200B}\r") == "Line \u{200B}")
        let questionBefore = "really question mark"
        let questionAfter = SpokenDictationMarkup.apply(questionBefore)
        #expect(questionAfter == "really?")
        #expect(SpokenMarkupReadout.landedMark(before: questionBefore, after: questionAfter) == .question)
        #expect(SpokenDictationMarkup.markupReadout(before: questionBefore, after: questionAfter, note: "\u{000B}lid") == "Question \u{000B}lid")
        #expect(!SpokenDictationMarkup.markupReadout(before: lineBefore, after: lineAfter).contains("one"))
        #expect(!SpokenDictationMarkup.markupReadout(before: questionBefore, after: questionAfter).contains("really"))
    }

    @Test func aStopACommaAndAKeptWordSpeak() {
        let stopBefore = "Done full stop"
        let stopAfter = SpokenDictationMarkup.apply(stopBefore)
        #expect(stopAfter == "Done.")
        #expect(SpokenMarkupReadout.landedMark(before: stopBefore, after: stopAfter) == .stop)
        #expect(SpokenDictationMarkup.markupReadout(before: stopBefore, after: stopAfter, note: "\u{3000}") == "Stop \u{3000}")
        let commaBefore = "wait comma pause"
        let commaAfter = SpokenDictationMarkup.apply(commaBefore)
        #expect(commaAfter == "wait, pause")
        #expect(SpokenMarkupReadout.landedMark(before: commaBefore, after: commaAfter) == .comma)
        #expect(SpokenDictationMarkup.markupReadout(before: commaBefore, after: commaAfter, note: "\u{00A0}\u{3000}\u{00A0}") == "Comma \u{3000}")
        let keptBefore = "I said literal period"
        let keptAfter = SpokenDictationMarkup.apply(keptBefore)
        #expect(keptAfter == "I said period")
        #expect(SpokenMarkupReadout.landedMark(before: keptBefore, after: keptAfter) == .kept)
        let kept = SpokenDictationMarkup.markupReadout(before: keptBefore, after: keptAfter, note: "\u{3000}lid")
        #expect(kept == "Kept \u{3000}lid")
        #expect(!kept.contains("period"))
        #expect(!kept.contains("said"))
        #expect(SpokenMarkupReadout.title(changed: true, mark: .stop, note: " \t\n\r\u{00A0}") == "Stop")
    }
}

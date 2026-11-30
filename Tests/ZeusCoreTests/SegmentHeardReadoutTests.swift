import Foundation
import Testing
@testable import ZeusCore

@Suite("Segment heard readout")
struct SegmentHeardReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(SegmentHeardReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(SegmentHeardReadout.blankScalars.count == 5)
        #expect(SegmentHeardReadout.blankScalars.contains(" "))
        #expect(SegmentHeardReadout.blankScalars.contains("\t"))
        #expect(SegmentHeardReadout.blankScalars.contains("\n"))
        #expect(SegmentHeardReadout.blankScalars.contains("\r"))
        #expect(SegmentHeardReadout.blankScalars.contains("\u{00A0}"))
        #expect(!SegmentHeardReadout.blankScalars.contains("\u{200B}"))
        #expect(!SegmentHeardReadout.blankScalars.contains("\u{000B}"))
        #expect(!SegmentHeardReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(SegmentHeardReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(SegmentHeardReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(SegmentHeardReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(SegmentHeardReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(SegmentHeardReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(SegmentHeardReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(SegmentHeardReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(SegmentHeardReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(SegmentHeardReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(SegmentHeardReadout.trimmedNote("a\nb") == "a\nb")
        #expect(SegmentHeardReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(SegmentHeardReadout.trimmedNote("") == "")
        #expect(SegmentHeardReadout.trimmedNote(" lid ") == "lid")
        #expect(SegmentHeardReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aQuietSegmenterStaysQuiet() {
        #expect(SegmentHeardReadout.title(speaking: false, note: "Secret Buds") == "")
        #expect(SegmentHeardReadout.title(speaking: false, note: "\u{200B}") == "")
        #expect(SegmentHeardReadout.title(speaking: false, note: " \t\n\r\u{00A0}") == "")
        let quiet = PolyglotSegmenter()
        let spoken = quiet.heard(note: "Secret Buds")
        #expect(spoken == "")
        #expect(!spoken.contains("Secret"))
        #expect(!quiet.isSpeaking)
    }

    @Test func hearingDropsABlankNote() {
        #expect(SegmentHeardReadout.title(speaking: true, note: "") == "Hearing")
        #expect(SegmentHeardReadout.title(speaking: true, note: " \t\n\r\u{00A0}") == "Hearing")
        var segmenter = PolyglotSegmenter()
        _ = segmenter.feed(Array(repeating: Float(0.2), count: 960))
        #expect(segmenter.isSpeaking)
        #expect(segmenter.heard() == "Hearing")
        #expect(segmenter.heard(note: " \t\n\r\u{00A0}") == "Hearing")
        #expect(!segmenter.heard().contains("0.2"))
    }

    @Test func aNoteKeepsTheThreeScalars() {
        #expect(SegmentHeardReadout.title(speaking: true, note: "\u{200B}") == "Hearing \u{200B}")
        #expect(SegmentHeardReadout.title(speaking: true, note: " \u{200B} ") == "Hearing \u{200B}")
        #expect(SegmentHeardReadout.title(speaking: true, note: "\t\u{200B}\n") == "Hearing \u{200B}")
        #expect(SegmentHeardReadout.title(speaking: true, note: "\u{000B}") == "Hearing \u{000B}")
        #expect(SegmentHeardReadout.title(speaking: true, note: "\u{3000}") == "Hearing \u{3000}")
        #expect(SegmentHeardReadout.title(speaking: true, note: "\n\u{200B}\r") == "Hearing \u{200B}")
        #expect(SegmentHeardReadout.title(speaking: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Hearing \u{3000}")
        var segmenter = PolyglotSegmenter()
        _ = segmenter.feed(Array(repeating: Float(0.2), count: 960))
        #expect(segmenter.heard(note: "\u{000B}lid") == "Hearing \u{000B}lid")
        #expect(!segmenter.heard(note: "lid").contains("0.2"))
    }
}

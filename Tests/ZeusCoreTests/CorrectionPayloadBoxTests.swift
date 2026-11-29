import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the payload trim inside `TextInsertionReceipt.correctionPayload`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Correction payload box")
struct CorrectionPayloadBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(CorrectionPayloadBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(CorrectionPayloadBox.blankScalars.count == 5)
        #expect(CorrectionPayloadBox.blankScalars.contains(" "))
        #expect(CorrectionPayloadBox.blankScalars.contains("\t"))
        #expect(CorrectionPayloadBox.blankScalars.contains("\n"))
        #expect(CorrectionPayloadBox.blankScalars.contains("\r"))
        #expect(CorrectionPayloadBox.blankScalars.contains("\u{00A0}"))
        #expect(!CorrectionPayloadBox.blankScalars.contains("\u{200B}"))
        #expect(!CorrectionPayloadBox.blankScalars.contains("\u{000B}"))
        #expect(!CorrectionPayloadBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedPayload() {
        #expect(CorrectionPayloadBox.trimmedPayload("\u{200B}") == "\u{200B}")
        #expect(CorrectionPayloadBox.trimmedPayload(" \u{200B} ") == "\u{200B}")
        #expect(CorrectionPayloadBox.trimmedPayload("\t\u{200B}\n") == "\u{200B}")
        #expect(CorrectionPayloadBox.trimmedPayload("\u{200B}hello") == "\u{200B}hello")
        #expect(CorrectionPayloadBox.trimmedPayload("hello\u{200B}") == "hello\u{200B}")
        #expect(CorrectionPayloadBox.trimmedPayload("k\u{200B}ey") == "k\u{200B}ey")
        #expect(CorrectionPayloadBox.trimmedPayload(" \t\n\r\u{00A0}") == "")
        #expect(CorrectionPayloadBox.trimmedPayload("") == "")
        #expect(CorrectionPayloadBox.trimmedPayload("\u{000B}hello") == "\u{000B}hello")
        #expect(CorrectionPayloadBox.trimmedPayload("\u{3000}hello") == "\u{3000}hello")
        #expect(CorrectionPayloadBox.trimmedPayload(" \thello\r\n") == "hello")
        #expect(CorrectionPayloadBox.trimmedPayload("\u{00A0}hello\u{00A0}") == "hello")
        #expect(CorrectionPayloadBox.trimmedPayload("hello") == "hello")
        #expect(CorrectionPayloadBox.trimmedPayload("\n") == "")
        #expect(CorrectionPayloadBox.trimmedPayload("\r") == "")
        #expect(CorrectionPayloadBox.trimmedPayload("\n\u{200B}\r") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysInTheCorrectionPayload() {
        #expect(TextInsertionReceipt.correctionPayload("no, i meant hello\u{200B}") == "hello\u{200B}")
        #expect(TextInsertionReceipt.correctionPayload("no, i meant \u{200B}hello") == "\u{200B}hello")
        #expect(TextInsertionReceipt.correctionPayload("no, i meant hello\u{3000}") == "hello\u{3000}")
        #expect(TextInsertionReceipt.correctionPayload("no, i meant hello\u{000B}") == "hello\u{000B}")
        #expect(TextInsertionReceipt.correctionPayload("no, i meant hello\n\u{200B}\r") == "hello\n\u{200B}")
        #expect(TextInsertionReceipt.correctionPayload("no, i meant hello\n") == "hello")
        #expect(TextInsertionReceipt.correctionPayload("no, i meant hello\r") == "hello")
        #expect(TextInsertionReceipt.correctionPayload("no, i meant \u{00A0}hello\u{00A0}") == "hello")
        #expect(TextInsertionReceipt.correctionPayload("no, i meant  \thello\r\n") == "hello")
        #expect(TextInsertionReceipt.correctionPayload("no, i meant k\u{200B}ey") == "k\u{200B}ey")
        #expect(TextInsertionReceipt.correctionPayload("no, i meant \u{200B}") == nil)
        #expect(TextInsertionReceipt.correctionPayload("No, I meant send the entire letter to María.") == "send the entire letter to María.")
        #expect(TextInsertionReceipt.correctionPayload(" NO. I MEANT 🚀 tomorrow! ") == "🚀 tomorrow!")
    }
}

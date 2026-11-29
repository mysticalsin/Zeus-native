import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on a WhisperKit CLI line trim.
/// These tests name the blanks. Linux `CharacterSet.whitespaces` treats U+200B as blank.
/// `WhisperKitCLI.clean` still splits on newlines before that trim, so U+000B does not reach the box.
/// The box trim itself keeps U+000B and U+3000. The scratch-tail trim is not this box.
@Suite("WhisperKit clean box")
struct WhisperKitCleanBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(WhisperKitCleanBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(WhisperKitCleanBox.blankScalars.count == 5)
        #expect(WhisperKitCleanBox.blankScalars.contains(" "))
        #expect(WhisperKitCleanBox.blankScalars.contains("\t"))
        #expect(WhisperKitCleanBox.blankScalars.contains("\n"))
        #expect(WhisperKitCleanBox.blankScalars.contains("\r"))
        #expect(WhisperKitCleanBox.blankScalars.contains("\u{00A0}"))
        #expect(!WhisperKitCleanBox.blankScalars.contains("\u{200B}"))
        #expect(!WhisperKitCleanBox.blankScalars.contains("\u{000B}"))
        #expect(!WhisperKitCleanBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(WhisperKitCleanBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(WhisperKitCleanBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(WhisperKitCleanBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(WhisperKitCleanBox.trimmedLine("\u{200B}Zeus") == "\u{200B}Zeus")
        #expect(WhisperKitCleanBox.trimmedLine("Zeus\u{200B}") == "Zeus\u{200B}")
        #expect(WhisperKitCleanBox.trimmedLine("Ze\u{200B}us") == "Ze\u{200B}us")
        #expect(WhisperKitCleanBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(WhisperKitCleanBox.trimmedLine("") == "")
        #expect(WhisperKitCleanBox.trimmedLine("\u{000B}Zeus") == "\u{000B}Zeus")
        #expect(WhisperKitCleanBox.trimmedLine("\u{3000}Zeus") == "\u{3000}Zeus")
        #expect(WhisperKitCleanBox.trimmedLine(" \tZeus\r\n") == "Zeus")
        #expect(WhisperKitCleanBox.trimmedLine("\u{00A0}Zeus\u{00A0}") == "Zeus")
        #expect(WhisperKitCleanBox.trimmedLine("Zeus") == "Zeus")
        #expect(WhisperKitCleanBox.trimmedLine("\n") == "")
        #expect(WhisperKitCleanBox.trimmedLine("\r") == "")
        #expect(WhisperKitCleanBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(WhisperKitCleanBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(WhisperKitCleanBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(WhisperKitCleanBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(WhisperKitCleanBox.trimmedLine("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysWhenTheCLILineIsCleaned() {
        #expect(WhisperKitCLI.clean("Loading models\nTranscription:\n\n<|startoftranscript|> Hello Zeus. [BLANK_AUDIO]\n") == "Hello Zeus.")
        #expect(WhisperKitCLI.clean(" Bonjour à tous.\n") == "Bonjour à tous.")
        #expect(WhisperKitCLI.clean("Hello\n \nZeus") == "Hello Zeus")
        #expect(WhisperKitCLI.clean(" \t\n\r\u{00A0}") == "")
        #expect(WhisperKitCLI.clean("\u{200B}") == "\u{200B}")
        #expect(WhisperKitCLI.clean(" \u{200B} ") == "\u{200B}")
        #expect(WhisperKitCLI.clean("\t\u{200B}\n") == "\u{200B}")
        #expect(WhisperKitCLI.clean("\u{200B}Zeus") == "\u{200B}Zeus")
        #expect(WhisperKitCLI.clean("Zeus\u{200B}") == "Zeus\u{200B}")
        #expect(WhisperKitCLI.clean("Zeus\u{200B}\nhello") == "Zeus\u{200B} hello")
        #expect(WhisperKitCLI.clean("Hello\n \u{200B} \nZeus") == "Hello \u{200B} Zeus")
        #expect(WhisperKitCLI.clean("Transcription:\n\u{200B}Hello") == "\u{200B}Hello")
        #expect(WhisperKitCLI.clean("Loading models\nTranscription:\n\n<|startoftranscript|> \u{200B}Hello Zeus. [BLANK_AUDIO]\n") == "\u{200B}Hello Zeus.")
        #expect(WhisperKitCLI.clean("\u{00A0}Hello\u{00A0}") == "Hello")
        #expect(WhisperKitCLI.clean("\u{3000}Zeus") == "\u{3000}Zeus")
        #expect(WhisperKitCLI.clean("\u{3000}") == "\u{3000}")
        #expect(WhisperKitCLI.clean("\u{000B}Zeus") == "Zeus")
        #expect(WhisperKitCLI.clean("\u{000B}") == "")
    }
}

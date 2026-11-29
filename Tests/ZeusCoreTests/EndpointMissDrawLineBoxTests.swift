import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `EndpointMissDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Endpoint miss line box")
struct EndpointMissDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(EndpointMissDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(EndpointMissDrawLineBox.blankScalars.count == 5)
        #expect(EndpointMissDrawLineBox.blankScalars.contains(" "))
        #expect(EndpointMissDrawLineBox.blankScalars.contains("\t"))
        #expect(EndpointMissDrawLineBox.blankScalars.contains("\n"))
        #expect(EndpointMissDrawLineBox.blankScalars.contains("\r"))
        #expect(EndpointMissDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!EndpointMissDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!EndpointMissDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!EndpointMissDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(EndpointMissDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(EndpointMissDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(EndpointMissDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(EndpointMissDrawLineBox.trimmedLine("\u{200B}Endpoint") == "\u{200B}Endpoint")
        #expect(EndpointMissDrawLineBox.trimmedLine("Endpoint\u{200B}") == "Endpoint\u{200B}")
        #expect(EndpointMissDrawLineBox.trimmedLine("H\u{200B}i") == "H\u{200B}i")
        #expect(EndpointMissDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(EndpointMissDrawLineBox.trimmedLine("") == "")
        #expect(EndpointMissDrawLineBox.trimmedLine("\u{000B}Endpoint") == "\u{000B}Endpoint")
        #expect(EndpointMissDrawLineBox.trimmedLine("\u{3000}Endpoint") == "\u{3000}Endpoint")
        #expect(EndpointMissDrawLineBox.trimmedLine(" \tEndpoint\r\n") == "Endpoint")
        #expect(EndpointMissDrawLineBox.trimmedLine("\u{00A0}Endpoint\u{00A0}") == "Endpoint")
        #expect(EndpointMissDrawLineBox.trimmedLine("Endpoint") == "Endpoint")
        #expect(EndpointMissDrawLineBox.trimmedLine("\n") == "")
        #expect(EndpointMissDrawLineBox.trimmedLine("\r") == "")
        #expect(EndpointMissDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(EndpointMissDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(EndpointMissDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheEndpointLine() {
        let line = EndpointMissDraw.setup
        #expect(EndpointMissDraw.from(line: "\u{200B}" + line) == nil)
        #expect(EndpointMissDraw.from(line: line + "\u{200B}") == nil)
        #expect(EndpointMissDraw.from(line: " \u{200B}" + line) == nil)
        #expect(EndpointMissDraw.from(line: "\u{000B}" + line) == nil)
        #expect(EndpointMissDraw.from(line: "\u{3000}" + line) == nil)
        #expect(EndpointMissDraw.from(line: "\u{200B}") == nil)
        #expect(EndpointMissDraw.from(line: " " + line + " ") != nil)
        #expect(EndpointMissDraw.from(line: "\t" + line + "\r") != nil)
        #expect(EndpointMissDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(EndpointMissDraw.from(line: "\n" + line) != nil)
        #expect(EndpointMissDraw.from(line: line) != nil)
        let planned = EndpointMissDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Endpoint")
    }
}

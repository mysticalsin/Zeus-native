import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the line trim inside `PolyglotOffDraw.from`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Polyglot off line box")
struct PolyglotOffDrawLineBoxTests {
    private func cards(_ plan: PolyglotOffDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(PolyglotOffDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(PolyglotOffDrawLineBox.blankScalars.count == 5)
        #expect(PolyglotOffDrawLineBox.blankScalars.contains(" "))
        #expect(PolyglotOffDrawLineBox.blankScalars.contains("\t"))
        #expect(PolyglotOffDrawLineBox.blankScalars.contains("\n"))
        #expect(PolyglotOffDrawLineBox.blankScalars.contains("\r"))
        #expect(PolyglotOffDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!PolyglotOffDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!PolyglotOffDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!PolyglotOffDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(PolyglotOffDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(PolyglotOffDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\u{200B}Polyglot") == "\u{200B}Polyglot")
        #expect(PolyglotOffDrawLineBox.trimmedLine("Polyglot\u{200B}") == "Polyglot\u{200B}")
        #expect(PolyglotOffDrawLineBox.trimmedLine("P\u{200B}olyglot") == "P\u{200B}olyglot")
        #expect(PolyglotOffDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(PolyglotOffDrawLineBox.trimmedLine("") == "")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\u{000B}Polyglot") == "\u{000B}Polyglot")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\u{3000}Polyglot") == "\u{3000}Polyglot")
        #expect(PolyglotOffDrawLineBox.trimmedLine(" \tPolyglot\r\n") == "Polyglot")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\u{00A0}Polyglot\u{00A0}") == "Polyglot")
        #expect(PolyglotOffDrawLineBox.trimmedLine("Polyglot") == "Polyglot")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\n") == "")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\r") == "")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(PolyglotOffDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(PolyglotOffDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOffThePolyglotOffLine() {
        let line = PolyglotOffDraw.line
        #expect(PolyglotOffDraw.from(line: "\u{200B}" + line) == nil)
        #expect(PolyglotOffDraw.from(line: line + "\u{200B}") == nil)
        #expect(PolyglotOffDraw.from(line: " \u{200B}" + line) == nil)
        #expect(PolyglotOffDraw.from(line: "\u{000B}" + line) == nil)
        #expect(PolyglotOffDraw.from(line: "\u{3000}" + line) == nil)
        #expect(PolyglotOffDraw.from(line: "\u{200B}") == nil)
        #expect(PolyglotOffDraw.from(line: " " + line + " ") != nil)
        #expect(PolyglotOffDraw.from(line: "\t" + line + "\r") != nil)
        #expect(PolyglotOffDraw.from(line: "\u{00A0}" + line + "\u{00A0}") != nil)
        #expect(PolyglotOffDraw.from(line: "\n" + line) != nil)
        #expect(PolyglotOffDraw.from(line: line) != nil)
        let planned = PolyglotOffDraw.from(line: " \t" + line + "\r\n")
        #expect(planned != nil)
        if let planned {
            #expect(cards(planned) == ["Translation", "Settings"])
            #expect(planned.boltCaption(at: 0) == "Translation")
            #expect(planned.boltCaption(at: ExplainBeatSchedule.gap) == "Settings")
            #expect(planned.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        }
    }
}

import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the word trim inside `PresentCard.words`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Present card word box")
struct PresentCardWordBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(PresentCardWordBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(PresentCardWordBox.blankScalars.count == 5)
        #expect(PresentCardWordBox.blankScalars.contains(" "))
        #expect(PresentCardWordBox.blankScalars.contains("\t"))
        #expect(PresentCardWordBox.blankScalars.contains("\n"))
        #expect(PresentCardWordBox.blankScalars.contains("\r"))
        #expect(PresentCardWordBox.blankScalars.contains("\u{00A0}"))
        #expect(!PresentCardWordBox.blankScalars.contains("\u{200B}"))
        #expect(!PresentCardWordBox.blankScalars.contains("\u{000B}"))
        #expect(!PresentCardWordBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedWord() {
        #expect(PresentCardWordBox.trimmedWord("\u{200B}") == "\u{200B}")
        #expect(PresentCardWordBox.trimmedWord(" \u{200B} ") == "\u{200B}")
        #expect(PresentCardWordBox.trimmedWord("\t\u{200B}\n") == "\u{200B}")
        #expect(PresentCardWordBox.trimmedWord("\u{200B}Export") == "\u{200B}Export")
        #expect(PresentCardWordBox.trimmedWord("Export\u{200B}") == "Export\u{200B}")
        #expect(PresentCardWordBox.trimmedWord("Ex\u{200B}port") == "Ex\u{200B}port")
        #expect(PresentCardWordBox.trimmedWord(" \t\n\r\u{00A0}") == "")
        #expect(PresentCardWordBox.trimmedWord("") == "")
        #expect(PresentCardWordBox.trimmedWord("\u{000B}Export") == "\u{000B}Export")
        #expect(PresentCardWordBox.trimmedWord("\u{3000}Export") == "\u{3000}Export")
        #expect(PresentCardWordBox.trimmedWord(" \tExport\r\n") == "Export")
        #expect(PresentCardWordBox.trimmedWord("\u{00A0}Export\u{00A0}") == "Export")
        #expect(PresentCardWordBox.trimmedWord("Export") == "Export")
        #expect(PresentCardWordBox.trimmedWord("\n") == "")
        #expect(PresentCardWordBox.trimmedWord("\r") == "")
        #expect(PresentCardWordBox.trimmedWord("\n\u{200B}\r") == "\u{200B}")
        #expect(PresentCardWordBox.trimmedWord("\n\u{200B}\n") == "\u{200B}")
        #expect(PresentCardWordBox.trimmedWord("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PresentCardWordBox.trimmedWord("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOnACardWord() {
        let kept = PresentCard(kind: .note, title: "\u{200B}Export", lines: [])
        #expect(kept.beats().map(\.spoken) == ["\u{200B}Export."])
        #expect(kept.beats().map(\.bolt) == ["Export"])
        #expect(kept.shown()?.spoken == "\u{200B}Export.")
        #expect(kept.shown()?.bolt == "Export")

        let trailing = PresentCard(kind: .note, title: "Export\u{200B}", lines: [])
        #expect(trailing.beats().map(\.spoken) == ["Export\u{200B}."])
        #expect(trailing.shown()?.spoken == "Export\u{200B}.")
        #expect(trailing.shown()?.bolt == "Export")

        let only = PresentCard(kind: .note, title: "\u{200B}", lines: [])
        #expect(only.beats().map(\.spoken) == ["\u{200B}."])
        #expect(only.beats().map(\.bolt) == ["Here"])
        #expect(only.shown()?.spoken == "\u{200B}.")
        #expect(only.shown()?.bolt == "Here")

        let wrapped = PresentCard(kind: .note, title: " \u{200B} ", lines: [])
        #expect(wrapped.beats().map(\.spoken) == ["\u{200B}."])
        #expect(wrapped.shown()?.spoken == "\u{200B}.")
        #expect(wrapped.shown()?.bolt == "Here")

        let tabbed = PresentCard(kind: .note, title: "\t\u{200B}\n", lines: [])
        #expect(tabbed.beats().map(\.spoken) == ["\u{200B}."])
        #expect(tabbed.shown()?.spoken == "\u{200B}.")

        let vertical = PresentCard(kind: .note, title: "\u{000B}Export", lines: [])
        #expect(vertical.beats().map(\.spoken) == ["\u{000B}Export."])
        #expect(vertical.shown()?.spoken == "\u{000B}Export.")
        #expect(vertical.shown()?.bolt == "Export")

        let ideographic = PresentCard(kind: .note, title: "\u{3000}Export", lines: [])
        #expect(ideographic.beats().map(\.spoken) == ["\u{3000}Export."])
        #expect(ideographic.shown()?.spoken == "\u{3000}Export.")
        #expect(ideographic.shown()?.bolt == "Export")

        let plain = PresentCard(kind: .note, title: " \tExport\r\n", lines: [])
        #expect(plain.beats().map(\.spoken) == ["Export."])
        #expect(plain.shown()?.spoken == "Export.")
        #expect(plain.shown()?.bolt == "Export")

        let nbsp = PresentCard(kind: .note, title: "\u{00A0}Export\u{00A0}", lines: [])
        #expect(nbsp.shown()?.spoken == "Export.")
        #expect(nbsp.beats().map(\.bolt) == ["Export"])

        let blank = PresentCard(kind: .list, title: " \t\n\r\u{00A0}", lines: ["\n", "\r", " "])
        #expect(blank.shown() == nil)
        #expect(blank.beats().isEmpty)

        let lineKept = PresentCard(kind: .note, title: " \t\n\r\u{00A0}", lines: ["\u{200B}Step"])
        #expect(lineKept.beats().map(\.spoken) == ["\u{200B}Step."])
        #expect(lineKept.beats().map(\.bolt) == ["Step"])
        #expect(lineKept.shown()?.spoken == "\u{200B}Step.")
        #expect(lineKept.shown()?.bolt == "Step")

        let both = PresentCard(kind: .steps, title: "\u{200B}One", lines: ["\u{3000}Two"])
        #expect(both.shown()?.spoken == "\u{200B}One. \u{3000}Two.")
        #expect(both.beats().map(\.spoken) == ["\u{200B}One.", "\u{3000}Two."])
        #expect(both.beats().map(\.bolt) == ["One", "Two"])
        #expect(both.shown()?.bolt == "One")
    }
}

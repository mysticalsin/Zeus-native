import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the short-line trim inside `KeepAwakeDraw.shortLine`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Keep awake line box")
struct KeepAwakeDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(KeepAwakeDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(KeepAwakeDrawLineBox.blankScalars.count == 5)
        #expect(KeepAwakeDrawLineBox.blankScalars.contains(" "))
        #expect(KeepAwakeDrawLineBox.blankScalars.contains("\t"))
        #expect(KeepAwakeDrawLineBox.blankScalars.contains("\n"))
        #expect(KeepAwakeDrawLineBox.blankScalars.contains("\r"))
        #expect(KeepAwakeDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!KeepAwakeDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!KeepAwakeDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!KeepAwakeDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        #expect(KeepAwakeDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(KeepAwakeDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(KeepAwakeDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(KeepAwakeDrawLineBox.trimmedLine("\u{200B}Awake") == "\u{200B}Awake")
        #expect(KeepAwakeDrawLineBox.trimmedLine("Awake\u{200B}") == "Awake\u{200B}")
        #expect(KeepAwakeDrawLineBox.trimmedLine("A\u{200B}i") == "A\u{200B}i")
        #expect(KeepAwakeDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(KeepAwakeDrawLineBox.trimmedLine("") == "")
        #expect(KeepAwakeDrawLineBox.trimmedLine("\u{000B}Awake") == "\u{000B}Awake")
        #expect(KeepAwakeDrawLineBox.trimmedLine("\u{3000}Awake") == "\u{3000}Awake")
        #expect(KeepAwakeDrawLineBox.trimmedLine(" \tAwake\r\n") == "Awake")
        #expect(KeepAwakeDrawLineBox.trimmedLine("\u{00A0}Awake\u{00A0}") == "Awake")
        #expect(KeepAwakeDrawLineBox.trimmedLine("Awake") == "Awake")
        #expect(KeepAwakeDrawLineBox.trimmedLine("\n") == "")
        #expect(KeepAwakeDrawLineBox.trimmedLine("\r") == "")
        #expect(KeepAwakeDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(KeepAwakeDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(KeepAwakeDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheBoltCaption() {
        #expect(caption("\u{200B}Awake") == "\u{200B}Awake")
        #expect(caption("Awake\u{200B}") == "Awake\u{200B}")
        #expect(caption(" \u{200B} ") == "\u{200B}")
        #expect(caption("\t\u{200B}\n") == "\u{200B}")
        #expect(caption("\u{200B}") == "\u{200B}")
        #expect(caption("On") == "On")
        #expect(KeepAwakeDraw.openEnded().boltCaption(at: ExplainBeatSchedule.gap) == "On")
        #expect(caption("\u{000B}Awake") == "Awake")
        #expect(caption("\u{3000}Awake") == "Awake")
        #expect(caption(" \tOn\r\n") == "On")
        #expect(caption("\u{00A0}On\u{00A0}") == "On")
    }

    private func caption(_ detail: String) -> String {
        let plan = KeepAwakeDraw(
            draw: TalkDraw(screen: 1, marks: []),
            schedule: ExplainBeatSchedule(indexes: [0, 1]),
            detail: detail
        )
        return plan.boltCaption(at: ExplainBeatSchedule.gap)
    }
}

import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on one field inside `ZeusTagParser.labelAndScreen`.
/// These tests name the blanks. Linux `CharacterSet.whitespaces` treats U+200B as blank.
@Suite("Label and screen box")
struct LabelAndScreenBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(LabelAndScreenBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(LabelAndScreenBox.blankScalars.count == 5)
        #expect(LabelAndScreenBox.blankScalars.contains(" "))
        #expect(LabelAndScreenBox.blankScalars.contains("\t"))
        #expect(LabelAndScreenBox.blankScalars.contains("\n"))
        #expect(LabelAndScreenBox.blankScalars.contains("\r"))
        #expect(LabelAndScreenBox.blankScalars.contains("\u{00A0}"))
        #expect(!LabelAndScreenBox.blankScalars.contains("\u{200B}"))
        #expect(!LabelAndScreenBox.blankScalars.contains("\u{000B}"))
        #expect(!LabelAndScreenBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedField() {
        #expect(LabelAndScreenBox.trimmedField("\u{200B}") == "\u{200B}")
        #expect(LabelAndScreenBox.trimmedField(" \u{200B} ") == "\u{200B}")
        #expect(LabelAndScreenBox.trimmedField("\t\u{200B}\n") == "\u{200B}")
        #expect(LabelAndScreenBox.trimmedField("\u{200B}Mail") == "\u{200B}Mail")
        #expect(LabelAndScreenBox.trimmedField("Mail\u{200B}") == "Mail\u{200B}")
        #expect(LabelAndScreenBox.trimmedField(" \t\n\r\u{00A0}") == "")
        #expect(LabelAndScreenBox.trimmedField("") == "")
        #expect(LabelAndScreenBox.trimmedField("\u{000B}Mail") == "\u{000B}Mail")
        #expect(LabelAndScreenBox.trimmedField("\u{3000}Mail") == "\u{3000}Mail")
        #expect(LabelAndScreenBox.trimmedField(" \tMail\r\n") == "Mail")
        #expect(LabelAndScreenBox.trimmedField("\u{00A0}Mail\u{00A0}") == "Mail")
        #expect(LabelAndScreenBox.trimmedField("Mail") == "Mail")
        #expect(LabelAndScreenBox.trimmedField("Ma\u{200B}il") == "Ma\u{200B}il")
        #expect(LabelAndScreenBox.trimmedField("\n") == "")
        #expect(LabelAndScreenBox.trimmedField("\r") == "")
        #expect(LabelAndScreenBox.trimmedField("\n\u{200B}\r") == "\u{200B}")
        #expect(LabelAndScreenBox.trimmedField("\u{3000}") == "\u{3000}")
        #expect(LabelAndScreenBox.trimmedField("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheLabel() {
        #expect(ZeusTagParser.labelAndScreen(["\u{200B}"]) == ("\u{200B}", nil))
        #expect(ZeusTagParser.labelAndScreen([" \u{200B} "]) == ("\u{200B}", nil))
        #expect(ZeusTagParser.labelAndScreen(["\t\u{200B}\n"]) == ("\u{200B}", nil))
        #expect(ZeusTagParser.labelAndScreen(["\u{200B}Mail"]) == ("\u{200B}Mail", nil))
        #expect(ZeusTagParser.labelAndScreen(["Mail\u{200B}"]) == ("Mail\u{200B}", nil))
        #expect(ZeusTagParser.labelAndScreen(["Ma\u{200B}il"]) == ("Ma\u{200B}il", nil))
        #expect(ZeusTagParser.labelAndScreen(["\u{3000}Mail"]) == ("\u{3000}Mail", nil))
        #expect(ZeusTagParser.labelAndScreen(["\u{000B}Mail"]) == ("\u{000B}Mail", nil))
        #expect(ZeusTagParser.labelAndScreen(["\u{3000}"]) == ("\u{3000}", nil))
        #expect(ZeusTagParser.labelAndScreen(["\u{000B}"]) == ("\u{000B}", nil))
        #expect(ZeusTagParser.labelAndScreen(["\n\u{200B}\r"]) == ("\u{200B}", nil))
        #expect(ZeusTagParser.labelAndScreen(["\u{200B}screen1"]) == ("\u{200B}screen1", nil))
        #expect(ZeusTagParser.labelAndScreen(["\u{00A0}Mail\u{00A0}"]) == ("Mail", nil))
        #expect(ZeusTagParser.labelAndScreen([" \tMail\r\n"]) == ("Mail", nil))
        #expect(ZeusTagParser.labelAndScreen(["Mail"]) == ("Mail", nil))
        #expect(ZeusTagParser.labelAndScreen(["\n"]) == (nil, nil))
        #expect(ZeusTagParser.labelAndScreen(["\r"]) == (nil, nil))
        #expect(ZeusTagParser.labelAndScreen([" \t\n\r\u{00A0}"]) == (nil, nil))
        #expect(ZeusTagParser.labelAndScreen([""]) == (nil, nil))
        #expect(ZeusTagParser.labelAndScreen(["   "]) == (nil, nil))
        #expect(ZeusTagParser.labelAndScreen([" screen2 "]) == (nil, 2))
        #expect(ZeusTagParser.labelAndScreen(["export button", "screen2"]) == ("export button", 2))
        #expect(ZeusTagParser.labelAndScreen(["\u{200B}", "screen1"]) == ("\u{200B}", 1))
        #expect(ZeusTagParser.parse("[POINT:10,20:\u{200B}Mail]").tags == [
            .point(PointTarget(x: 10, y: 20, label: "\u{200B}Mail")),
        ])
        #expect(ZeusTagParser.parse("[POINT:10,20:\u{200B}:screen1]").tags == [
            .point(PointTarget(x: 10, y: 20, label: "\u{200B}", screen: 1)),
        ])
        #expect(ZeusTagParser.parse("[POINT:10,20:\u{3000}Mail]").tags == [
            .point(PointTarget(x: 10, y: 20, label: "\u{3000}Mail")),
        ])
        #expect(ZeusTagParser.parse("[POINT:10,20:\u{000B}Mail]").tags == [
            .point(PointTarget(x: 10, y: 20, label: "\u{000B}Mail")),
        ])
        #expect(ZeusTagParser.parse("[HIGHLIGHT:1,2,3,4:\u{200B}toolbar]").tags == [
            .highlight(HighlightTarget(x: 1, y: 2, width: 3, height: 4, label: "\u{200B}toolbar")),
        ])
        #expect(ZeusTagParser.parse("[POINT:10,20:\u{00A0}Mail]").tags == [
            .point(PointTarget(x: 10, y: 20, label: "Mail")),
        ])
        #expect(ZeusTagParser.parse("[POINT:10,20: Mail ]").tags == [
            .point(PointTarget(x: 10, y: 20, label: "Mail")),
        ])
        #expect(ZeusTagParser.parse("[POINT:640,320:export button:screen2]").tags == [
            .point(PointTarget(x: 640, y: 320, label: "export button", screen: 2)),
        ])
        #expect(ZeusTagParser.parse("[POINT:10, 20:screen1]").tags == [
            .point(PointTarget(x: 10, y: 20, label: nil, screen: 1)),
        ])
        #expect(ZeusTagParser.parse("[POINT:\u{200B}10,20:Mail]").tags == [
            .point(PointTarget(x: 10, y: 20, label: "Mail")),
        ])
        #expect(ZeusTagParser.parse("[POINT:10,20:Mail\u{200B}]").tags == [
            .point(PointTarget(x: 10, y: 20, label: "Mail")),
        ])
        #expect(ZeusTagParser.parse("[POINT:10,20:\u{200B}]").tags == [
            .point(PointTarget(x: 10, y: 20, label: nil)),
        ])
        #expect(ZeusTagParser.parse("[POINT:10,20:\nMail]").tags == [
            .point(PointTarget(x: 10, y: 20, label: "Mail")),
        ])
        #expect(ZeusTagParser.parse(" \u{200B} ").spokenText == "")
    }
}

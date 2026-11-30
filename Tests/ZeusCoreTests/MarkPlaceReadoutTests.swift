import Foundation
import Testing
@testable import ZeusCore

@Suite("Mark place readout")
struct MarkPlaceReadoutTests {
    private func screen(_ id: String, _ frame: CGRect) -> MarkScreen {
        MarkScreen(id: id, frame: frame)
    }

    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(MarkPlaceReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(MarkPlaceReadout.blankScalars.count == 5)
        #expect(MarkPlaceReadout.blankScalars.contains(" "))
        #expect(MarkPlaceReadout.blankScalars.contains("\t"))
        #expect(MarkPlaceReadout.blankScalars.contains("\n"))
        #expect(MarkPlaceReadout.blankScalars.contains("\r"))
        #expect(MarkPlaceReadout.blankScalars.contains("\u{00A0}"))
        #expect(!MarkPlaceReadout.blankScalars.contains("\u{200B}"))
        #expect(!MarkPlaceReadout.blankScalars.contains("\u{000B}"))
        #expect(!MarkPlaceReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(MarkPlaceReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(MarkPlaceReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(MarkPlaceReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(MarkPlaceReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(MarkPlaceReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(MarkPlaceReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(MarkPlaceReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(MarkPlaceReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(MarkPlaceReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(MarkPlaceReadout.trimmedNote("a\nb") == "a\nb")
        #expect(MarkPlaceReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(MarkPlaceReadout.trimmedNote("") == "")
        #expect(MarkPlaceReadout.trimmedNote(" lid ") == "lid")
        #expect(MarkPlaceReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUnplacedMarkStaysQuietAndThePointIsNotRead() {
        let layout = MarkLayout { [] }
        let mark = MarkPin(number: 1, title: "Save", point: CGPoint(x: 20, y: 40))
        #expect(layout.placeReadout(mark, note: "Secret Save") == "")
        #expect(MarkPlaceReadout.title(kind: nil, note: "20") == "")
        #expect(MarkPlaceReadout.title(kind: nil, note: "\u{200B}") == "")
        let outside = MarkLayout { [screen("main", CGRect(x: 0, y: 0, width: 100, height: 80))] }
        let missed = outside.placeReadout(MarkPin(number: 4, title: "Save", point: CGPoint(x: 400, y: 40)))
        #expect(missed == "")
        #expect(!missed.contains("400"))
        #expect(!missed.contains("Save"))
        #expect(!missed.contains("main"))
        let broken = outside.placeReadout(MarkPin(number: 5, title: "Save", point: CGPoint(x: Double.nan, y: 10)), note: "lid")
        #expect(broken == "")
    }

    @Test func anInteriorMarkSaysSet() {
        let layout = MarkLayout { [screen("main", CGRect(x: 0, y: 0, width: 200, height: 100))] }
        let mark = MarkPin(number: 1, title: "Save", point: CGPoint(x: 20, y: 40))
        #expect(layout.placeReadout(mark, note: "") == "Set")
        #expect(layout.placeReadout(mark, note: " \t\n\r\u{00A0}") == "Set")
        #expect(layout.placeReadout(mark, note: " lid ") == "Set lid")
        #expect(layout.placeReadout(mark, note: "\u{000B}") == "Set \u{000B}")
        #expect(MarkPlaceReadout.title(kind: .set, note: "\n\u{200B}\r") == "Set \u{200B}")
        let left = layout.placeReadout(MarkPin(number: 3, title: "Left", point: CGPoint(x: 0, y: 40)))
        #expect(left == "Set")
        let spoken = layout.placeReadout(mark, note: "lid")
        #expect(!spoken.contains("20"))
        #expect(!spoken.contains("40"))
        #expect(!spoken.contains("Save"))
        #expect(!spoken.contains("main"))
    }

    @Test func aFarEdgeKeepsTheThreeScalars() {
        let layout = MarkLayout { [screen("only", CGRect(x: 0, y: 0, width: 100, height: 80))] }
        let rim = MarkPin(number: 1, title: "Edge", point: CGPoint(x: 100, y: 40))
        #expect(layout.placeReadout(rim, note: "\u{200B}") == "Far \u{200B}")
        #expect(layout.placeReadout(rim, note: " \u{200B} ") == "Far \u{200B}")
        #expect(layout.placeReadout(rim, note: " \t\n\r\u{00A0}") == "Far")
        let top = MarkPin(number: 2, title: "Top", point: CGPoint(x: 10, y: 80))
        #expect(layout.placeReadout(top, note: "\u{3000}") == "Far \u{3000}")
        #expect(layout.placeReadout(top, note: "\u{00A0}\u{3000}\u{00A0}") == "Far \u{3000}")
        #expect(layout.placeReadout(top, note: "\t\u{200B}\n") == "Far \u{200B}")
        let bare = layout.placeReadout(rim)
        #expect(bare == "Far")
        #expect(!bare.contains("100"))
        #expect(!bare.contains("80"))
        #expect(!bare.contains("Edge"))
        #expect(!bare.contains("only"))
    }

    @Test func aSharedEdgeSaysShared() {
        let layout = MarkLayout {
            [
                screen("left", CGRect(x: 0, y: 0, width: 100, height: 100)),
                screen("right", CGRect(x: 100, y: 0, width: 100, height: 100)),
            ]
        }
        let mark = MarkPin(number: 1, title: "Join", point: CGPoint(x: 100, y: 40))
        #expect(layout.placeReadout(mark, note: "") == "Shared")
        #expect(layout.placeReadout(mark, note: " lid ") == "Shared lid")
        #expect(layout.placeReadout(mark, note: "\u{000B}") == "Shared \u{000B}")
        #expect(layout.placeReadout(mark, note: "\u{3000}lid") == "Shared \u{3000}lid")
        let spoken = layout.placeReadout(mark, note: "\u{00A0}100\u{00A0}")
        #expect(spoken == "Shared 100")
        #expect(!spoken.contains("left"))
        #expect(!spoken.contains("right"))
        #expect(!spoken.contains("Join"))
        #expect(MarkPlaceReadout.title(kind: nil, note: "100") == "")
    }
}

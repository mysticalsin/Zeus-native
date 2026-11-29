import Testing
@testable import ZeusCore

struct BeamerPlaceDrawTests {
    private func cards(_ plan: BeamerPlaceDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func thePlaceIsTheSecondCard() {
        let home = BeamerPlaceDraw.plan(phase: "This Mac")
        #expect(cards(home) == ["Beamer", "This Mac"])
        #expect(BeamerPlaceAsk.line(phase: "This Mac") == "Input is on this Mac.")
        #expect(home.boltCaption(at: 0) == "Beamer")
        #expect(home.boltCaption(at: ExplainBeatSchedule.gap) == "This Mac")
        #expect(home.guideBolt(at: ExplainBeatSchedule.gap) == TalkDraw.Point(x: 920, y: 180))
        #expect(cards(BeamerPlaceDraw.plan(phase: "Driving", name: "MacBook")) == ["Beamer", "MacBook"])
        #expect(BeamerPlaceAsk.line(phase: "Driving", name: "MacBook") == "Your keyboard and mouse are on MacBook.")
        #expect(BeamerPlaceAsk.line(phase: "Driven", name: "Office") == "Office is driving this Mac.")
        #expect(BeamerPlaceAsk.line(phase: "Paused") == "Crossing is paused.")
        #expect(cards(BeamerPlaceDraw.plan(phase: "Driving", name: " ")) == ["Beamer", "Can't"])
        #expect(cards(BeamerPlaceDraw.plan(phase: "Banana")) == ["Beamer", "Can't"])
        #expect(BeamerPlaceAsk.line(phase: "") == "I can't see Beamer.")
    }

    @Test func commandsAndTheSoundStayOffThisAsk() {
        #expect(BeamerPlaceAsk.matches("where's my keyboard"))
        #expect(BeamerPlaceAsk.matches("Hey Zeus, how's Beamer?"))
        #expect(BeamerPlaceAsk.matches("is beamer running"))
        #expect(!BeamerPlaceAsk.matches("pause beamer"))
        #expect(!BeamerPlaceAsk.matches("start beamer"))
        #expect(!BeamerPlaceAsk.matches("where is the sound going"))
        #expect(!BeamerPlaceAsk.matches("how's face presence"))
        #expect(!BeamerPlaceAsk.matches("what's playing"))
    }
}

/// A zero-width space stays on the name trim inside `BeamerPlaceAsk.line` and `BeamerPlaceDraw.plan`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Beamer place line box")
struct BeamerPlaceLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(BeamerPlaceLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(BeamerPlaceLineBox.blankScalars.count == 5)
        #expect(BeamerPlaceLineBox.blankScalars.contains(" "))
        #expect(BeamerPlaceLineBox.blankScalars.contains("\t"))
        #expect(BeamerPlaceLineBox.blankScalars.contains("\n"))
        #expect(BeamerPlaceLineBox.blankScalars.contains("\r"))
        #expect(BeamerPlaceLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!BeamerPlaceLineBox.blankScalars.contains("\u{200B}"))
        #expect(!BeamerPlaceLineBox.blankScalars.contains("\u{000B}"))
        #expect(!BeamerPlaceLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let name = "MacBook"
        #expect(BeamerPlaceLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(BeamerPlaceLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(BeamerPlaceLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(BeamerPlaceLineBox.trimmedLine("\u{200B}" + name) == "\u{200B}" + name)
        #expect(BeamerPlaceLineBox.trimmedLine(name + "\u{200B}") == name + "\u{200B}")
        #expect(BeamerPlaceLineBox.trimmedLine("Mac\u{200B}Book") == "Mac\u{200B}Book")
        #expect(BeamerPlaceLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(BeamerPlaceLineBox.trimmedLine("") == "")
        #expect(BeamerPlaceLineBox.trimmedLine("\u{000B}" + name) == "\u{000B}" + name)
        #expect(BeamerPlaceLineBox.trimmedLine("\u{3000}" + name) == "\u{3000}" + name)
        #expect(BeamerPlaceLineBox.trimmedLine(" \t" + name + "\r\n") == name)
        #expect(BeamerPlaceLineBox.trimmedLine("\u{00A0}" + name + "\u{00A0}") == name)
        #expect(BeamerPlaceLineBox.trimmedLine(name) == name)
        #expect(BeamerPlaceLineBox.trimmedLine("\n") == "")
        #expect(BeamerPlaceLineBox.trimmedLine("\r") == "")
        #expect(BeamerPlaceLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(BeamerPlaceLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(BeamerPlaceLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(BeamerPlaceLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(BeamerPlaceLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(BeamerPlaceLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOnTheBeamerPlaceName() {
        let name = "MacBook"
        let spoken = "Your keyboard and mouse are on \(name)."
        #expect(BeamerPlaceAsk.line(phase: "Driving", name: " \t" + name + "\r\n") == spoken)
        #expect(BeamerPlaceAsk.line(phase: "Driving", name: "\u{00A0}" + name + "\u{00A0}") == spoken)
        #expect(BeamerPlaceAsk.line(phase: "Driving", name: "\u{200B}" + name) == "Your keyboard and mouse are on \u{200B}\(name).")
        #expect(BeamerPlaceAsk.line(phase: "Driving", name: name + "\u{200B}") == "Your keyboard and mouse are on \(name)\u{200B}.")
        #expect(BeamerPlaceAsk.line(phase: "Driving", name: "\u{000B}" + name) == "Your keyboard and mouse are on \u{000B}\(name).")
        #expect(BeamerPlaceAsk.line(phase: "Driven", name: "\u{3000}" + name) == "\u{3000}\(name) is driving this Mac.")
        #expect(BeamerPlaceAsk.line(phase: "Driving", name: "\u{200B}") == "Your keyboard and mouse are on \u{200B}.")
        #expect(BeamerPlaceAsk.line(phase: "Driving", name: "\u{000B}") == "Your keyboard and mouse are on \u{000B}.")
        #expect(BeamerPlaceAsk.line(phase: "Driving", name: "\u{3000}") == "Your keyboard and mouse are on \u{3000}.")
        #expect(BeamerPlaceAsk.line(phase: "Driving", name: " ") == "I can't see Beamer.")
        let kept = BeamerPlaceDraw.plan(phase: "Driving", name: " \t" + name + "\r\n")
        #expect(kept.name == name)
        #expect(kept.boltCaption(at: 0) == "Beamer")
        #expect(kept.boltCaption(at: ExplainBeatSchedule.gap) == name)
        let zero = BeamerPlaceDraw.plan(phase: "Driving", name: "\u{200B}")
        #expect(zero.name == "\u{200B}")
        #expect(zero.boltCaption(at: ExplainBeatSchedule.gap) == "\u{200B}")
        #expect(BeamerPlaceDraw.plan(phase: "Driving", name: "\u{000B}").name == "\u{000B}")
        #expect(BeamerPlaceDraw.plan(phase: "Driving", name: "\u{3000}").name == "\u{3000}")
        #expect(BeamerPlaceDraw.plan(phase: "Driving", name: " ").name == "")
        #expect(BeamerPlaceDraw.plan(phase: "Driving", name: "\u{00A0}").name == "")
    }
}

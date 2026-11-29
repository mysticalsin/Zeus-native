import Testing
@testable import ZeusCore

struct KeepAwakeDrawTests {
    private func cards(_ plan: KeepAwakeDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func aSessionDrawsAwakeThenTheLength() {
        let plan = KeepAwakeDraw.plan(minutes: 30)
        #expect(plan.map(cards) == ["Awake", "30 minutes"])
        #expect(KeepAwakeAsk.lengthLine(minutes: 30) == "Awake for 30 minutes.")
        #expect(KeepAwakeAsk.lengthLine(minutes: 60) == "Awake for 1 hour.")
        #expect(plan?.boltCaption(at: 0) == "Awake")
        #expect(plan?.boltCaption(at: ExplainBeatSchedule.gap) == "30 minutes")
        #expect(plan?.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        #expect(plan?.guideBolt(at: ExplainBeatSchedule.gap) == TalkDraw.Point(x: 920, y: 180))
        #expect(KeepAwakeDraw.plan(minutes: 0) == nil)
        #expect(cards(KeepAwakeDraw.openEnded()) == ["Awake", "On"])
        #expect(KeepAwakeAsk.openEnded == "Awake until you stop it.")
    }

    @Test func stoppingDrawsOffAndAFocusAskIsNotAwake() {
        #expect(cards(KeepAwakeDraw.stopped()) == ["Awake", "Off"])
        #expect(cards(KeepAwakeDraw.done()) == ["Awake", "Done"])
        #expect(KeepAwakeAsk.stopped == "Awake stopped.")
        #expect(KeepAwakeAsk.done == "Awake time is up.")
        #expect(KeepAwakeAsk.notOn == "Awake isn't on.")
        #expect(KeepAwakeAsk.command(in: "keep awake") == .startSaved)
        #expect(KeepAwakeAsk.command(in: "Hey Zeus, keep awake for 30 minutes") == .start(30))
        #expect(KeepAwakeAsk.command(in: "keep awake indefinitely") == .start(nil))
        #expect(KeepAwakeAsk.command(in: "let the mac sleep") == .stop)
        #expect(KeepAwakeAsk.command(in: "start focus") == nil)
        #expect(KeepAwakeAsk.command(in: "what's the weather") == nil)
    }
}

/// A keep-awake read keeps a zero-width space on a requested length.
/// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Keep awake lid read")
struct KeepAwakeLidReadTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(KeepAwakeLidRead.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(KeepAwakeLidRead.blankScalars.count == 5)
        #expect(KeepAwakeLidRead.blankScalars.contains(" "))
        #expect(KeepAwakeLidRead.blankScalars.contains("\t"))
        #expect(KeepAwakeLidRead.blankScalars.contains("\n"))
        #expect(KeepAwakeLidRead.blankScalars.contains("\r"))
        #expect(KeepAwakeLidRead.blankScalars.contains("\u{00A0}"))
        #expect(!KeepAwakeLidRead.blankScalars.contains("\u{200B}"))
        #expect(!KeepAwakeLidRead.blankScalars.contains("\u{000B}"))
        #expect(!KeepAwakeLidRead.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnARequestedLength() {
        #expect(KeepAwakeLidRead.trimmedText("\u{200B}") == "\u{200B}")
        #expect(KeepAwakeLidRead.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(KeepAwakeLidRead.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(KeepAwakeLidRead.trimmedText("\u{200B}15") == "\u{200B}15")
        #expect(KeepAwakeLidRead.trimmedText("15\u{200B}") == "15\u{200B}")
        #expect(KeepAwakeLidRead.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(KeepAwakeLidRead.trimmedText("") == "")
        #expect(KeepAwakeLidRead.trimmedText("\u{000B}") == "\u{000B}")
        #expect(KeepAwakeLidRead.trimmedText("\u{3000}") == "\u{3000}")
        #expect(KeepAwakeLidRead.trimmedText(" \t15\r\n") == "15")
        #expect(KeepAwakeLidRead.trimmedText("\u{00A0}15\u{00A0}") == "15")
        #expect(KeepAwakeLidRead.trimmedText("15") == "15")
        #expect(KeepAwakeLidRead.trimmedText("\n") == "")
        #expect(KeepAwakeLidRead.trimmedText("\r") == "")
        #expect(KeepAwakeLidRead.trimmedText("\n\u{200B}\r") == "\u{200B}")
        #expect(KeepAwakeLidRead.trimmedText("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(KeepAwakeLidRead.trimmedText("1\n5") == "1\n5")
        #expect(KeepAwakeLidRead.trimmedText("\u{000B}15") == "\u{000B}15")
        #expect(KeepAwakeLidRead.trimmedText("\u{3000}15") == "\u{3000}15")
    }

    @Test func zeroMinutesStaysOffAndAnyOtherLengthStaysAwake() {
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: "0") == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: false, minutes: "0") == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: " 0 ") == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: "\u{00A0}0\u{00A0}") == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: 0) == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: false, minutes: 0) == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: "15") == .init(lidClosed: true, minutes: 15))
        #expect(KeepAwakeLidRead.session(lidClosed: false, minutes: " \t15\r\n") == .init(lidClosed: false, minutes: 15))
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: "\u{00A0}30\u{00A0}") == .init(lidClosed: true, minutes: 30))
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: 45) == .init(lidClosed: true, minutes: 45))
        #expect(KeepAwakeLidRead.session(lidClosed: false, minutes: -5) == .init(lidClosed: false, minutes: -5))
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: "\u{200B}15") == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: "15\u{200B}") == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: false, minutes: "\u{000B}15") == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: false, minutes: "\u{3000}15") == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: "1\n5") == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: "") == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: " \t\n\r\u{00A0}") == nil)
        #expect(KeepAwakeLidRead.session(lidClosed: true, minutes: "15 minutes") == nil)
    }
}

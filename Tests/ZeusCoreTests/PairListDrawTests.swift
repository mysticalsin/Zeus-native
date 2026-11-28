import Testing
@testable import ZeusCore

struct PairListDrawTests {
    private func cards(_ plan: PairListDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyMachinesArePairedAndWhetherTheListShowsThem() {
        let empty = PairListDraw.plan(count: "0", list: "All")
        #expect(cards(empty) == ["Paired", "Count: 0", "List: All"])
        #expect(PairListAsk.line(count: "0", list: "All") == "No machines are paired.")
        #expect(empty.boltCaption(at: 0) == "Paired")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "List: All")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(PairListAsk.line(count: "1", list: "All") == "1 machine is paired, and the list shows it.")
        #expect(PairListAsk.line(count: "4", list: "All") == "4 machines are paired, and the list shows all of them.")
        #expect(PairListAsk.line(count: "5", list: "All") == "5 machines are paired, and the list shows all of them.")
        #expect(PairListAsk.line(count: "6", list: "Some") == "6 machines are paired, and the list shows 5 of them.")
        #expect(PairListAsk.line(count: "8", list: "Some") == "8 machines are paired, and the list shows 5 of them.")
        #expect(cards(PairListDraw.plan(count: "0", list: "Some")) == ["Paired", "Can't"])
        #expect(cards(PairListDraw.plan(count: "6", list: "All")) == ["Paired", "Can't"])
        #expect(PairListAsk.line(count: "100", list: "Some") == "I can't read the paired machines.")
    }

    @Test func whereTheKeyboardIsStaysOffThisAsk() {
        #expect(PairListAsk.matches("how many machines are paired"))
        #expect(PairListAsk.matches("Hey Zeus, are any machines paired?"))
        #expect(PairListAsk.matches("does the paired list show every machine"))
        #expect(!PairListAsk.matches("where is my keyboard"))
        #expect(!PairListAsk.matches("how is beamer set"))
        #expect(!PairListAsk.matches("is beamer running"))
        #expect(!PairListAsk.matches("how many macs are paired"))
        #expect(!PairListAsk.matches("how many shelf files are media"))
    }
}

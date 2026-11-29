import Testing
@testable import ZeusCore

struct SourceChipDrawTests {
    private func cards(_ plan: SourceChipDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howTheScribeSourceChipsAreSet() {
        let mixed = SourceChipDraw.plan(mic: "Needs", call: "Off", names: "Needs")
        #expect(cards(mixed) == ["Chips", "Mic: Needs", "Call: Off", "Names: Needs"])
        #expect(SourceChipAsk.line(mic: "Needs", call: "Off", names: "Needs") == "The microphone chip needs permission, call audio is off, and names need permission.")
        #expect(mixed.boltCaption(at: 0) == "Chips")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Names: Needs")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(SourceChipAsk.line(mic: "Hidden", call: "Hidden", names: "Hidden") == "The Scribe source chips are not on screen.")
        #expect(SourceChipAsk.line(mic: "On", call: "On", names: "On") == "The microphone chip is on, call audio is on, and names are on.")
        #expect(SourceChipAsk.line(mic: "On", call: "Off", names: "On") == "The microphone chip is on, call audio is off, and names are on.")
        #expect(SourceChipAsk.line(mic: "On", call: "On", names: "Needs") == "The microphone chip is on, call audio is on, and names need permission.")
        #expect(SourceChipAsk.line(mic: "Needs", call: "On", names: "On") == "The microphone chip needs permission, call audio is on, and names are on.")
        #expect(cards(SourceChipDraw.plan(mic: "On", call: "Hidden", names: "On")) == ["Chips", "Can't"])
        #expect(cards(SourceChipDraw.plan(mic: "Off", call: "On", names: "On")) == ["Chips", "Can't"])
        #expect(SourceChipAsk.line(mic: "Hidden", call: "On", names: "Hidden") == "I can't read the Scribe source chips.")
    }

    @Test func aLiveRecordingStaysOffThisAsk() {
        #expect(SourceChipAsk.matches("does the microphone chip need permission"))
        #expect(SourceChipAsk.matches("Hey Zeus, is call audio on for scribe?"))
        #expect(SourceChipAsk.matches("how's the scribe source chip row set"))
        #expect(SourceChipAsk.matches("do scribe names need permission"))
        #expect(!SourceChipAsk.matches("is scribe recording"))
        #expect(!SourceChipAsk.matches("is a meeting waiting on scribe"))
        #expect(!SourceChipAsk.matches("does scribe have a storage notice"))
        #expect(!SourceChipAsk.matches("how is scribe set"))
        #expect(!SourceChipAsk.matches("is the to-do microphone on"))
        #expect(!SourceChipAsk.matches("how many loose shelf files"))
    }
}

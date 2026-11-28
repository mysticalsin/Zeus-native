import Testing
@testable import ZeusCore

struct BatteryCardDrawTests {
    private func cards(_ plan: BatteryCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheBatteryCardSays() {
        let low = BatteryCardDraw.plan(see: "Ready", word: "Battery", level: "15")
        #expect(cards(low) == ["Cell", "See: Ready", "Word: Battery", "Level: 15"])
        #expect(BatteryCardAsk.line(see: "Off", word: "Hidden", level: "Hidden") == "The battery card is not on Home.")
        #expect(BatteryCardAsk.line(see: "None", word: "None", level: "Hidden") == "The battery card is on Home, and this Mac has no battery.")
        #expect(BatteryCardAsk.line(see: "Ready", word: "Charging", level: "40") == "The battery card says Charging, at 40 percent.")
        #expect(BatteryCardAsk.line(see: "Ready", word: "Charging", level: "10") == "The battery card says Charging, at 10 percent.")
        #expect(BatteryCardAsk.line(see: "Ready", word: "Battery", level: "15") == "The battery card says On battery, at 15 percent, and the number is marked low.")
        #expect(BatteryCardAsk.line(see: "Ready", word: "Plugged", level: "20") == "The battery card says Plugged in, at 20 percent, and the number is marked low.")
        #expect(BatteryCardAsk.line(see: "Ready", word: "Battery", level: "21") == "The battery card says On battery, at 21 percent.")
        #expect(BatteryCardAsk.line(see: "Ready", word: "Battery", level: "1") == "The battery card says On battery, at 1 percent, and the number is marked low.")
        #expect(low.boltCaption(at: 0) == "Cell")
        #expect(low.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Level: 15")
        #expect(low.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(BatteryCardDraw.plan(see: "Off", word: "Charging", level: "40")) == ["Cell", "Can't"])
        #expect(cards(BatteryCardDraw.plan(see: "None", word: "None", level: "0")) == ["Cell", "Can't"])
        #expect(BatteryCardAsk.line(see: "Ready", word: "Battery", level: "101") == "I can't read the battery card.")
    }

    @Test func theMacBatteryAskStaysOffThisCard() {
        #expect(BatteryCardAsk.matches("what does the battery card say"))
        #expect(BatteryCardAsk.matches("Hey Zeus, is the battery card on home?"))
        #expect(BatteryCardAsk.matches("how's the battery card set"))
        #expect(BatteryCardAsk.matches("is the battery number marked low"))
        #expect(!BatteryCardAsk.matches("what is the battery"))
        #expect(!BatteryCardAsk.matches("how is the battery"))
        #expect(!BatteryCardAsk.matches("how much battery is left"))
        #expect(!BatteryCardAsk.matches("which battery floor"))
        #expect(!BatteryCardAsk.matches("what does the weather card say"))
        #expect(!BatteryCardAsk.matches("what does the focus card say"))
    }
}

import Testing
@testable import ZeusCore

struct FeelsCardDrawTests {
    private func cards(_ plan: FeelsCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherItFeelsWarmerThanTheAir() {
        let warm = FeelsCardDraw.plan(see: "Ready", gap: "Warm", by: "4")
        #expect(cards(warm) == ["Feels", "See: Ready", "Gap: Warm", "By: 4"])
        #expect(FeelsCardAsk.line(see: "Ready", gap: "Warm", by: "4") == "It feels 4 degrees warmer than the air.")
        #expect(FeelsCardAsk.line(see: "Ready", gap: "Warm", by: "1") == "It feels 1 degree warmer than the air.")
        #expect(FeelsCardAsk.line(see: "Ready", gap: "Cool", by: "1") == "It feels 1 degree cooler than the air.")
        #expect(FeelsCardAsk.line(see: "Ready", gap: "Cool", by: "3") == "It feels 3 degrees cooler than the air.")
        #expect(FeelsCardAsk.line(see: "Ready", gap: "Same", by: "0") == "It feels the same as the air.")
        #expect(FeelsCardAsk.line(see: "Off", gap: "Hidden", by: "Hidden") == "The feels like card is not on Home.")
        #expect(FeelsCardAsk.line(see: "Missing", gap: "Hidden", by: "Hidden") == "The forecast isn't ready, so the feels like card is hidden.")
        #expect(warm.boltCaption(at: 0) == "Feels")
        #expect(warm.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "By: 4")
        #expect(warm.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(FeelsCardDraw.plan(see: "Ready", gap: "Warm", by: "0")) == ["Feels", "Can't"])
        #expect(cards(FeelsCardDraw.plan(see: "Ready", gap: "Same", by: "2")) == ["Feels", "Can't"])
        #expect(cards(FeelsCardDraw.plan(see: "Off", gap: "Warm", by: "1")) == ["Feels", "Can't"])
        #expect(FeelsCardAsk.line(see: "Ready", gap: "Warm", by: "81") == "I can't read the feels like card.")
    }

    @Test func theWeatherPageStaysOffThisAsk() {
        #expect(FeelsCardAsk.matches("does it feel warmer than the air"))
        #expect(FeelsCardAsk.matches("Hey Zeus, is the feels like card on home?"))
        #expect(FeelsCardAsk.matches("how's the feels like card set"))
        #expect(FeelsCardAsk.matches("does it feel the same as the air"))
        #expect(!FeelsCardAsk.matches("how is the weather"))
        #expect(!FeelsCardAsk.matches("is the forecast ready"))
        #expect(!FeelsCardAsk.matches("what is the humidity"))
        #expect(!FeelsCardAsk.matches("how many forecast days"))
        #expect(!FeelsCardAsk.matches("how many forecast hours"))
        #expect(!FeelsCardAsk.matches("what is the weather style"))
        #expect(!FeelsCardAsk.matches("is a new reminder typed"))
    }
}

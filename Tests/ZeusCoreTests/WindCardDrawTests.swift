import Testing
@testable import ZeusCore

struct WindCardDrawTests {
    private func cards(_ plan: WindCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howFastTheHomeWindCardIs() {
        let miles = WindCardDraw.plan(see: "Ready", unit: "Miles", pace: "8")
        #expect(cards(miles) == ["Wind", "See: Ready", "Unit: Miles", "Pace: 8"])
        #expect(WindCardAsk.line(see: "Off", unit: "Hidden", pace: "Hidden") == "The wind card is not on Home.")
        #expect(WindCardAsk.line(see: "Missing", unit: "Hidden", pace: "Hidden") == "The forecast isn't ready, so the wind card is hidden.")
        #expect(WindCardAsk.line(see: "Ready", unit: "Kilometers", pace: "0") == "The wind card is calm, in kilometers an hour.")
        #expect(WindCardAsk.line(see: "Ready", unit: "Miles", pace: "0") == "The wind card is calm, in miles an hour.")
        #expect(WindCardAsk.line(see: "Ready", unit: "Kilometers", pace: "1") == "The wind card says 1 kilometer an hour.")
        #expect(WindCardAsk.line(see: "Ready", unit: "Miles", pace: "1") == "The wind card says 1 mile an hour.")
        #expect(WindCardAsk.line(see: "Ready", unit: "Kilometers", pace: "12") == "The wind card says 12 kilometers an hour.")
        #expect(miles.boltCaption(at: 0) == "Wind")
        #expect(miles.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Pace: 8")
        #expect(miles.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(WindCardDraw.plan(see: "Off", unit: "Miles", pace: "8")) == ["Wind", "Can't"])
        #expect(cards(WindCardDraw.plan(see: "Ready", unit: "Hidden", pace: "8")) == ["Wind", "Can't"])
        #expect(WindCardAsk.line(see: "Ready", unit: "Miles", pace: "1000") == "I can't read the wind card.")
    }

    @Test func theWeatherPageWindStaysOffThisAsk() {
        #expect(WindCardAsk.matches("how fast is the home wind card"))
        #expect(WindCardAsk.matches("Hey Zeus, is the wind card on home?"))
        #expect(WindCardAsk.matches("how's the wind card set"))
        #expect(WindCardAsk.matches("is the wind card in miles"))
        #expect(!WindCardAsk.matches("how strong is the wind"))
        #expect(!WindCardAsk.matches("is the wind calm"))
        #expect(!WindCardAsk.matches("what is the humidity"))
        #expect(!WindCardAsk.matches("does it feel warmer than the air"))
        #expect(!WindCardAsk.matches("how many forecast hours"))
        #expect(!WindCardAsk.matches("is scribe asking to end the meeting"))
    }
}

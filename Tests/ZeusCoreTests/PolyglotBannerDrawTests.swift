import Testing
@testable import ZeusCore

struct PolyglotBannerDrawTests {
    private func cards(_ plan: PolyglotBannerDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePolyglotBannersSay() {
        let needed = PolyglotBannerDraw.plan(pack: "Needed", note: "Settings")
        #expect(cards(needed) == ["Banner", "Pack: Needed", "Note: Settings"])
        #expect(PolyglotBannerAsk.line(pack: "Clear", note: "None") == "Polyglot has no banner.")
        #expect(PolyglotBannerAsk.line(pack: "Needed", note: "None") == "Polyglot needs a language pack.")
        #expect(PolyglotBannerAsk.line(pack: "Loading", note: "None") == "Polyglot is downloading a language pack.")
        #expect(PolyglotBannerAsk.line(pack: "Clear", note: "Plain") == "Polyglot has a notice.")
        #expect(PolyglotBannerAsk.line(pack: "Needed", note: "Plain") == "Polyglot needs a language pack, and it has a notice.")
        #expect(PolyglotBannerAsk.line(pack: "Loading", note: "Plain") == "Polyglot is downloading a language pack, and it has a notice.")
        #expect(PolyglotBannerAsk.line(pack: "Clear", note: "Settings") == "Polyglot has a notice, and it can open Settings.")
        #expect(PolyglotBannerAsk.line(pack: "Needed", note: "Settings") == "Polyglot needs a language pack, and the notice can open Settings.")
        #expect(PolyglotBannerAsk.line(pack: "Loading", note: "Settings") == "Polyglot is downloading a language pack, and the notice can open Settings.")
        #expect(needed.boltCaption(at: 0) == "Banner")
        #expect(needed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Note: Settings")
        #expect(needed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PolyglotBannerDraw.plan(pack: "Missing", note: "None")) == ["Banner", "Can't"])
        #expect(PolyglotBannerAsk.line(pack: "Clear", note: "Open") == "I can't read the Polyglot banners.")
    }

    @Test func liveTranslationAndTheSetupStayOffThisAsk() {
        #expect(PolyglotBannerAsk.matches("does polyglot need a language pack"))
        #expect(PolyglotBannerAsk.matches("Hey Zeus, is polyglot downloading a language pack?"))
        #expect(PolyglotBannerAsk.matches("how's the polyglot banner set"))
        #expect(PolyglotBannerAsk.matches("can the polyglot notice open settings"))
        #expect(!PolyglotBannerAsk.matches("how is polyglot set"))
        #expect(!PolyglotBannerAsk.matches("is polyglot on"))
        #expect(!PolyglotBannerAsk.matches("is the polyglot bar pinned"))
        #expect(!PolyglotBannerAsk.matches("which language packs"))
        #expect(!PolyglotBannerAsk.matches("what does the system audio chip say"))
        #expect(!PolyglotBannerAsk.matches("does polyglot show the original"))
    }
}

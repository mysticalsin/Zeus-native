import Testing
@testable import ZeusCore

struct ModelButtonDrawTests {
    private func cards(_ plan: ModelButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheSpeakerModelButtonSays() {
        let mixed = ModelButtonDraw.plan(apart: "Download", live: "Retry")
        #expect(cards(mixed) == ["Models", "Apart: Download", "Live: Retry"])
        #expect(ModelButtonAsk.line(apart: "Away", live: "Away") == "The speaker model buttons are hidden.")
        #expect(ModelButtonAsk.line(apart: "Hidden", live: "Hidden") == "The Tell voices apart button is hidden, and the Follow speakers live button is hidden.")
        #expect(ModelButtonAsk.line(apart: "Download", live: "Retry") == "The Tell voices apart button says Download, and the Follow speakers live button says Try again.")
        #expect(ModelButtonAsk.line(apart: "Cancel", live: "Hidden") == "The Tell voices apart button says Cancel, and the Follow speakers live button is hidden.")
        #expect(mixed.boltCaption(at: 0) == "Models")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Live: Retry")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ModelButtonDraw.plan(apart: "Away", live: "Download")) == ["Models", "Can't"])
        #expect(ModelButtonAsk.line(apart: "Download", live: "Away") == "I can't read the speaker model button.")
    }

    @Test func theSpeakerSetupAndTheAboutYouButtonStayOffThisAsk() {
        #expect(ModelButtonAsk.matches("what does the speaker model button say"))
        #expect(ModelButtonAsk.matches("Hey Zeus, does the speaker model button say download?"))
        #expect(ModelButtonAsk.matches("how's the speaker model button set"))
        #expect(ModelButtonAsk.matches("does the speaker model button say try again"))
        #expect(ModelButtonAsk.matches("is the speaker model button hidden"))
        #expect(!ModelButtonAsk.matches("how is speaker recognition set"))
        #expect(!ModelButtonAsk.matches("how is the speaker model"))
        #expect(!ModelButtonAsk.matches("which speaker models"))
        #expect(!ModelButtonAsk.matches("can scribe tell voices apart"))
        #expect(!ModelButtonAsk.matches("what does the about you button say"))
    }
}

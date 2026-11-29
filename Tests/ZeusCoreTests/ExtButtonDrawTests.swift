import Testing
@testable import ZeusCore

struct ExtButtonDrawTests {
    private func cards(_ plan: ExtButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheExtensionsButtonSays() {
        let both = ExtButtonDraw.plan(ext: "Shown", note: "Got")
        #expect(cards(both) == ["Ext", "Ext: Shown", "Note: Got"])
        #expect(ExtButtonAsk.line(ext: "Hidden", note: "Hidden") == "Open extensions is hidden, and Got it is hidden.")
        #expect(ExtButtonAsk.line(ext: "Shown", note: "Hidden") == "The music card says Open extensions, and Got it is hidden.")
        #expect(ExtButtonAsk.line(ext: "Hidden", note: "Got") == "Open extensions is hidden, and the command line card says Got it.")
        #expect(ExtButtonAsk.line(ext: "Shown", note: "Got") == "The music card says Open extensions, and the command line card says Got it.")
        #expect(both.boltCaption(at: 0) == "Ext")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Note: Got")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ExtButtonDraw.plan(ext: "Open", note: "Got")) == ["Ext", "Can't"])
        #expect(ExtButtonAsk.line(ext: "Shown", note: "Off") == "I can't read the extensions button.")
    }

    @Test func sharingAndTheNameButtonStayOffThisAsk() {
        #expect(ExtButtonAsk.matches("what does the extensions button say"))
        #expect(ExtButtonAsk.matches("Hey Zeus, is open extensions on the music card?"))
        #expect(ExtButtonAsk.matches("how's the extensions button set"))
        #expect(ExtButtonAsk.matches("does the command line card say got it"))
        #expect(ExtButtonAsk.matches("is the extensions button hidden"))
        #expect(!ExtButtonAsk.matches("how is privacy set"))
        #expect(!ExtButtonAsk.matches("is chrome media on"))
        #expect(!ExtButtonAsk.matches("is the command line notice waiting"))
        #expect(!ExtButtonAsk.matches("how is command line control set"))
        #expect(!ExtButtonAsk.matches("what does the name button say"))
        #expect(!ExtButtonAsk.matches("what does the scene send button say"))
    }
}

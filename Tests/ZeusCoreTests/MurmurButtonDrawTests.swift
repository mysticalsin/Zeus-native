import Testing
@testable import ZeusCore

struct MurmurButtonDrawTests {
    private func cards(_ plan: MurmurButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheDictationCopyButtonSays() {
        let open = MurmurButtonDraw.plan(see: "Here", sound: "On")
        #expect(cards(open) == ["Murmur", "See: Here", "Sound: On"])
        #expect(MurmurButtonAsk.line(see: "Away", sound: "Away") == "The dictation copy button is hidden.")
        #expect(MurmurButtonAsk.line(see: "Here", sound: "Off") == "The buttons say Copy and Show. Dictation sounds are off.")
        #expect(MurmurButtonAsk.line(see: "Here", sound: "On") == "The buttons say Copy and Show. Dictation sounds are on.")
        #expect(open.boltCaption(at: 0) == "Murmur")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Sound: On")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(MurmurButtonDraw.plan(see: "Away", sound: "On")) == ["Murmur", "Can't"])
        #expect(MurmurButtonAsk.line(see: "Here", sound: "Away") == "I can't read the dictation copy button.")
    }

    @Test func theOpenHistoryAndTheLanguageMenuStayOffThisAsk() {
        #expect(MurmurButtonAsk.matches("what does the dictation copy button say"))
        #expect(MurmurButtonAsk.matches("Hey Zeus, does the dictation copy button say copy?"))
        #expect(MurmurButtonAsk.matches("how's the dictation copy button set"))
        #expect(MurmurButtonAsk.matches("does the dictation copy button say show"))
        #expect(MurmurButtonAsk.matches("are dictation sounds on"))
        #expect(!MurmurButtonAsk.matches("what does the open history button say"))
        #expect(!MurmurButtonAsk.matches("is copy beside open history"))
        #expect(!MurmurButtonAsk.matches("how is dictation set"))
        #expect(!MurmurButtonAsk.matches("what does the meeting copy button say"))
        #expect(!MurmurButtonAsk.matches("is copy on a recent dictation"))
    }
}

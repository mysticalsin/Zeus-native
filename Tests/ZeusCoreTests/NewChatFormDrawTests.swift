import Testing
@testable import ZeusCore

struct NewChatFormDrawTests {
    private func cards(_ plan: NewChatFormDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheNewChatFormIsOpenAndFilled() {
        let closed = NewChatFormDraw.plan(form: "Closed", line: "Hidden", folder: "Hidden")
        #expect(cards(closed) == ["Form", "Form: Closed", "Line: Hidden", "Folder: Hidden"])
        #expect(NewChatFormAsk.line(form: "Closed", line: "Hidden", folder: "Hidden") == "The new chat form is closed.")
        #expect(closed.boltCaption(at: 0) == "Form")
        #expect(closed.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Folder: Hidden")
        #expect(closed.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(NewChatFormAsk.line(form: "Open", line: "Empty", folder: "None") == "The new chat form is open, the instruction is empty, and no folder is chosen.")
        #expect(NewChatFormAsk.line(form: "Open", line: "Typed", folder: "None") == "The new chat form is open, an instruction is typed, and no folder is chosen.")
        #expect(NewChatFormAsk.line(form: "Open", line: "Empty", folder: "Set") == "The new chat form is open, the instruction is empty, and a folder is chosen.")
        #expect(NewChatFormAsk.line(form: "Open", line: "Typed", folder: "Set") == "The new chat form is open, an instruction is typed, and a folder is chosen.")
        #expect(cards(NewChatFormDraw.plan(form: "Closed", line: "Typed", folder: "Set")) == ["Form", "Can't"])
        #expect(cards(NewChatFormDraw.plan(form: "Open", line: "Hidden", folder: "None")) == ["Form", "Can't"])
        #expect(NewChatFormAsk.line(form: "Open", line: "Maybe", folder: "Set") == "I can't read the new chat form.")
    }

    @Test func openingANewChatStaysOffThisAsk() {
        #expect(NewChatFormAsk.matches("is the new chat form open"))
        #expect(NewChatFormAsk.matches("Hey Zeus, is the new chat instruction empty?"))
        #expect(NewChatFormAsk.matches("is a new chat folder chosen"))
        #expect(!NewChatFormAsk.matches("is a new chat open"))
        #expect(!NewChatFormAsk.matches("how many chats"))
        #expect(!NewChatFormAsk.matches("is the chat window open"))
        #expect(!NewChatFormAsk.matches("is the chat search empty"))
        #expect(!NewChatFormAsk.matches("what does the recordly button say"))
    }
}

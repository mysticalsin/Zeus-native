import Testing
@testable import ZeusCore

struct NotchAlertDrawTests {
    private func cards(_ plan: NotchAlertDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAlertUnderTheNotchSays() {
        let reply = NotchAlertDraw.plan(see: "Reply", more: "Waiting")
        #expect(cards(reply) == ["Alert", "See: Reply", "More: Waiting"])
        #expect(NotchAlertAsk.line(see: "Away", more: "Hidden") == "There is no alert under the notch, so those buttons are hidden.")
        #expect(NotchAlertAsk.line(see: "Quiet", more: "Hidden") == "An alert is under the notch, and Dismiss, Snooze, and Accept appear when you point at it.")
        #expect(NotchAlertAsk.line(see: "Quiet", more: "Waiting") == "Alerts are under the notch, more are waiting, and Dismiss, Snooze, and Accept appear when you point at the front one.")
        #expect(NotchAlertAsk.line(see: "Open", more: "Hidden") == "The front alert says Dismiss, Snooze, and Accept.")
        #expect(NotchAlertAsk.line(see: "Open", more: "Waiting") == "The front alert says Dismiss, Snooze, and Accept, and more alerts are waiting.")
        #expect(NotchAlertAsk.line(see: "Reply", more: "Hidden") == "The front alert says Reply, Dismiss, and Snooze, and Accept is on its own row.")
        #expect(NotchAlertAsk.line(see: "Reply", more: "Waiting") == "The front alert says Reply, Dismiss, and Snooze, Accept is on its own row, and more alerts are waiting.")
        #expect(reply.boltCaption(at: 0) == "Alert")
        #expect(reply.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "More: Waiting")
        #expect(reply.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(NotchAlertDraw.plan(see: "Away", more: "Waiting")) == ["Alert", "Can't"])
        #expect(NotchAlertAsk.line(see: "Open", more: "Gone") == "I can't read the alert under the notch.")
    }

    @Test func theNotificationsPageAndTheChatBarStayOffThisAsk() {
        #expect(NotchAlertAsk.matches("what does the alert under the notch say"))
        #expect(NotchAlertAsk.matches("Hey Zeus, is reply on the front alert?"))
        #expect(NotchAlertAsk.matches("how's the notch alert button set"))
        #expect(NotchAlertAsk.matches("are more alerts waiting under the notch"))
        #expect(!NotchAlertAsk.matches("what does the notifications button say"))
        #expect(!NotchAlertAsk.matches("how many apps have alerts"))
        #expect(!NotchAlertAsk.matches("are notch alerts on"))
        #expect(!NotchAlertAsk.matches("are the conversation buttons on the chat"))
        #expect(!NotchAlertAsk.matches("what does the reminders button say"))
        #expect(!NotchAlertAsk.matches("is clear all on the alerts page"))
    }
}

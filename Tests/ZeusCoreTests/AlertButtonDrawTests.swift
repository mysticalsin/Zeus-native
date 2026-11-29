import Testing
@testable import ZeusCore

struct AlertButtonDrawTests {
    private func cards(_ plan: AlertButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheNotificationsButtonSays() {
        let listed = AlertButtonDraw.plan(page: "Listed", act: "Rows", extra: "ClearAll")
        #expect(cards(listed) == ["Buttons", "Page: Listed", "Act: Rows", "Extra: ClearAll"])
        #expect(AlertButtonAsk.line(page: "Off", act: "Show", extra: "Hidden") == "Notifications are off, and the button says Show notifications.")
        #expect(AlertButtonAsk.line(page: "Locked", act: "Access", extra: "Retry") == "Full Disk Access is off, and the page can open it or try again.")
        #expect(AlertButtonAsk.line(page: "Unread", act: "None", extra: "Hidden") == "Notification Center could not be read, and there is no button.")
        #expect(AlertButtonAsk.line(page: "Clear", act: "None", extra: "Hidden") == "Alerts are all clear, and there is no button.")
        #expect(AlertButtonAsk.line(page: "Listed", act: "Rows", extra: "ClearAll") == "Alerts are listed, and Clear all is on the page.")
        #expect(listed.boltCaption(at: 0) == "Buttons")
        #expect(listed.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Extra: ClearAll")
        #expect(listed.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(AlertButtonDraw.plan(page: "Clear", act: "Rows", extra: "ClearAll")) == ["Buttons", "Can't"])
        #expect(cards(AlertButtonDraw.plan(page: "Off", act: "Show", extra: "Retry")) == ["Buttons", "Can't"])
        #expect(AlertButtonAsk.line(page: "Listed", act: "None", extra: "Hidden") == "I can't read the notifications buttons.")
    }

    @Test func theAlertGroupsStayOffThisAsk() {
        #expect(AlertButtonAsk.matches("what does the notifications button say"))
        #expect(AlertButtonAsk.matches("Hey Zeus, is clear all on the alerts page?"))
        #expect(AlertButtonAsk.matches("how's the notifications button set"))
        #expect(AlertButtonAsk.matches("does the alerts page say all clear"))
        #expect(!AlertButtonAsk.matches("how many apps have alerts"))
        #expect(!AlertButtonAsk.matches("how are the alert groups set"))
        #expect(!AlertButtonAsk.matches("are notch alerts on"))
        #expect(!AlertButtonAsk.matches("have alerts been cleared"))
        #expect(!AlertButtonAsk.matches("how many memory pages need review"))
        #expect(!AlertButtonAsk.matches("what does the focus button say"))
    }
}

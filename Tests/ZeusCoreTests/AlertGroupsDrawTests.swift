import Testing
@testable import ZeusCore

struct AlertGroupsDrawTests {
    private func cards(_ plan: AlertGroupsDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyAlertsAreWaitingAndFromHowManyApps() {
        let clear = AlertGroupsDraw.plan(see: "Clear", alerts: "Hidden", apps: "Hidden")
        #expect(cards(clear) == ["Groups", "See: Clear", "Alerts: Hidden", "Apps: Hidden"])
        #expect(AlertGroupsAsk.line(see: "Clear", alerts: "Hidden", apps: "Hidden") == "Alerts are all clear.")
        #expect(clear.boltCaption(at: 0) == "Groups")
        #expect(clear.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Apps: Hidden")
        #expect(clear.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(AlertGroupsAsk.line(see: "Off", alerts: "Hidden", apps: "Hidden") == "Notifications are off, so the alert groups are hidden.")
        #expect(AlertGroupsAsk.line(see: "Access", alerts: "Hidden", apps: "Hidden") == "Full Disk Access is off, so the alert groups are hidden.")
        #expect(AlertGroupsAsk.line(see: "Failed", alerts: "Hidden", apps: "Hidden") == "The alert groups couldn't be read.")
        #expect(AlertGroupsAsk.line(see: "Ready", alerts: "1", apps: "1") == "1 alert is waiting from 1 app.")
        #expect(AlertGroupsAsk.line(see: "Ready", alerts: "4", apps: "1") == "4 alerts are waiting from 1 app.")
        #expect(AlertGroupsAsk.line(see: "Ready", alerts: "4", apps: "3") == "4 alerts are waiting from 3 apps.")
        #expect(cards(AlertGroupsDraw.plan(see: "Ready", alerts: "1", apps: "2")) == ["Groups", "Can't"])
        #expect(cards(AlertGroupsDraw.plan(see: "Clear", alerts: "1", apps: "1")) == ["Groups", "Can't"])
        #expect(AlertGroupsAsk.line(see: "Ready", alerts: "100", apps: "1") == "I can't read the alert groups.")
    }

    @Test func aPlainNotificationCountStaysOffThisAsk() {
        #expect(AlertGroupsAsk.matches("how many apps have alerts"))
        #expect(AlertGroupsAsk.matches("Hey Zeus, how many alert groups?"))
        #expect(AlertGroupsAsk.matches("are alerts from more than one app"))
        #expect(!AlertGroupsAsk.matches("how many notifications"))
        #expect(!AlertGroupsAsk.matches("how many alerts"))
        #expect(!AlertGroupsAsk.matches("are notch alerts on"))
        #expect(!AlertGroupsAsk.matches("how many clipboard images"))
        #expect(!AlertGroupsAsk.matches("how many routines have run"))
    }
}

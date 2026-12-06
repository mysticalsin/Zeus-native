import Testing
@testable import ZeusCore

struct NotificationCardLayoutTests {
    @Test func acceptStaysBesideDismissWhenTheRowHasRoom() {
        let plan = NotificationCardLayout.plan(body: "Hello", showsReply: false, showsSnooze: true, actionsVisible: true)
        #expect(plan.acceptOnOwnRow == false)
        #expect(plan.sharedTitles == ["Dismiss", "Snooze", "Accept"])
        #expect(plan.windowWidth == NotificationCardLayout.cardWidth + NotificationCardLayout.chromeBleed * 2)
        #expect(plan.windowHeight >= plan.cardHeight + NotificationCardLayout.chromeBleed * 2)
        #expect(plan.chromeBleed == NotificationCardLayout.chromeBleed)
    }

    @Test func acceptTakesItsOwnRowWhenReplyMakesTheRowTooTight() {
        let plan = NotificationCardLayout.plan(body: "Hello", showsReply: true, showsSnooze: true, actionsVisible: true)
        #expect(plan.acceptOnOwnRow == true)
        #expect(plan.sharedTitles == ["Reply", "Dismiss", "Snooze"])
        #expect(plan.sharedTitles.contains("Accept") == false)
        let beside = NotificationCardLayout.plan(body: "Hello", showsReply: false, showsSnooze: true, actionsVisible: true)
        #expect(plan.cardHeight > beside.cardHeight)
    }

    @Test func aNarrowNotificationCardPutsAcceptOnItsOwnRow() {
        let wide = NotificationCardLayout.plan(body: "Budget", showsReply: false, showsSnooze: false, actionsVisible: true, contentWidth: 320)
        let narrow = NotificationCardLayout.plan(body: "Budget", showsReply: false, showsSnooze: false, actionsVisible: true, contentWidth: 160)
        #expect(wide.acceptOnOwnRow == false)
        #expect(wide.sharedTitles == ["Dismiss", "Accept"])
        #expect(narrow.acceptOnOwnRow == true)
        #expect(narrow.sharedTitles == ["Dismiss"])
        #expect(narrow.cardHeight > wide.cardHeight)
    }

    @Test func theFullBodyIsReservedAndTheWindowHoldsTheChrome() {
        let one = NotificationCardLayout.plan(body: "Short", showsReply: false, showsSnooze: false, actionsVisible: false)
        let many = NotificationCardLayout.plan(body: String(repeating: "word ", count: 80), showsReply: false, showsSnooze: false, actionsVisible: false)
        let hidden = NotificationCardLayout.plan(body: "Short", showsReply: true, showsSnooze: true, actionsVisible: false)
        #expect(one.bodyLines == 1)
        #expect(many.bodyLines == NotificationCardLayout.maxBodyLines)
        #expect(many.cardHeight > one.cardHeight)
        #expect(hidden.acceptOnOwnRow == false)
        #expect(hidden.sharedTitles.isEmpty)
        #expect(one.windowWidth > NotificationCardLayout.cardWidth)
        #expect(one.windowHeight > one.cardHeight)
    }
}

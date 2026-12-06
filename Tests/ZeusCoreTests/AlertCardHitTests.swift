import Testing
@testable import ZeusCore

struct AlertCardHitTests {
    @Test func aPillCapsuleHitCoversTheTitleAndTheAcceptRow() {
        let screenMaxY = 1000.0
        let pillBody = 9.0
        let legacyBar = 30.0
        let anchor = 800.0
        let title = "Quarterly planning review notes for the whole design team"
        let body = String(repeating: "notes ", count: 24)
        let plan = AlertCardHit.plan(title: title, body: body, showsReply: true, hovered: true,
                                     decisionRow: true, badge: false)
        let box = AlertCardHit.hitBox(screenMaxY: screenMaxY, anchorMidX: anchor, topOffset: 0,
                                      bodyHeight: pillBody, plan: plan, behind: 2)
        let legacy = AlertCardHit.legacyBox(screenMaxY: screenMaxY, anchorMidX: anchor, topOffset: 0, barHeight: legacyBar)

        let drawnTop = screenMaxY - pillBody - AlertCardHit.gapUnderBody
        let titlePoint = drawnTop - 8
        #expect(!legacy.contains(anchor, titlePoint))
        #expect(box.contains(anchor, titlePoint))

        // Hovered, the card top is the hit top. The bottom of Accept is on the card and outside the old 128 pt drop.
        let acceptY = box.maxY - AlertCardHit.acceptBottom(plan) + 1
        #expect(box.contains(anchor, acceptY))
        #expect(!legacy.contains(anchor, acceptY))

        let bodyBottom = screenMaxY - pillBody
        #expect(box.maxY <= bodyBottom - (AlertCardHit.gapUnderBody - AlertCardHit.hoverLift))
        #expect(box.maxY < bodyBottom)
        #expect(AlertCardHit.actionsFitOnTheCard())
        #expect(plan.titleLines.count == 2)
        #expect(plan.bodyLines.count == 3)
        #expect(plan.showsReplyRow)
        #expect(plan.cardHeight > AlertCardHit.legacyActionHeight + AlertCardHit.legacySlack)
    }

    @Test func aHardwareBodyKeepsItsTopPlusTheLift() {
        let screenMaxY = 1000.0
        let body = 38.0
        let plan = AlertCardHit.plan(title: "Hi", body: "There", showsReply: false, hovered: false,
                                     decisionRow: true, badge: false)
        let box = AlertCardHit.hitBox(screenMaxY: screenMaxY, anchorMidX: 400, topOffset: 0,
                                      bodyHeight: body, plan: plan, behind: 0)
        let legacy = AlertCardHit.legacyBox(screenMaxY: screenMaxY, anchorMidX: 400, topOffset: 0, barHeight: body)
        #expect(box.maxY == legacy.maxY + AlertCardHit.hoverLift)
        #expect(plan.cardHeight == 93)
        #expect(plan.titleLines == ["Hi"])
        #expect(plan.bodyLines == ["There"])
        let drawnTop = screenMaxY - body - AlertCardHit.gapUnderBody
        let restingAccept = (box.maxY - AlertCardHit.hoverLift) - AlertCardHit.acceptBottom(plan) + 1
        #expect(abs(drawnTop - (box.maxY - AlertCardHit.hoverLift)) < 0.001)
        #expect(box.contains(400, restingAccept))
    }

    @Test func theLiftStaysUnderTheClosedBodyAndAShortStackStillHangs() {
        let bodyBottom = 500.0
        let body = 9.0
        let screenMaxY = bodyBottom + body
        let short = AlertCardHit.plan(title: "Hi", body: "There", showsReply: false, hovered: false,
                                      decisionRow: true, badge: false)
        let box = AlertCardHit.hitBox(screenMaxY: screenMaxY, anchorMidX: 10, topOffset: 0,
                                      bodyHeight: body, plan: short, behind: 2)
        #expect(box.maxY < bodyBottom)
        #expect(box.maxY == bodyBottom - AlertCardHit.gapUnderBody + AlertCardHit.hoverLift)
        #expect(AlertCardHit.fanExtra(cardHeight: short.cardHeight, behind: 2) > 0)
        #expect(AlertCardHit.fanExtra(cardHeight: 200, behind: 2) == 0)
        #expect(AlertCardHit.fanExtra(cardHeight: short.cardHeight, behind: 0) == 0)
    }

    @Test func wrappedLinesBreakOnWords() {
        #expect(AlertCardHit.wrapped("alpha beta", width: 30, advance: 6, limit: 2) == ["alpha", "beta"])
        #expect(AlertCardHit.wrapped("one two three", width: 56, advance: 8, limit: 2) == ["one two", "three"])
        let cut = AlertCardHit.wrapped("one two three", width: 56, advance: 8, limit: 1)
        #expect(cut == ["one…"])
        #expect(AlertCardHit.wrapped("abcdefghij", width: 48, advance: 8, limit: 2) == ["abcdef", "ghij"])
        #expect(AlertCardHit.wrapped("", width: 80, advance: 8, limit: 2).isEmpty)
        #expect(AlertCardHit.displayTitle("  ", appName: "Mail") == "Mail")
        #expect(AlertCardHit.displayTitle("Hello", appName: "Mail") == "Hello")
    }
}

import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite("Claude Code failure notice")
struct FailedNoticeChromeTests {
    private let window = GlanceTopBar.windowHeight
    private let lowestBar = CGFloat(TopBarPosition.maximum)

    private func layout(_ reason: String, notch: CGFloat = 184, agent: String = "Claude Code") -> FailedNoticeChrome.Layout {
        let gap: CGFloat = notch > 0 ? notch + 8 : 12
        return FailedNoticeChrome.layout(reason: reason, agent: agent, status: "Failed", notchGap: gap, barHeight: 32)
    }

    @Test func fullClaudeCodeFailureNoticeIsNotCut() {
        let long = String(repeating: "x", count: 400)
        let reason = AgentFailureParser.reason(code: "rate_limit", detail: long)
        let card = layout(reason)
        #expect(reason == "Rate limit reached: " + long)
        #expect(card.notice == reason)
        #expect(card.lines.joined() == reason)
        #expect(card.lines.allSatisfy { !$0.contains("…") })
        #expect(card.agentFits)
        #expect(card.statusFits)
        #expect(card.acceptFits())
    }

    @Test func aLongFailureNoticeStaysWholeAndKeepsAcceptInsideTheWindow() {
        let reason = "Rate limit reached: " + String(repeating: "retry later. ", count: 24) + "done"
        let card = layout(reason)
        #expect(card.notice == reason)
        #expect(card.lines.joined() == reason)
        #expect(!card.scrolls)
        #expect(card.agentFits && card.statusFits)
        #expect(card.acceptFits(windowHeight: window, topOffset: lowestBar))
        #expect(card.acceptFromScreenTop(topOffset: lowestBar) < window)
        #expect(FailedNoticeChrome.acceptTitle == "Accept")
    }

    @Test func aWideNotchUsedToClipClaudeCodeAndNowFitsFailed() {
        let notch: CGFloat = 300
        let gap = notch + 8
        let legacy = max(notch + 16 + 240, 480)
        let oldSide = FailedNoticeChrome.sideBudget(peekWidth: legacy, notchGap: gap)
        let card = layout("Rate limit reached", notch: notch)
        #expect(oldSide < card.agentWidth)
        #expect(card.peekWidth > legacy)
        #expect(card.agentFits)
        #expect(card.statusFits)
        #expect(card.sideBudget >= card.agentWidth)
        #expect(card.sideBudget >= card.statusWidth)
        #expect(card.notice == "Rate limit reached")
        #expect(!card.notice.contains("…"))
    }

    @Test func aHugeFailureNoticeScrollsAndAcceptStaysInsideTheWindow() {
        let reason = String(repeating: "wait ", count: 2_000) + "end"
        let card = layout(reason)
        #expect(card.scrolls)
        #expect(card.lines.joined() == card.notice)
        #expect(card.notice == reason)
        #expect(card.notice.count > 1_000)
        #expect(card.acceptFits())
        let bottom = lowestBar + card.barHeight + 10 + card.cardHeight
        #expect(bottom <= window + 0.5)
    }

    @Test func acceptOnTheFailureNoticeTakesTheMouse() {
        let card = layout("Rate limit reached")
        let peek = CGSize(width: max(480, card.peekWidth), height: card.barHeight + 10 + card.cardHeight)
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let fromTop = card.acceptFromScreenTop(topOffset: 0)
        let point = CGPoint(x: screen.midX, y: screen.maxY - fromTop)
        #expect(NotchPeekHitRules.takesMouse(point, size: peek, screenFrame: screen, topOffset: 0))
        let below = CGPoint(x: screen.midX, y: screen.maxY - (card.barHeight + 10 + card.cardHeight + 40))
        #expect(!NotchPeekHitRules.takesMouse(below, size: peek, screenFrame: screen, topOffset: 0))
        #expect(fromTop < card.barHeight + 10 + card.cardHeight)
    }

    @Test func aBlankFailureNoticeStillOffersAccept() {
        let card = layout(" \n\t")
        #expect(card.notice == FailedNoticeChrome.fallback)
        #expect(card.lines.joined() == FailedNoticeChrome.fallback)
        #expect(card.acceptFits())
        #expect(card.agentFits && card.statusFits)
    }
}

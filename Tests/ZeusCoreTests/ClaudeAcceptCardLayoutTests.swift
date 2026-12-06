import Testing
@testable import ZeusCore

@Suite("Claude Code Accept card")
struct ClaudeAcceptCardLayoutTests {
    private let island = 440.0
    private let bar = 32.0

    private func accept(message: String = "Details hidden. Accept or Deny here.", rich: Double = 0, maxLines: Int = 8) -> ClaudeAcceptCardLayout.Fit {
        ClaudeAcceptCardLayout.fit(
            mode: .actions(message: message, actions: ["Deny", "Accept"], boxed: false, richHeight: rich, maxLines: maxLines, showsRichDetail: false),
            islandWidth: island, barHeight: bar)
    }

    private func approve(_ message: String, boxed: Bool = true, rich: Double = 0) -> ClaudeAcceptCardLayout.Fit {
        ClaudeAcceptCardLayout.fit(
            mode: .actions(message: message, actions: ["Deny", "Approve"], boxed: boxed, richHeight: rich, maxLines: 8, showsRichDetail: rich > 0),
            islandWidth: island, barHeight: bar)
    }

    /// REG-1602: Accept stays fully drawn under the message, inside the notch window, and the first answer wins.
    @Test func theAcceptCardKeepsTheButtonInsideTheWindow() {
        #expect(ClaudeAcceptCardLayout.windowHeight == Double(GlanceTopBar.windowHeight))
        #expect(ClaudeAcceptCardLayout.barDrop == Double(TopBarPosition.maximum))
        #expect(!ClaudeAcceptCardLayout.drawsStatusOutline(whileApproval: true))
        #expect(ClaudeAcceptCardLayout.drawsStatusOutline(whileApproval: false))
        #expect(!ClaudeAcceptCardLayout.repeatsStatusInBar(whileApproval: true))
        #expect(ClaudeAcceptCardLayout.notice(primary: "Accept", secondary: "Deny", inMeeting: false) == ApprovalHiddenDetailCard.body)
        #expect(ClaudeAcceptCardLayout.notice(primary: "Accept", secondary: "Deny", inMeeting: true) == ApprovalHiddenDetailCard.body(inMeeting: true))
        #expect(!ClaudeAcceptCardLayout.notice(primary: "Approve", secondary: "Deny", inMeeting: false).contains("Settings > Privacy"))

        let card = accept()
        #expect(card.ownsActions)
        #expect(card.actions == ["Deny", "Accept"])
        #expect(card.actionWidths.last == ClaudeAcceptCardLayout.buttonWidth("Accept"))
        #expect(card.cardWidth == island)
        #expect(!card.stacked)
        #expect(card.lineCount >= 1)
        #expect(card.moreText == nil)
        let acceptWidth = card.actionWidths[1]
        let acceptRight = card.primaryCenterX + acceptWidth / 2
        #expect(abs(acceptRight - (card.cardWidth - ClaudeAcceptCardLayout.contentInset)) < 0.01)
        #expect(card.primaryCenterX - acceptWidth / 2 > ClaudeAcceptCardLayout.contentInset)
        #expect(card.primaryCenterY + ClaudeAcceptCardLayout.actionRow / 2 <= card.peekHeight - ClaudeAcceptCardLayout.footer)
        #expect(card.peekHeight > bar + 60)
        #expect(card.peekHeight < 300)
        #expect(card.peekHeight <= ClaudeAcceptCardLayout.windowHeight - ClaudeAcceptCardLayout.barDrop)

        let path = String(repeating: "a", count: 240)
        #expect(ClaudeAcceptCardLayout.displayCopy(path).count == 240)
        let over = String(repeating: "b", count: ClaudeAcceptCardLayout.copyLimit + 40)
        #expect(ClaudeAcceptCardLayout.displayCopy(over).count == ClaudeAcceptCardLayout.copyLimit)
        let long = approve(path)
        #expect(long.lineCount > 1 || long.moreText != nil)
        #expect(long.message.contains("\n") || long.moreText != nil)
        #expect(!long.message.contains("…"))
        #expect(long.actions.last == "Approve")
        #expect(long.peekHeight <= ClaudeAcceptCardLayout.windowHeight - ClaudeAcceptCardLayout.barDrop)
        #expect(long.primaryCenterY + ClaudeAcceptCardLayout.actionRow / 2 <= ClaudeAcceptCardLayout.windowHeight - ClaudeAcceptCardLayout.barDrop)
        let approveWidth = long.actionWidths[1]
        #expect(long.primaryCenterX + approveWidth / 2 <= long.cardWidth - ClaudeAcceptCardLayout.contentInset + 0.01)

        let huge = approve(String(repeating: "word ", count: 400), rich: 400)
        #expect(huge.richHeight < 400)
        #expect(huge.moreText != nil)
        #expect(huge.peekHeight <= ClaudeAcceptCardLayout.windowHeight - ClaudeAcceptCardLayout.barDrop)
        #expect(huge.primaryCenterY + ClaudeAcceptCardLayout.actionRow / 2 <= ClaudeAcceptCardLayout.windowHeight - ClaudeAcceptCardLayout.barDrop)

        let legacy = ClaudeAcceptCardLayout.fit(mode: .legacy(extra: 190, wide: true), islandWidth: island, barHeight: bar)
        #expect(!legacy.ownsActions)
        #expect(legacy.cardWidth == 520)
        #expect(legacy.peekHeight == bar + 98 + 190)

        let gate = ClaudeAcceptGate()
        #expect(gate.answer("allow"))
        #expect(gate.verdict == "allow")
        #expect(!gate.answer("deny"))
        #expect(gate.verdict == "allow")
        #expect(!ClaudeAcceptGate().answer("  "))
    }
}

import Testing
@testable import ZeusCore

@Suite("Claude Code prompt card")
struct ClaudePromptCardLayoutTests {
    private let content = 396.0
    private let bar = 32.0

    private func accept(_ message: String = "Details hidden. Accept or Deny here.") -> ClaudePromptCardLayout.Fit {
        ClaudePromptCardLayout.fit(message: message, primary: "Accept", secondary: "Deny",
                                   monospaced: false, contentWidth: content, barHeight: bar)
    }

    private func approve(_ message: String) -> ClaudePromptCardLayout.Fit {
        ClaudePromptCardLayout.fit(message: message, primary: "Approve", secondary: "Deny",
                                   monospaced: true, contentWidth: content, barHeight: bar)
    }

    /// REG-1742: Accept sits on its own row under the message, inside the notch window, and the title is not cut down.
    @Test func theAcceptButtonSitsOnItsOwnRowUnderTheMessage() {
        #expect(ClaudePromptCardLayout.windowHeight == 470)
        #expect(ClaudePromptCardLayout.barDrop == 24)
        #expect(!ClaudePromptCardLayout.drawsStatusOutline(whileApproval: true))
        #expect(ClaudePromptCardLayout.drawsStatusOutline(whileApproval: false))
        #expect(!ClaudePromptCardLayout.repeatsStatusInBar(whileApproval: true))
        #expect(ClaudePromptCardLayout.repeatsStatusInBar(whileApproval: false))

        let notice = ClaudePromptCardLayout.notice(primary: "Accept", secondary: "Deny", inMeeting: false)
        #expect(notice == "Details hidden. Accept or Deny here.")
        #expect(!notice.contains("Settings >"))
        let meeting = ClaudePromptCardLayout.notice(primary: "Approve", secondary: "Deny", inMeeting: true)
        #expect(meeting.contains("Meeting mode"))
        #expect(!meeting.contains("Settings >"))
        #expect(!meeting.contains("rm -rf"))

        let card = accept(notice)
        #expect(card.primary == "Accept")
        #expect(card.secondary == "Deny")
        #expect(card.primaryWidth == ClaudePromptCardLayout.buttonWidth("Accept"))
        #expect(card.lineCount == 1)
        #expect(card.moreText == nil)
        #expect(!card.message.contains("…"))
        #expect(card.actionTop >= card.messageBottom)
        #expect(card.actionTop >= card.messageBottom + ClaudePromptCardLayout.gap - 0.01)
        #expect(card.primaryCenterY - ClaudePromptCardLayout.actionRow / 2 >= card.messageBottom)
        let acceptRight = card.primaryCenterX + card.primaryWidth / 2
        #expect(abs(acceptRight - (ClaudePromptCardLayout.horizontalInset + card.contentWidth)) < 0.01)
        let denyLeft = card.primaryCenterX - card.primaryWidth / 2 - 8 - card.secondaryWidth
        #expect(denyLeft >= ClaudePromptCardLayout.horizontalInset)
        #expect(card.bodyHeight <= ClaudePromptCardLayout.bodyBudget(extra: ClaudePromptCardLayout.compactExtra))
        #expect(card.primaryCenterY + ClaudePromptCardLayout.actionRow / 2 <= bar + ClaudePromptCardLayout.peekBase + ClaudePromptCardLayout.compactExtra)
        #expect(bar + ClaudePromptCardLayout.peekBase + card.extra + ClaudePromptCardLayout.barDrop <= ClaudePromptCardLayout.windowHeight)

        let path = "rm -rf " + String(repeating: "/Users/tony/Projects/Zeus-native/Sources", count: 8)
        #expect(ClaudePromptCardLayout.displayCopy(path).count == path.count)
        #expect(!ClaudePromptCardLayout.displayCopy(path).contains("…"))
        let over = String(repeating: "b", count: ClaudePromptCardLayout.copyLimit + 40)
        #expect(ClaudePromptCardLayout.displayCopy(over).count == ClaudePromptCardLayout.copyLimit)
        #expect(!ClaudePromptCardLayout.displayCopy(over).contains("…"))
        #expect(ClaudePromptCardLayout.spoken(path).count <= 80)
        #expect(ClaudePromptCardLayout.spoken("ls") == "ls")

        let long = approve(path)
        #expect(long.lineCount > 1)
        #expect(long.lineCount <= ClaudePromptCardLayout.maxLines)
        #expect(long.moreText != nil)
        #expect(long.message.contains("/"))
        #expect(!long.message.contains("…"))
        #expect(long.primary == "Approve")
        #expect(long.actionTop >= long.messageBottom + ClaudePromptCardLayout.gap - 0.01)
        #expect(long.bodyHeight <= ClaudePromptCardLayout.bodyBudget(extra: long.extra) + 0.01)
        let peek = bar + ClaudePromptCardLayout.peekBase + long.extra
        #expect(long.primaryCenterY + ClaudePromptCardLayout.actionRow / 2 <= peek - ClaudePromptCardLayout.footer)
        #expect(peek + ClaudePromptCardLayout.barDrop <= ClaudePromptCardLayout.windowHeight)
        let approveRight = long.primaryCenterX + long.primaryWidth / 2
        #expect(approveRight <= ClaudePromptCardLayout.horizontalInset + long.contentWidth + 0.01)

        let preview = approve("Send\nhello there\nsecond line")
        #expect(preview.lineCount >= 2)
        #expect(preview.message.contains("Send"))
        #expect(preview.actionTop > preview.messageBottom)
    }
}

import CoreGraphics
import Testing
@testable import ZeusCore

@Suite("Claude Code Accept card")
struct ClaudeAcceptCardLayoutTests {
    @Test func acceptSitsOnItsOwnRowUnderTheNotice() throws {
        let layout = ClaudeAcceptCardLayout.action(
            message: ApprovalHiddenDetailCard.body,
            acceptTitle: ApprovalHiddenDetailCard.acceptTitle,
            denyTitle: ApprovalHiddenDetailCard.denyTitle)
        let accept = try #require(layout.acceptRow)
        let deny = try #require(layout.rows.first { $0.kind == .deny })
        let message = try #require(layout.rows.first { $0.kind == .message })
        #expect(layout.rows.filter { $0.kind == .accept }.count == 1)
        #expect(accept.text == "Accept")
        #expect(deny.text == "Deny")
        #expect(accept.top >= deny.bottom + ClaudeAcceptCardLayout.gap)
        #expect(deny.top >= message.bottom + ClaudeAcceptCardLayout.gap)
        #expect(layout.rows.allSatisfy { $0.kind == .accept || $0.bottom <= accept.top || $0.top >= accept.bottom })
        #expect(layout.contentWidth >= ClaudeAcceptCardLayout.minimumWidth(for: "Accept"))
        #expect(layout.peekExtension == ApprovalHiddenDetailCard.compactExtraHeight)
        let peek = 32 + ClaudeAcceptCardLayout.reservedPlainBody + layout.peekExtension
        #expect(peek < 300)
        #expect(TopBarPosition.maximum + peek <= GlanceTopBar.windowHeight)
    }

    @Test func aLongCommandWrapsAndKeepsAcceptInsideTheWindow() throws {
        let command = String(repeating: "rm -rf /tmp/zeus-build ", count: 80)
        let layout = ClaudeAcceptCardLayout.action(message: command, acceptTitle: "Approve", denyTitle: "Deny")
        let accept = try #require(layout.acceptRow)
        #expect(layout.hiddenLineCount > 0)
        #expect(layout.moreText == "+\(layout.hiddenLineCount) more")
        #expect(layout.messageHeight <= ClaudeAcceptCardLayout.messageVerticalPadding
                + ClaudeAcceptCardLayout.messageLineHeight * CGFloat(ClaudeAcceptCardLayout.maximumMessageLines))
        #expect(accept.text == "Approve")
        #expect(accept.top >= (layout.rows.first { $0.kind == .deny }?.bottom ?? 0) + ClaudeAcceptCardLayout.gap)
        let bottom = TopBarPosition.maximum + ClaudeAcceptCardLayout.budgetBarHeight + layout.belowBar
        #expect(bottom <= GlanceTopBar.windowHeight)
        #expect(layout.belowBar <= ClaudeAcceptCardLayout.bodyBudget)
        #expect(layout.contentWidth >= ClaudeAcceptCardLayout.minimumWidth(for: "Approve"))
    }

    @Test func theAcceptTitleStaysTheFullWord() throws {
        let hidden = ClaudeAcceptCardLayout.action(
            message: ApprovalHiddenDetailCard.meetingBody,
            acceptTitle: "Accept",
            denyTitle: "Deny",
            contentWidth: 40)
        let plan = ClaudeAcceptCardLayout.planReview()
        #expect(hidden.acceptTitle == "Accept")
        #expect(!hidden.acceptTitle.contains("…"))
        #expect(hidden.contentWidth >= ClaudeAcceptCardLayout.minimumWidth(for: "Accept"))
        #expect(plan.acceptTitle == "Approve Plan")
        #expect(!plan.acceptTitle.contains("…"))
        let approve = try #require(plan.acceptRow)
        let keep = try #require(plan.rows.first { $0.kind == .deny })
        #expect(approve.top >= keep.bottom + ClaudeAcceptCardLayout.gap)
        #expect(plan.rows.filter { $0.kind == .accept }.count == 1)
        let bottom = TopBarPosition.maximum + ClaudeAcceptCardLayout.budgetBarHeight + plan.belowBar
        #expect(bottom <= GlanceTopBar.windowHeight)
    }
}

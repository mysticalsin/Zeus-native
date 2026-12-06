import Testing
@testable import ZeusCore

@Suite("Needs you permission card")
struct NeedsYouPermissionCardTests {
    @Test func thePeekDoesNotRepeatTheAgentOrNeedsYou() {
        let card = NeedsYouPermissionCard.identity(
            compact: true, agent: "Claude Code", project: "zeus", tool: "Bash", danger: true, detailsHidden: false)
        #expect(card.line.map(\.role) == [.project, .tool])
        #expect(card.line.map(\.text) == ["zeus", "BASH"])
        #expect(!card.namesAgent)
        #expect(card.status == nil)
        #expect(card.danger)
        #expect(NeedsYouPermissionCard.dangerLabel == "DANGER")
        #expect(NeedsYouPermissionCard.statusLabel == "Needs you")
    }

    @Test func thePanelNamesTheAgentAndSaysNeedsYou() {
        let card = NeedsYouPermissionCard.identity(
            compact: false, agent: " Codex ", project: " website ", tool: "bash", danger: true, detailsHidden: false)
        #expect(card.line.map(\.role) == [.agent, .project, .tool])
        #expect(card.line.map(\.text) == ["Codex", "website", "BASH"])
        #expect(card.namesAgent)
        #expect(card.status == "Needs you")
        #expect(card.danger)
    }

    @Test func hiddenDetailsDropTheProjectAndBlankNamesLeaveNoSeparatorSlot() {
        let hidden = NeedsYouPermissionCard.identity(
            compact: false, agent: "Codex", project: "website", tool: "Edit", danger: false, detailsHidden: true)
        #expect(hidden.line.map(\.text) == ["Codex", "EDIT"])
        #expect(!hidden.danger)
        #expect(hidden.status == "Needs you")

        let blanks = NeedsYouPermissionCard.identity(
            compact: false, agent: "  ", project: "", tool: " \n ", danger: false, detailsHidden: false)
        #expect(blanks.line.isEmpty)
        #expect(!blanks.namesAgent)
        #expect(blanks.status == "Needs you")

        let peekToolOnly = NeedsYouPermissionCard.identity(
            compact: true, agent: "Claude Code", project: "", tool: "WebFetch", danger: false, detailsHidden: false)
        #expect(peekToolOnly.line.map(\.text) == ["WEBFETCH"])
        #expect(peekToolOnly.status == nil)
        let dotted = NeedsYouPermissionCard.identity(
            compact: true, agent: "Claude", project: "zeus", tool: "cli", danger: false, detailsHidden: false)
        #expect(dotted.line.map(\.text) == ["zeus", "CLI"])
    }

    @Test func theTrustActionIsNotPartOfTheCountdown() {
        #expect(NeedsYouPermissionCard.commandTruncatesTail)

        let both = NeedsYouPermissionCard.footer(secondsLeft: 87, timeoutNote: " then your terminal asks ", offersTrust: true)
        #expect(both.countdown == "87 s left, then your terminal asks")
        #expect(both.trustTitle == "Allow this whole chat")
        #expect(both.countdown?.contains("Allow this whole chat") == false)

        let noNote = NeedsYouPermissionCard.footer(secondsLeft: -3, timeoutNote: "  ", offersTrust: false)
        #expect(noNote.countdown == "0 s left")
        #expect(noNote.trustTitle == nil)

        let waiting = NeedsYouPermissionCard.footer(secondsLeft: nil, timeoutNote: "then your terminal asks", offersTrust: true)
        #expect(waiting.countdown == nil)
        #expect(waiting.trustTitle == "Allow this whole chat")
    }

    @Test func denyAndApproveHaveTheirOwnRowAndStayInsideTheCard() {
        #expect(NeedsYouPermissionCard.plainRows == ["identity", "command", "verdict", "footer"])
        #expect(NeedsYouPermissionCard.verdictHitHeight >= 32)
        #expect(NeedsYouPermissionCard.verdictMinWidth >= 76)
        #expect(NeedsYouPermissionCard.verdictSeparation >= 24)
        #expect(NeedsYouPermissionCard.denyTitle == "Deny")
        #expect(NeedsYouPermissionCard.approveTitle == "Approve")

        let card = NeedsYouPermissionCard.measure(hasOwnActions: false, detailsHidden: false, detailHeight: 0, previewHeight: 0)
        let center = NeedsYouPermissionCard.underBarGap
            + NeedsYouPermissionCard.headerHeight
            + NeedsYouPermissionCard.rowGap
            + NeedsYouPermissionCard.commandRowHeight
            + NeedsYouPermissionCard.rowGap
            + NeedsYouPermissionCard.verdictHitHeight / 2
        #expect(card.primaryCenterBelowBar == center)
        #expect(card.primaryCenterBelowBar > NeedsYouPermissionCard.underBarGap + NeedsYouPermissionCard.headerHeight + NeedsYouPermissionCard.commandRowHeight)
        let buttonBottom = card.primaryCenterBelowBar + NeedsYouPermissionCard.verdictHitHeight / 2
        #expect(card.belowBar >= buttonBottom + NeedsYouPermissionCard.footerHeight)
        #expect(card.primaryFromTrailing == NeedsYouPermissionCard.contentPadding + NeedsYouPermissionCard.verdictMinWidth / 2)
        #expect(card.primaryFromTrailing + NeedsYouPermissionCard.verdictMinWidth / 2 <= NeedsYouPermissionCard.plainCardWidth)
    }

    @Test func aPreviewOrADiffMovesApproveDownWithoutCoveringIt() {
        let plain = NeedsYouPermissionCard.measure(hasOwnActions: false, detailsHidden: false, detailHeight: 0, previewHeight: 0)
        let preview = NeedsYouPermissionCard.measure(hasOwnActions: false, detailsHidden: false, detailHeight: 0, previewHeight: 142)
        let block = 142 - NeedsYouPermissionCard.rowGap
        #expect(preview.primaryCenterBelowBar == plain.primaryCenterBelowBar + (block - NeedsYouPermissionCard.commandRowHeight))
        #expect(preview.belowBar > preview.primaryCenterBelowBar + NeedsYouPermissionCard.verdictHitHeight / 2)

        let diff = NeedsYouPermissionCard.measure(hasOwnActions: false, detailsHidden: false, detailHeight: 80, previewHeight: 0)
        #expect(diff.primaryCenterBelowBar == plain.primaryCenterBelowBar + 80 + NeedsYouPermissionCard.rowGap)
        #expect(diff.belowBar >= diff.primaryCenterBelowBar + NeedsYouPermissionCard.verdictHitHeight / 2 + NeedsYouPermissionCard.footerHeight)
    }

    @Test func hiddenDetailsKeepAPlainVerdictRowAndAPrivatePlanKeepsAccept() {
        let plain = NeedsYouPermissionCard.measure(hasOwnActions: false, detailsHidden: false, detailHeight: 0, previewHeight: 0)
        let privateLine = NeedsYouPermissionCard.measure(hasOwnActions: false, detailsHidden: true, detailHeight: 90, previewHeight: 50)
        #expect(privateLine == plain)

        let hidden = NeedsYouPermissionCard.measure(hasOwnActions: true, detailsHidden: true, detailHeight: 200, previewHeight: 40)
        let center = NeedsYouPermissionCard.underBarGap
            + NeedsYouPermissionCard.headerHeight
            + NeedsYouPermissionCard.rowGap
            + NeedsYouPermissionCard.noticeHeight
            + NeedsYouPermissionCard.rowGap
            + NeedsYouPermissionCard.verdictHitHeight / 2
        #expect(hidden.primaryCenterBelowBar == center)
        #expect(hidden.belowBar > hidden.primaryCenterBelowBar)

        let plan = NeedsYouPermissionCard.measure(hasOwnActions: true, detailsHidden: false, detailHeight: 190, previewHeight: 0)
        #expect(plan.primaryCenterBelowBar == NeedsYouPermissionCard.underBarGap + NeedsYouPermissionCard.headerHeight
            + NeedsYouPermissionCard.rowGap + 190 - NeedsYouPermissionCard.detailButtonInset)
        #expect(plan.belowBar > plan.primaryCenterBelowBar)
    }
}

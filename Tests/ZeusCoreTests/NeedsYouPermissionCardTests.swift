import CoreGraphics
import Foundation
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
        #expect(NeedsYouPermissionCard.needsYouTitle == "Needs you")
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

    @Test func theCommandKeepsItsStartAndTheTrustActionIsNotPartOfTheCountdown() {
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

    @Test func theCommandSitsAboveActionsThatStayTallEnoughToUse() {
        #expect(NeedsYouPermissionCard.denyTitle == "Deny")
        #expect(NeedsYouPermissionCard.approveTitle == "Approve")
        #expect(NeedsYouPermissionCard.actionHeight >= 28)
        #expect(NeedsYouPermissionCard.actionMinWidth >= 72)
        #expect(NeedsYouPermissionCard.commandBlockHeight == 30)
        #expect(NeedsYouPermissionCard.commandOnItsOwnRow(hasOwnActions: false, isChangePreview: false))
        #expect(!NeedsYouPermissionCard.commandOnItsOwnRow(hasOwnActions: true, isChangePreview: false))
        #expect(!NeedsYouPermissionCard.commandOnItsOwnRow(hasOwnActions: false, isChangePreview: true))

        let plain = NeedsYouPermissionCard.peekReserve(commandOnItsOwnRow: true)
        let preview = NeedsYouPermissionCard.peekReserve(commandOnItsOwnRow: false)
        #expect(plain == NeedsYouPermissionCard.legacyPeekReserve + NeedsYouPermissionCard.footerGrowth + NeedsYouPermissionCard.commandRowAddition)
        #expect(preview == NeedsYouPermissionCard.legacyPeekReserve + NeedsYouPermissionCard.footerGrowth)
        #expect(plain > preview)
        #expect(NeedsYouPermissionCard.approveCenterBelowBar(commandOnItsOwnRow: true, detailPush: 0)
                == NeedsYouPermissionCard.legacyApproveCenterBelowBar + NeedsYouPermissionCard.commandRowAddition)
        #expect(NeedsYouPermissionCard.approveCenterBelowBar(commandOnItsOwnRow: false, detailPush: 40) == 95)
        #expect(NeedsYouPermissionCard.panelReserve(commandOnItsOwnRow: true) > NeedsYouPermissionCard.legacyPanelReserve)
        #expect(NeedsYouPermissionCard.plainPanelReserve(commandOnItsOwnRow: true) > NeedsYouPermissionCard.legacyPlainPanelReserve)
    }

    @Test func theNotchCardDrawsTheCommandBeforeTheVerdictButtons() throws {
        let view = try source("Sources/Zeus/Notch/NotchView.swift")
        let command = try #require(view.range(of: "NeedsYouPermissionCard.commandTextHeight"))
        let deny = try #require(view.range(of: "NeedsYouPermissionCard.denyTitle"))
        let approve = try #require(view.range(of: "NeedsYouPermissionCard.approveTitle"))
        let allow = try #require(view.range(of: "NeedsYouPermissionCard.trustTitle"))
        let hit = try #require(view.range(of: "NeedsYouPermissionCard.actionHeight"))
        #expect(command.lowerBound < deny.lowerBound)
        #expect(deny.lowerBound < approve.lowerBound)
        #expect(approve.lowerBound < allow.lowerBound)
        #expect(allow.lowerBound < hit.lowerBound)
        #expect(view.contains("NeedsYouPermissionCard.peekReserve"))
        #expect(view.contains("NeedsYouPermissionCard.actionMinWidth"))
        #expect(view.contains("NeedsYouPermissionCard.commandTruncatesTail"))
        #expect(view.contains("title: \"Deny\"") == false)
        #expect(view.contains("title: \"Approve\"") == false)
        #expect(view.contains(".underline()") == false)
    }

    @Test func theHubShowsTheCardEvenWhenThePreviewListsNothing() throws {
        let page = try source("Sources/Zeus/TopBar/ChatPage.swift")
        let placed = try #require(page.range(of: "HubDecisionImpactRow"))
        let reply = try #require(page.range(of: "Reply to"))
        #expect(placed.lowerBound < reply.lowerBound)
        #expect(page.contains("if !impact.isEmpty") == false)
        let row = try source("Sources/Zeus/Agents/Hub/HubDecisionImpactRow.swift")
        let title = try #require(row.range(of: "NeedsYouPermissionCard.needsYouTitle"))
        let impact = try #require(row.range(of: "hub.decision.impact"))
        let allow = try #require(row.range(of: "hub.decision.allow-once"))
        let deny = try #require(row.range(of: "hub.decision.deny"))
        #expect(title.lowerBound < impact.lowerBound)
        #expect(impact.lowerBound < allow.lowerBound)
        #expect(row.contains("NeedsYouPermissionCard.actionHeight"))
        #expect(row.contains("NeedsYouPermissionCard.actionMinWidth"))
        #expect(row.contains("Approve") == false)
        #expect(deny.lowerBound > impact.lowerBound)
    }

    private func source(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }
}

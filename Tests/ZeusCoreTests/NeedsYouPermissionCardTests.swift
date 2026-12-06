import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite("Needs you permission card")
struct NeedsYouPermissionCardTests {
    @Test func theCommandSitsAboveActionsThatStayTallEnoughToUse() {
        #expect(NeedsYouPermissionCard.needsYouTitle == "Needs you")
        #expect(NeedsYouPermissionCard.denyTitle == "Deny")
        #expect(NeedsYouPermissionCard.approveTitle == "Approve")
        #expect(NeedsYouPermissionCard.allowChatTitle == "Allow this whole chat")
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
        let allow = try #require(view.range(of: "NeedsYouPermissionCard.allowChatTitle"))
        let hit = try #require(view.range(of: "NeedsYouPermissionCard.actionHeight"))
        #expect(command.lowerBound < deny.lowerBound)
        #expect(deny.lowerBound < approve.lowerBound)
        #expect(approve.lowerBound < allow.lowerBound)
        #expect(allow.lowerBound < hit.lowerBound)
        #expect(view.contains("NeedsYouPermissionCard.peekReserve"))
        #expect(view.contains("NeedsYouPermissionCard.actionMinWidth"))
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
        #expect(allow.lowerBound < deny.lowerBound)
        #expect(row.contains("NeedsYouPermissionCard.actionHeight"))
        #expect(row.contains("NeedsYouPermissionCard.actionMinWidth"))
        #expect(row.contains("Approve") == false)
    }

    private func source(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }
}

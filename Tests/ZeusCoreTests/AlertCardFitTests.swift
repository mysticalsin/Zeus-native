import Foundation
import Testing
@testable import ZeusCore

@Suite("Alert card fit")
struct AlertCardFitTests {
    @Test func aClaudeCodeFailedCardShowsTheWholeReasonAndKeepsAcceptInsideTheWindow() {
        let reason = "Claude Code failed: the build hit a rate limit while writing the alert card layout"
        let card = AlertCardFit.statusCard(
            agent: "Claude Code", project: "Zeus-native", summary: reason, statusLabel: "Failed",
            actionTitle: "Accept", reserveAction: true, barHeight: AlertCardFit.sizingBarHeight)
        #expect(card.agentFits)
        #expect(card.projectLines.joined(separator: " ") == "Zeus-native")
        #expect(card.summaryLines.joined(separator: " ") == reason)
        #expect(card.showsAllSummary)
        #expect(!card.summaryLines.contains { $0.contains("\u{2026}") })
        #expect(card.actionTop + AlertCardFit.actionRowHeight <= card.height)
        let bottom = AlertCardFit.lowestBarOffset + AlertCardFit.sizingBarHeight + AlertCardFit.peekGap + card.height
        #expect(bottom <= AlertCardFit.notchWindowHeight)
    }

    @Test func aHugeFailureReasonStopsBeforeTheWindowAndSaysHowMuchIsLeft() {
        let reason = (0..<400).map { "word\($0)" }.joined(separator: " ")
        let card = AlertCardFit.statusCard(
            agent: "Claude Code", project: "Zeus-native", summary: reason, statusLabel: "Failed",
            actionTitle: "Accept", reserveAction: true, barHeight: AlertCardFit.sizingBarHeight)
        #expect(!card.showsAllSummary)
        #expect(card.summaryLines.last?.hasPrefix("+") == true)
        #expect(card.summaryLines.last?.contains("more") == true)
        #expect(card.actionTop + AlertCardFit.actionRowHeight <= card.height)
        let bottom = AlertCardFit.lowestBarOffset + AlertCardFit.sizingBarHeight + AlertCardFit.peekGap + card.height
        #expect(bottom <= AlertCardFit.notchWindowHeight)
    }

    @Test func aLongAlertShowsEveryWordAndKeepsTheActionRowBelowTheText() {
        let body = "Mail from Ada about the Claude Code failure and the Accept button on the card that used to be cut off"
        let card = AlertCardFit.capsule(
            title: "Claude Code", body: body,
            actionTitles: ["Accept", "Open", "Snooze", "Clear"], showActions: true)
        #expect(card.showsAllText)
        #expect(card.titleLines == ["Claude Code"])
        #expect(card.bodyLines.joined(separator: " ") == body)
        #expect(card.buttonRows.flatMap { $0 } == ["Accept", "Open", "Snooze", "Clear"])
        let buttons = Double(card.buttonRows.count) * AlertCardFit.actionRowHeight
            + Double(max(0, card.buttonRows.count - 1)) * AlertCardFit.buttonRowGap
        #expect(card.actionTop + buttons <= card.height)
        #expect(card.actionTop > AlertCardFit.iconSize)
    }

    @Test func acceptButtonsKeepTheirFullTitlesAndWrapInsteadOfShrinking() {
        let wide = AlertCardFit.buttonRows(["Accept", "Deny", "Open", "Snooze", "Clear"], width: AlertCardFit.capsuleActionWidth)
        #expect(wide.flatMap { $0 } == ["Accept", "Deny", "Open", "Snooze", "Clear"])
        for row in wide {
            var used = 0.0
            for (index, title) in row.enumerated() {
                let width = AlertCardFit.buttonWidth(title)
                #expect(width >= Double(title.count) * 7.4 + 36)
                if index > 0 { used += AlertCardFit.buttonGap }
                used += width
            }
            #expect(used <= AlertCardFit.capsuleActionWidth)
        }
        let narrow = AlertCardFit.buttonWidth("Accept") + 4
        #expect(AlertCardFit.buttonRows(["Accept", "Approve"], width: narrow) == [["Accept"], ["Approve"]])
        #expect(AlertCardFit.buttonRows(["Deny", "Accept"], width: AlertCardFit.approvalActionWidth).count == 1)
        #expect(AlertCardFit.buttonRows(["Deny", "Approve"], width: AlertCardFit.approvalActionWidth).count == 1)
    }

    @Test func aLongWordIsSplitIntoFullPieces() {
        let word = String(repeating: "A", count: 50)
        let lines = AlertCardFit.wrap(word, columns: 12)
        #expect(lines.joined() == word)
        #expect(lines.allSatisfy { $0.count <= 12 })
        #expect(AlertCardFit.wrap("   ", columns: 12).isEmpty)
        #expect(AlertCardFit.wrap("", columns: 12).isEmpty)
    }

    @Test func aLongApprovalCommandKeepsAcceptInsideTheNotchWindow() {
        let text = (0..<80).map { "word\($0)" }.joined(separator: " ")
        let command = AlertCardFit.approvalCommand(text, barHeight: AlertCardFit.sizingBarHeight)
        #expect(!command.lines.isEmpty)
        #expect(!command.lines.contains { $0.contains("\u{2026}") })
        let bottom = AlertCardFit.lowestBarOffset + AlertCardFit.sizingBarHeight + AlertCardFit.approvalBase + command.extraHeight
        #expect(bottom <= AlertCardFit.notchWindowHeight)
        let short = AlertCardFit.approvalCommand("ls", barHeight: AlertCardFit.sizingBarHeight)
        #expect(short.showsAll)
        #expect(short.lines.joined(separator: " ") == "ls")
        #expect(short.extraHeight > 0)
    }

    @Test func aQuietRestingAlertStillHasRoomForItsTitle() {
        let card = AlertCardFit.capsule(title: "Claude Code", body: "Failed", actionTitles: ["Open", "Snooze", "Clear"], showActions: false)
        #expect(card.showsAllText)
        #expect(card.buttonRows.isEmpty)
        #expect(card.height >= AlertCardFit.restFloor)
        #expect(card.titleLines == ["Claude Code"])
        #expect(card.bodyLines == ["Failed"])
    }
}

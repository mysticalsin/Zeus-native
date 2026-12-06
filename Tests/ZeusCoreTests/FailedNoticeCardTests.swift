import Foundation
import Testing
@testable import ZeusCore

@Suite("Failed notice card")
struct FailedNoticeCardTests {
    private let reason = "Claude Code failed while writing the notification card. The build hit a rate limit, then the layout clipped the reason and the Open button onto one line."

    private func card(reason: String, barHeight: Double = FailedNoticeCard.sizingBarHeight,
                      action: String? = "Open") -> FailedNoticeCard.Plan {
        FailedNoticeCard.plan(agent: "Claude Code", project: "Zeus-native", reason: reason,
                              status: "Failed", actionTitle: action, barHeight: barHeight)
    }

    private func insideWindow(_ plan: FailedNoticeCard.Plan, barHeight: Double) -> Bool {
        let bottom = FailedNoticeCard.lowestBarOffset + barHeight + FailedNoticeCard.peekGap + plan.height
        return bottom <= FailedNoticeCard.windowHeight
    }

    @Test func aClaudeCodeFailedCardShowsTheWholeReasonAndKeepsOpenInsideTheWindow() {
        for bar in [FailedNoticeCard.sizingBarHeight, FailedNoticeCard.tightBarHeight] {
            let plan = card(reason: reason, barHeight: bar)
            #expect(plan.agent == "Claude Code")
            #expect(plan.status == "Failed")
            #expect(plan.statusOnHeader)
            #expect(plan.agentLines == ["Claude Code"])
            #expect(plan.showsEveryWord)
            #expect(plan.projectLines.joined(separator: " ") == "Zeus-native")
            #expect(FailedNoticeCard.words(in: plan.reasonLines.joined(separator: " ")) == FailedNoticeCard.words(in: reason))
            #expect(!plan.reasonLines.contains { $0.contains("\u{2026}") })
            #expect(plan.reasonLines.allSatisfy { $0.range(of: #"^\+\d+ more$"#, options: .regularExpression) == nil })
            #expect(plan.scrolls == false)
            #expect(plan.viewport == plan.contentHeight)
            #expect(plan.actionTitle == "Open")
            #expect(plan.actionFits)
            #expect(plan.actionTop >= plan.contentTop + plan.contentHeight)
            #expect(plan.actionTop + FailedNoticeCard.actionHeight <= plan.height)
            #expect(insideWindow(plan, barHeight: bar))
            #expect(plan.spoken.contains(reason))
            #expect(plan.spoken.hasPrefix("Claude Code. Failed."))
        }
    }

    @Test func aHugeFailureReasonStaysInTheCardAndScrollsInsteadOfDroppingWords() {
        let huge = (0..<400).map { "word\($0)" }.joined(separator: " ")
        let plan = card(reason: huge, barHeight: FailedNoticeCard.tightBarHeight)
        #expect(plan.showsEveryWord)
        #expect(plan.scrolls)
        #expect(plan.viewport < plan.contentHeight)
        #expect(plan.viewport >= FailedNoticeCard.lineHeight)
        #expect(FailedNoticeCard.words(in: plan.reasonLines.joined(separator: " ")) == FailedNoticeCard.words(in: huge))
        #expect(!plan.reasonLines.contains { $0.contains("\u{2026}") })
        #expect(plan.reasonLines.allSatisfy { $0.range(of: #"^\+\d+ more$"#, options: .regularExpression) == nil })
        #expect(plan.actionTitle == "Open")
        #expect(plan.actionTop + FailedNoticeCard.actionHeight <= plan.height)
        #expect(insideWindow(plan, barHeight: FailedNoticeCard.tightBarHeight))
    }

    @Test func aLongWordStaysWholeWhenItIsSplitAcrossLines() {
        let word = String(repeating: "A", count: 50)
        let lines = FailedNoticeCard.wrap(word, columns: FailedNoticeCard.columns)
        #expect(FailedNoticeCard.showsEveryWord(word, lines: lines))
        #expect(lines.joined() == word)
        #expect(lines.allSatisfy { $0.count <= FailedNoticeCard.columns })
        #expect(lines.dropLast().allSatisfy { $0.count == FailedNoticeCard.columns })
        #expect(FailedNoticeCard.wrap("   ", columns: 12).isEmpty)
        #expect(FailedNoticeCard.showsEveryWord("", lines: []))
        #expect(!FailedNoticeCard.showsEveryWord(word, lines: ["+\(lines.count) more"]))
        #expect(!FailedNoticeCard.showsEveryWord("kept", lines: ["ke\u{2026}"]))
    }

    @Test func openKeepsItsFullTitleOnTheRowUnderTheReason() {
        let width = FailedNoticeCard.buttonWidth("Open")
        #expect(width >= Double("Open".count) * FailedNoticeCard.buttonCharWidth + FailedNoticeCard.buttonExtra)
        #expect(width <= FailedNoticeCard.textWidth)
        let plan = card(reason: reason)
        #expect(plan.actionFits)
        #expect(plan.actionTop > plan.contentTop)
        let quiet = FailedNoticeCard.plan(agent: "Claude Code", project: "Zeus-native",
                                          reason: "No activity for a while", status: "Quiet",
                                          actionTitle: "Open", barHeight: FailedNoticeCard.sizingBarHeight)
        #expect(quiet.status == "Quiet")
        #expect(quiet.showsEveryWord)
        #expect(quiet.scrolls == false)
        #expect(quiet.actionFits)
        #expect(insideWindow(quiet, barHeight: FailedNoticeCard.sizingBarHeight))
        let noButton = card(reason: reason, action: nil)
        #expect(noButton.actionTitle == nil)
        #expect(noButton.actionFits)
        #expect(noButton.showsEveryWord)
        #expect(insideWindow(noButton, barHeight: FailedNoticeCard.sizingBarHeight))
    }
}

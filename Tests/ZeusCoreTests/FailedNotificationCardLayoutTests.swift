import Foundation
import Testing
@testable import ZeusCore

/// The Claude Code failure notice is a full card. The reason is wrapped, and Open and Accept stay
/// inside the notch window. This does not render SwiftUI or click a control on a Mac.
@Suite("Failed notification card") struct FailedNotificationCardLayoutTests {
    private let claude = "Rate limit reached: 429 Too Many Requests"
    /// The notch window is 470 pt. The bar can sit 24 pt down, and the card starts under a 32 pt bar plus a 10 pt gap.
    private let budget = FailedNotificationCardLayout.windowBudget(windowHeight: 470, topOffset: 24, barHeight: 32, gap: 10)

    private func card(_ reason: String, canOpen: Bool = true, budget: CGFloat? = nil) -> FailedNotificationCardLayout {
        FailedNotificationCardLayout.layout(reason: reason, canOpen: canOpen, budget: budget ?? self.budget)
    }

    @Test func claudeCodeFailureShowsTheFullReasonAndBothControls() {
        let layout = card(claude)
        #expect(layout.lines == [claude])
        #expect(layout.moreText == nil)
        #expect(layout.hiddenLines == 0)
        #expect(layout.spoken == claude)
        #expect(layout.controls == ["Open", "Accept"])
        #expect(layout.fitsWindow)
        #expect(layout.actionRowMinY + FailedNotificationCardLayout.actionRowHeight + FailedNotificationCardLayout.bottomPadding == layout.height)
        #expect(layout.height > FailedNotificationCardLayout.headerHeight + FailedNotificationCardLayout.actionRowHeight)
    }

    @Test func openIsOmittedWhenTheTerminalCannotBeBroughtForward() {
        let layout = card(claude, canOpen: false)
        #expect(layout.controls == ["Accept"])
        #expect(layout.height == card(claude, canOpen: true).height)
        #expect(layout.fitsWindow)
    }

    @Test func aLongFailureKeepsOpenAndAcceptInsideTheWindow() {
        let reason = Array(repeating: "Claude Code failed while writing the patch", count: 24).joined(separator: " ")
        let layout = card(reason)
        #expect(layout.fitsWindow)
        #expect(layout.height <= budget)
        #expect(layout.hiddenLines > 1)
        #expect(layout.moreText == "+\(layout.hiddenLines) more lines")
        #expect(layout.controls == ["Open", "Accept"])
        #expect(layout.lines.allSatisfy { $0.count <= FailedNotificationCardLayout.charactersPerLine })
        #expect(layout.actionRowMinY + FailedNotificationCardLayout.actionRowHeight <= layout.height)
        let visible = layout.lines.joined(separator: " ")
        #expect(layout.spoken.hasPrefix(visible))
        #expect(!layout.lines.contains(where: { $0.hasSuffix("…") }))
    }

    @Test func aWrappedFailureLineNeverExceedsTheCardWidth() {
        let layout = card("API Error: 500 the provider rejected the turn because the request was too large for this session")
        #expect(layout.lines.count > 1)
        #expect(layout.hiddenLines == 0)
        #expect(layout.lines.joined(separator: " ") == layout.spoken)
        #expect(layout.lines.allSatisfy { $0.count <= FailedNotificationCardLayout.charactersPerLine })
        #expect(layout.fitsWindow)
        #expect(layout.controls == ["Open", "Accept"])
    }

    @Test func aSingleLongWordDoesNotPaintPastTheLine() {
        let word = String(repeating: "x", count: 140)
        let layout = card(word)
        #expect(layout.lines.allSatisfy { $0.count <= FailedNotificationCardLayout.charactersPerLine })
        #expect(layout.lines.joined() == word)
        #expect(layout.controls == ["Open", "Accept"])
        #expect(layout.fitsWindow)
    }

    @Test func anEmptyFailureStillKeepsOpenAndAccept() {
        let layout = card("  \n\t ")
        #expect(layout.spoken == FailedNotificationCardLayout.fallback)
        #expect(layout.lines == [FailedNotificationCardLayout.fallback])
        #expect(layout.controls == ["Open", "Accept"])
        #expect(layout.fitsWindow)
    }

    @Test func hiddenDetailsReplaceTheReasonAndKeepTheControls() {
        #expect(FailedNotificationCardLayout.displayReason(claude, detailsHidden: false, inMeeting: false) == claude)
        #expect(FailedNotificationCardLayout.displayReason(claude, detailsHidden: true, inMeeting: false) == "Details hidden (Settings > Privacy)")
        #expect(FailedNotificationCardLayout.displayReason(claude, detailsHidden: true, inMeeting: true) == "Details hidden (Meeting mode)")
        let layout = card(FailedNotificationCardLayout.displayReason(claude, detailsHidden: true, inMeeting: false))
        #expect(layout.spoken == "Details hidden (Settings > Privacy)")
        #expect(layout.controls == ["Open", "Accept"])
    }

    @Test func prepareFlattensNewlinesAndCutsOnAWord() {
        #expect(FailedNotificationCardLayout.prepare("API Error: 500\nretry later") == "API Error: 500 retry later")
        let words = Array(repeating: "abcdef", count: 400).joined(separator: " ")
        let prepared = FailedNotificationCardLayout.prepare(words)
        #expect(prepared.count <= FailedNotificationCardLayout.preparedLimit + 1)
        #expect(prepared.hasSuffix("…"))
        #expect(prepared.dropLast().hasSuffix("abcdef"))
    }
}

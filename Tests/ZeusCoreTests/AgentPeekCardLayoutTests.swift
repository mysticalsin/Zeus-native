import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite("Agent peek card")
struct AgentPeekCardLayoutTests {
    @Test func aFailedOrStalledIslandDoesNotDrawAStatusOutline() {
        #expect(!AgentPeekCardLayout.drawsIslandOutline(for: .failed))
        #expect(!AgentPeekCardLayout.drawsIslandOutline(for: .stalled))
        #expect(AgentPeekCardLayout.drawsIslandOutline(for: .working))
        #expect(AgentPeekCardLayout.drawsIslandOutline(for: .needsYou))
        #expect(AgentPeekCardLayout.drawsIslandOutline(for: .done))
        #expect(AgentPeekCardLayout.drawsIslandOutline(for: .idle))
    }

    @Test func theBarDoesNotRepeatAStatusTheCardAlreadyShows() {
        #expect(AgentPeekCardLayout.barStatus(state: .failed, cardShowsStatusChip: true) == "")
        #expect(AgentPeekCardLayout.barStatus(state: .stalled, cardShowsStatusChip: true) == "")
        #expect(AgentPeekCardLayout.barStatus(state: .done, cardShowsStatusChip: true) == "")
        #expect(AgentPeekCardLayout.barStatus(state: .failed, cardShowsStatusChip: false) == "Failed")
        #expect(AgentPeekCardLayout.barStatus(state: .needsYou, cardShowsStatusChip: false) == "Needs you")
        #expect(AgentPeekCardLayout.barStatus(state: .working, cardShowsStatusChip: false) == "Running")
        #expect(AgentPeekCardLayout.barStatus(state: .idle, cardShowsStatusChip: false) == "")
    }

    @Test func hiddenDetailsAreAFullNoticeNotAOneLineStub() {
        let open = AgentPeekCardLayout.hiddenBody(inMeeting: false, canOpen: true)
        #expect(!open.contains(AgentPeekCardLayout.retiredStub))
        #expect(open.contains("Open"))
        #expect(open.contains("Settings > Privacy"))
        #expect(AgentPeekCardLayout.bodyLines(open) >= 2)
        let meeting = AgentPeekCardLayout.hiddenBody(inMeeting: true, canOpen: true)
        #expect(meeting.contains("Open"))
        #expect(meeting.contains("meeting"))
        let closed = AgentPeekCardLayout.hiddenBody(inMeeting: false, canOpen: false)
        #expect(!closed.contains("Open the terminal"))
        #expect(closed.contains("Settings > Privacy"))
        let shown = AgentPeekCardLayout.shownBody(summary: "Rate limit reached", detailsHidden: false, inMeeting: false, canOpen: true)
        #expect(shown == "Rate limit reached")
        #expect(AgentPeekCardLayout.shownBody(summary: "secret", detailsHidden: true, inMeeting: false, canOpen: true) == open)
        #expect(!AgentPeekCardLayout.shownBody(summary: "secret", detailsHidden: true, inMeeting: false, canOpen: true).contains("secret"))
    }

    @Test func aLongFailureReservesTheBodyAndTheActionRowInsideTheWindow() {
        let reason = String(repeating: "rate limit reached ", count: 8)
        let tall = AgentPeekCardLayout.cardHeight(body: reason)
        let short = AgentPeekCardLayout.cardHeight(body: "Stopped")
        #expect(AgentPeekCardLayout.bodyLines(reason) > 1)
        #expect(AgentPeekCardLayout.bodyLines(reason) <= AgentPeekCardLayout.bodyLineLimit)
        #expect(tall > short)
        #expect(tall >= AgentPeekCardLayout.actionRowHeight + AgentPeekCardLayout.titleHeight + AgentPeekCardLayout.bodyLineHeight * 2)
        // Bar, gap, and the card stay inside the notch window, so Open and close are drawn.
        #expect(tall + 32 + 10 < 470)
        #expect(AgentPeekCardLayout.minimumWidth >= 520)
    }

    @Test func aHiddenPromptNamesAcceptAndALongCommandReservesMoreThanOneLine() {
        let accept = AgentPeekCardLayout.approvalBody(command: "rm -rf build", detailsHidden: true, inMeeting: false, offersAccept: true)
        #expect(accept.contains("Accept or Deny"))
        #expect(!accept.contains(AgentPeekCardLayout.retiredStub))
        #expect(AgentPeekCardLayout.bodyLines(accept) >= 2)
        let approve = AgentPeekCardLayout.approvalBody(command: "ls", detailsHidden: true, inMeeting: true, offersAccept: false)
        #expect(approve.contains("Approve or Deny"))
        #expect(approve.contains("meeting"))
        let long = String(repeating: "echo hello ", count: 20)
        let shown = AgentPeekCardLayout.approvalBody(command: long, detailsHidden: false, inMeeting: false, offersAccept: false)
        #expect(shown == long)
        #expect(AgentPeekCardLayout.extraBodyHeight(text: shown) > 0)
        #expect(AgentPeekCardLayout.stackedCommandExtra(text: "ls") == AgentPeekCardLayout.stackedCommandRow)
        #expect(AgentPeekCardLayout.stackedCommandExtra(text: long) > AgentPeekCardLayout.stackedCommandRow)
        #expect(AgentPeekCardLayout.extraBodyHeight(text: "ls") == 0)
    }

    @Test func eachSideOfTheNotchHoldsAFullTitle() {
        let notch: CGFloat = 184
        let width = AgentPeekCardLayout.islandWidth(notchWidth: notch, floor: 440)
        let side = (width - 2 * AgentPeekCardLayout.contentInset - (notch + AgentPeekCardLayout.notchGapSlack)) / 2
        #expect(side >= AgentPeekCardLayout.shoulderContent)
        let wideNotch: CGFloat = 360
        let wide = AgentPeekCardLayout.islandWidth(notchWidth: wideNotch, floor: 440)
        let wideSide = (wide - 2 * AgentPeekCardLayout.contentInset - (wideNotch + AgentPeekCardLayout.notchGapSlack)) / 2
        #expect(wideSide >= AgentPeekCardLayout.shoulderContent)
        #expect(AgentPeekCardLayout.islandWidth(notchWidth: .nan, floor: 440) == 440)
    }

    @Test func aLongUnbrokenTokenWrapsOntoMoreThanOneLine() {
        let token = String(repeating: "a", count: 80)
        let shown = AgentPeekCardLayout.shownBody(summary: token, detailsHidden: false, inMeeting: false, canOpen: true)
        #expect(shown.contains("\u{200B}"))
        #expect(AgentPeekCardLayout.bodyLines(shown) >= 2)
        #expect(AgentPeekCardLayout.bodyLines(shown) <= AgentPeekCardLayout.bodyLineLimit)
        let command = AgentPeekCardLayout.approvalBody(command: token, detailsHidden: false, inMeeting: false, offersAccept: false)
        #expect(command.contains("\u{200B}"))
        #expect(AgentPeekCardLayout.extraBodyHeight(text: command) > 0)
        #expect(AgentPeekCardLayout.cardHeight(body: shown) + 32 + 10 < 470)
    }

    @Test func aMessageLongerThanFourLinesStaysInsideTheWindowWithTheActionRow() {
        let token = String(repeating: "x", count: 320)
        let shown = AgentPeekCardLayout.shownBody(summary: token, detailsHidden: false, inMeeting: false, canOpen: true)
        let lines = AgentPeekCardLayout.bodyLines(shown)
        #expect(lines > 4)
        #expect(lines <= AgentPeekCardLayout.bodyLineLimit)
        let card = AgentPeekCardLayout.cardHeight(body: shown)
        #expect(card > AgentPeekCardLayout.actionRowHeight + AgentPeekCardLayout.titleHeight + AgentPeekCardLayout.bodyLineHeight * 4)
        // 38 pt bar, 10 pt gap, 24 pt drop: the action row is still inside the 470 pt window.
        #expect(card + 38 + 10 + 24 <= 470)
    }
}

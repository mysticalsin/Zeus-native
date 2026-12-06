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
        let hidden = AgentPeekCardLayout.shownBody(summary: "secret", detailsHidden: true, inMeeting: false, canOpen: true)
        #expect(hidden == AgentPeekCardLayout.wrapping(open))
        #expect(!hidden.contains("secret"))
    }

    @Test func aLongFailureReservesTheBodyAndTheActionRowInsideTheWindow() {
        let reason = String(repeating: "rate limit reached ", count: 8)
        let tall = AgentPeekCardLayout.cardHeight(body: reason)
        let short = AgentPeekCardLayout.cardHeight(body: "Stopped")
        #expect(AgentPeekCardLayout.bodyLines(reason) > 1)
        #expect(AgentPeekCardLayout.bodyLines(reason) <= AgentPeekCardLayout.bodyLineLimit)
        #expect(tall > short)
        #expect(tall >= AgentPeekCardLayout.buttonRowHeight + AgentPeekCardLayout.titleHeight + AgentPeekCardLayout.lineBox * 2)
        let fullest = AgentPeekCardLayout.cardHeight(body: String(repeating: "x", count: 400))
        #expect(AgentPeekCardLayout.bodyLines(String(repeating: "x", count: 400)) == AgentPeekCardLayout.bodyLineLimit)
        // Lowest bar position, a 38 pt bar, and the 10 pt gap: Open and close stay inside the notch window.
        #expect(TopBarPosition.maximum + 38 + 10 + fullest <= GlanceTopBar.windowHeight)
        #expect(AgentPeekCardLayout.minimumWidth >= 520)
    }

    @Test func aHiddenPromptNamesAcceptAndALongCommandReservesMoreThanOneLine() {
        let accept = AgentPeekCardLayout.approvalBody(command: "rm -rf build", detailsHidden: true, inMeeting: false, offersAccept: true)
        #expect(accept.contains("\(AgentPeekCardLayout.acceptTitle) or \(AgentPeekCardLayout.denyTitle)"))
        #expect(accept.contains(AgentPeekCardLayout.acceptTitle))
        #expect(!accept.contains(AgentPeekCardLayout.retiredStub))
        #expect(!accept.contains("rm -rf"))
        #expect(AgentPeekCardLayout.bodyLines(accept) >= 2)
        let approve = AgentPeekCardLayout.approvalBody(command: "ls", detailsHidden: true, inMeeting: true, offersAccept: false)
        #expect(approve.contains("\(AgentPeekCardLayout.approveTitle) or \(AgentPeekCardLayout.denyTitle)"))
        #expect(approve.contains("meeting"))
        #expect(!approve.contains("ls"))
        let long = String(repeating: "echo hello ", count: 20)
        let shown = AgentPeekCardLayout.approvalBody(command: long, detailsHidden: false, inMeeting: false, offersAccept: false)
        #expect(shown == long)
        #expect(AgentPeekCardLayout.bodyLines(shown) > 1)
        #expect(AgentPeekCardLayout.extraBodyHeight(text: shown) > 0)
        #expect(AgentPeekCardLayout.stackedCommandExtra(text: "ls") == AgentPeekCardLayout.stackedCommandRow)
        #expect(AgentPeekCardLayout.stackedCommandExtra(text: long) > AgentPeekCardLayout.stackedCommandRow)
        #expect(AgentPeekCardLayout.extraBodyHeight(text: "ls") == 0)
        // The base island already holds one line. The extra must cover the button row and the countdown under it.
        let oneLineBottom = AgentPeekCardLayout.approvalBottom(lines: 1)
        #expect(oneLineBottom <= 98 + AgentPeekCardLayout.stackedCommandExtra(text: "ls"))
        let lines = AgentPeekCardLayout.bodyLines(shown)
        #expect(AgentPeekCardLayout.approvalBottom(lines: lines) <= 98 + AgentPeekCardLayout.stackedCommandExtra(text: shown))
        #expect(TopBarPosition.maximum + 38 + 98 + AgentPeekCardLayout.stackedCommandExtra(text: shown) <= GlanceTopBar.windowHeight)
    }

    @Test func eachSideOfTheNotchHoldsAFullTitle() {
        let notch: CGFloat = 184
        let width = AgentPeekCardLayout.islandWidth(notchWidth: notch, floor: 440)
        let gap = AgentPeekCardLayout.notchGap(notchWidth: notch)
        let side = (width - 2 * AgentPeekCardLayout.contentInset - gap) / 2
        #expect(side >= AgentPeekCardLayout.shoulderContent)
        let wideNotch: CGFloat = 360
        let wide = AgentPeekCardLayout.islandWidth(notchWidth: wideNotch, floor: 440)
        let wideGap = AgentPeekCardLayout.notchGap(notchWidth: wideNotch)
        let wideSide = (wide - 2 * AgentPeekCardLayout.contentInset - wideGap) / 2
        #expect(wideSide >= AgentPeekCardLayout.shoulderContent)
        #expect(AgentPeekCardLayout.islandWidth(notchWidth: .nan, floor: 440) == 440)
        #expect(AgentPeekCardLayout.notchGap(notchWidth: 0) == 12)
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
        #expect(TopBarPosition.maximum + 38 + 10 + AgentPeekCardLayout.cardHeight(body: shown) <= GlanceTopBar.windowHeight)
    }
}

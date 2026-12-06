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
        let secret = AgentPeekCardLayout.shownBody(summary: "secret", detailsHidden: true, inMeeting: false, canOpen: true)
        #expect(secret == open)
        #expect(!secret.contains("secret"))
    }

    @Test func aFailureLongerThanTheOldCutStaysWholeAndTheActionRowStaysInsideTheWindow() {
        let detail = String(repeating: "x", count: 600)
        let payload = JSONValue.object([
            "hook_event_name": .string("StopFailure"),
            "session_id": .string("s1"),
            "error": .string("server_error"),
            "error_details": .string(detail),
        ])
        let event = AgentHookNormalizer.normalize(payload, source: .claudeCode)
        let stored = event?.detail ?? ""
        #expect(stored.contains(detail))
        #expect(!stored.contains("…"))
        #expect(stored.count > AgentPeekCardLayout.retiredOneLineLimit)
        #expect(AgentFailureParser.reason(code: "server_error", detail: detail).count < 170)
        #expect(AgentCardCopy.failure(stored) == stored)

        let shown = AgentPeekCardLayout.shownBody(summary: stored, detailsHidden: false, inMeeting: false, canOpen: true)
        #expect(AgentPeekCardLayout.spoken(shown).contains(detail))
        #expect(!shown.contains("…"))
        #expect(AgentPeekCardLayout.bodyLines(shown) > AgentPeekCardLayout.retiredLineCap)
        #expect(AgentPeekCardLayout.noticeScrolls(body: shown, barHeight: AgentPeekCardLayout.standardBarHeight))
        let card = AgentPeekCardLayout.noticeCardHeight(body: shown, barHeight: AgentPeekCardLayout.standardBarHeight)
        let short = AgentPeekCardLayout.noticeCardHeight(body: "Stopped", barHeight: AgentPeekCardLayout.standardBarHeight)
        #expect(card > short)
        #expect(card > 58)
        #expect(AgentPeekCardLayout.lowestBarOffset + AgentPeekCardLayout.standardBarHeight + 10 + card
                <= AgentPeekCardLayout.windowHeight)
        let hidden = AgentPeekCardLayout.shownBody(summary: stored, detailsHidden: true, inMeeting: false, canOpen: true)
        #expect(!hidden.contains(detail))
        #expect(!AgentPeekCardLayout.spoken(hidden).contains(detail))
    }

    @Test func aLongAcceptPromptKeepsTheWholeCommandAndHidesItWhenDetailsAreOff() {
        let command = String(repeating: "echo ", count: 40) + String(repeating: "a", count: 80)
        let input = JSONValue.object(["command": .string(command)])
        let stored = AgentCardCopy.prompt(tool: "Bash", input: input)
        #expect(stored == command)
        #expect(stored.count > AgentPeekCardLayout.retiredOneLineLimit)
        let shown = AgentPeekCardLayout.approvalBody(command: stored, detailsHidden: false, inMeeting: false, offersAccept: false)
        #expect(AgentPeekCardLayout.spoken(shown) == command)
        #expect(AgentPeekCardLayout.bodyLines(shown) > 1)
        #expect(AgentPeekCardLayout.extraBodyHeight(text: shown) > 0)
        #expect(AgentPeekCardLayout.commandExtra(text: shown, barHeight: 32) >= AgentPeekCardLayout.stackedCommandRow)
        #expect(AgentPeekCardLayout.lowestBarOffset + 32 + 98 + AgentPeekCardLayout.commandExtra(text: shown, barHeight: 32)
                <= AgentPeekCardLayout.windowHeight)
        let accept = AgentPeekCardLayout.approvalBody(command: command, detailsHidden: true, inMeeting: false, offersAccept: true)
        #expect(accept.contains("Accept or Deny"))
        #expect(!accept.contains(AgentPeekCardLayout.retiredStub))
        #expect(!AgentPeekCardLayout.spoken(accept).contains("echo"))
        #expect(!AgentPeekCardLayout.spoken(accept).contains("aaaa"))
        let approve = AgentPeekCardLayout.approvalBody(command: "ls", detailsHidden: true, inMeeting: true, offersAccept: false)
        #expect(approve.contains("Approve or Deny"))
        #expect(approve.contains("meeting"))
        #expect(AgentPeekCardLayout.stackedCommandExtra(text: "ls") == AgentPeekCardLayout.stackedCommandRow)
        #expect(AgentPeekCardLayout.visibleCommandLines(text: "ls", barHeight: 32) == 1)
        #expect(!AgentPeekCardLayout.commandScrolls(text: "ls", barHeight: 32))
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
        #expect(AgentPeekCardLayout.minimumWidth >= 520)
    }

    @Test func aLongUnbrokenTokenWrapsOntoMoreThanOneLine() {
        let token = String(repeating: "a", count: 80)
        let shown = AgentPeekCardLayout.shownBody(summary: token, detailsHidden: false, inMeeting: false, canOpen: true)
        #expect(shown.contains("\u{200B}"))
        #expect(AgentPeekCardLayout.spoken(shown) == token)
        #expect(AgentPeekCardLayout.bodyLines(shown) >= 2)
        let command = AgentPeekCardLayout.approvalBody(command: token, detailsHidden: false, inMeeting: false, offersAccept: false)
        #expect(command.contains("\u{200B}"))
        #expect(AgentPeekCardLayout.spoken(command) == token)
        #expect(AgentPeekCardLayout.extraBodyHeight(text: command) > 0)
    }
}

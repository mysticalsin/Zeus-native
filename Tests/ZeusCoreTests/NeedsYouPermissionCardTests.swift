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
}

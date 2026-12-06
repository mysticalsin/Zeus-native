import Testing
@testable import ZeusCore

@Suite("Agent failure notice")
struct AgentFailureNoticeTests {
    @Test func aFailureNoticeThatFitsTheCardIsKeptWhole() {
        let detail = "API Error: 500\nThe model stopped while streaming.\nRequest id: req_1234567890abcdef"
        #expect(AgentFailureNotice.fit(detail) == detail)
        #expect(detail.contains("\n"))
        let parsed = AgentFailureParser.reason(code: "server_error", detail: detail)
        #expect(parsed.contains("\n"))
        #expect(parsed.contains("Request id: req_1234567890abcdef"))
        #expect(parsed.hasPrefix("The service had an error: "))
        #expect(!parsed.contains("…"))
        let eighty = String(repeating: "rate limit reached ", count: 6)
        #expect(eighty.count > 80)
        #expect(AgentFailureParser.reason(code: nil, detail: eighty) == eighty)
        #expect(AgentFailureNotice.forCard(nil) == "The agent stopped with an error")
        #expect(AgentFailureNotice.forCard(detail) == detail)
        let command = "rm -rf " + String(repeating: "build/", count: 20)
        #expect(command.count > 80)
        #expect(AgentFailureNotice.fit(command) == command)
        #expect(ApprovalHiddenDetailCard.verdictLabelFits("Accept"))
        #expect(ApprovalHiddenDetailCard.verdictLabelFits("Deny"))
        #expect(ApprovalHiddenDetailCard.verdictLabelFits("Approve"))
        #expect(ApprovalHiddenDetailCard.acceptTitle == "Accept")
        #expect(ApprovalHiddenDetailCard.verdictMinWidth >= 96)
    }

    @Test func aNoticePastTheCardWindowKeepsAFullPrefix() {
        let word = "notice "
        let text = String(repeating: word, count: 200)
        let shown = AgentFailureNotice.fit(text)
        #expect(text.count > AgentFailureNotice.capacity)
        #expect(shown.count <= AgentFailureNotice.capacity)
        #expect(shown.hasSuffix("…"))
        let body = String(shown.dropLast())
        #expect(text.hasPrefix(body))
        #expect(body.hasSuffix("notice"))
        let token = String(repeating: "a", count: AgentFailureNotice.capacity + 40)
        let cut = AgentFailureNotice.fit(token)
        #expect(cut.count == AgentFailureNotice.capacity)
        #expect(cut.hasSuffix("…"))
        #expect(cut.dropLast().allSatisfy { $0 == "a" })
        let ownWords = "The service had an error while streaming\nRequest id: req_abcdef"
        #expect(AgentFailureParser.reason(code: "server_error", detail: ownWords) == ownWords)
    }

    @Test func aZeroWidthSpaceStaysInTheFittedNotice() {
        #expect(AgentFailureNotice.fit("\u{200B}") == "\u{200B}")
        #expect(AgentFailureNotice.fit(" \u{200B} ") == "\u{200B}")
        #expect(AgentFailureNotice.fit(" \t\n\r\u{00A0}") == "")
    }
}

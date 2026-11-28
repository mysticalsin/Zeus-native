import Testing
@testable import ZeusCore

struct AccountButtonDrawTests {
    private func cards(_ plan: AccountButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAccountButtonSays() {
        let press = AccountButtonDraw.plan(face: "Press", keys: "Mixed")
        #expect(cards(press) == ["Account", "Face: Press", "Keys: Mixed"])
        #expect(AccountButtonAsk.line(face: "Hidden", keys: "Dim") == "Sign out is hidden, and every key button says Save and is dim, and Sign in stays dim.")
        #expect(AccountButtonAsk.line(face: "Out", keys: "Remove") == "The button says Sign out, and every key button says Remove, and Sign in stays dim.")
        #expect(AccountButtonAsk.line(face: "Press", keys: "Mixed") == "The button says Press again, and the key buttons are mixed, and Sign in stays dim.")
        #expect(press.boltCaption(at: 0) == "Account")
        #expect(press.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Keys: Mixed")
        #expect(press.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(AccountButtonDraw.plan(face: "Hidden", keys: "Remove")) == ["Account", "Can't"])
        #expect(AccountButtonAsk.line(face: "Out", keys: "Dim") == "I can't read the account buttons.")
    }

    @Test func whoAnswersAndTheBrowserButtonStayOffThisAsk() {
        #expect(AccountButtonAsk.matches("what does the account button say"))
        #expect(AccountButtonAsk.matches("Hey Zeus, does the account button say sign out?"))
        #expect(AccountButtonAsk.matches("how's the account button set"))
        #expect(AccountButtonAsk.matches("is sign out hidden"))
        #expect(!AccountButtonAsk.matches("who answers"))
        #expect(!AccountButtonAsk.matches("which provider"))
        #expect(!AccountButtonAsk.matches("which chat model"))
        #expect(!AccountButtonAsk.matches("what does the separate browser button say"))
        #expect(!AccountButtonAsk.matches("what does the voice design button say"))
    }
}

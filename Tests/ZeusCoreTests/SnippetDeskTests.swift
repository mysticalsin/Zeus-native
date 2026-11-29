import Testing
@testable import ZeusCore

@Suite("Snippet desk")
struct SnippetDeskTests {
    private let context = SnippetDesk.Context(clipboard: "from the clipboard", dateText: "2026-11-29", timeText: "09:15")

    @Test func expandsClipboardDateAndTime() {
        var state = SnippetDesk.State.closed
        state = SnippetDesk.reduce(state, .save(trigger: "sig", body: "Hello {{clipboard}} on {{date}} at {{time}}"))
        let text = SnippetDesk.expand("sig", in: state, context: context)
        #expect(text == "Hello from the clipboard on 2026-11-29 at 09:15")
        #expect(state.open == false)
    }

    @Test func anUnknownTriggerDoesNotExpand() {
        let state = SnippetDesk.reduce(.closed, .save(trigger: "sig", body: "Hello"))
        #expect(SnippetDesk.expand("other", in: state, context: context) == nil)
        #expect(SnippetDesk.expand(" sig ", in: state, context: context) == "Hello")
    }

    @Test func aPinnedSnippetStaysFirst() {
        var state = SnippetDesk.reduce(.closed, .opened)
        state = SnippetDesk.reduce(state, .save(trigger: "alpha", body: "A"))
        state = SnippetDesk.reduce(state, .save(trigger: "beta", body: "B"))
        state = SnippetDesk.reduce(state, .pin(trigger: "beta"))
        #expect(SnippetDesk.listed(state).map(\.trigger) == ["beta", "alpha"])
        let readout = SnippetDeskReadout.make(state)
        #expect(readout.visible)
        #expect(readout.rows.map(\.title) == ["beta", "alpha"])
        #expect(readout.rows[0].accessibilityLabel == "beta, pinned")
        state = SnippetDesk.reduce(state, .query("alp"))
        #expect(SnippetDesk.listed(state).map(\.trigger) == ["alpha"])
    }

    @Test func aTriggerWithASpaceIsRefused() {
        let state = SnippetDesk.reduce(.closed, .save(trigger: "my sig", body: "Hello"))
        #expect(state.snippets.isEmpty)
        let empty = SnippetDesk.reduce(state, .save(trigger: "sig", body: "   "))
        #expect(empty.snippets.isEmpty)
        let replaced = SnippetDesk.reduce(state, .save(trigger: "sig", body: "One"))
        let again = SnippetDesk.reduce(replaced, .save(trigger: "sig", body: "Two"))
        #expect(again.snippets.count == 1)
        #expect(again.snippets[0].body == "Two")
    }

    @Test func aClosedDeskStillExpands() {
        var state = SnippetDesk.reduce(.closed, .save(trigger: "sig", body: "One"))
        state = SnippetDesk.reduce(state, .opened)
        state = SnippetDesk.reduce(state, .closed)
        #expect(SnippetDesk.expand("sig", in: state, context: context) == "One")
        #expect(SnippetDeskReadout.make(state).visible == false)
    }
}

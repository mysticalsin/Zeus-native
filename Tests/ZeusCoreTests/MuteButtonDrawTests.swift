import Testing
@testable import ZeusCore

struct MuteButtonDrawTests {
    private func cards(_ plan: MuteButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMuteButtonSays() {
        let mixed = MuteButtonDraw.plan(word: "Mixed", trust: "Shown")
        #expect(cards(mixed) == ["Mute", "Word: Mixed", "Trust: Shown"])
        #expect(MuteButtonAsk.line(word: "None", trust: "Hidden") == "No app is listed, so Mute is hidden, and Clear all is hidden.")
        #expect(MuteButtonAsk.line(word: "Mute", trust: "Shown") == "Every listed app says Mute and macOS settings, and Clear all and Stop trusting are on the trusted chats.")
        #expect(MuteButtonAsk.line(word: "Unmute", trust: "Hidden") == "Every listed app says Unmute and macOS settings, and Clear all is hidden.")
        #expect(MuteButtonAsk.line(word: "Mixed", trust: "Shown") == "Mute and Unmute are both on the list, and macOS settings is on each app, and Clear all and Stop trusting are on the trusted chats.")
        #expect(mixed.boltCaption(at: 0) == "Mute")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Trust: Shown")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(MuteButtonDraw.plan(word: "Gone", trust: "Shown")) == ["Mute", "Can't"])
        #expect(MuteButtonAsk.line(word: "Mute", trust: "Gone") == "I can't read the mute buttons.")
    }

    @Test func theMutedCountAndTheMusicLineStayOffThisAsk() {
        #expect(MuteButtonAsk.matches("what does the mute button say"))
        #expect(MuteButtonAsk.matches("Hey Zeus, is unmute on a notifying app?"))
        #expect(MuteButtonAsk.matches("how's the mute button set"))
        #expect(MuteButtonAsk.matches("is stop trusting on a trusted chat"))
        #expect(!MuteButtonAsk.matches("how many apps are muted"))
        #expect(!MuteButtonAsk.matches("are any apps muted"))
        #expect(!MuteButtonAsk.matches("how many chats are trusted"))
        #expect(!MuteButtonAsk.matches("how is trust set"))
        #expect(!MuteButtonAsk.matches("quiet app settings"))
        #expect(!MuteButtonAsk.matches("can you drag the music progress"))
    }
}

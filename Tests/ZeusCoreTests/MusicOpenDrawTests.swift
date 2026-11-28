import Testing
@testable import ZeusCore

struct MusicOpenDrawTests {
    private func cards(_ plan: MusicOpenDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheOpenMusicButtonSays() {
        let hidden = MusicOpenDraw.plan(see: "Live", app: "Spotify", lyric: "Hidden")
        #expect(cards(hidden) == ["Open", "See: Live", "App: Spotify", "Lyric: Hidden"])
        #expect(MusicOpenAsk.line(see: "Idle", app: "Music", lyric: "Shown") == "Nothing is playing. The button says Open Music, and the lyrics button is on the page.")
        #expect(MusicOpenAsk.line(see: "Idle", app: "Chrome", lyric: "Shown") == "Nothing is playing. The button says Open Chrome, and the lyrics button is on the page.")
        #expect(MusicOpenAsk.line(see: "Live", app: "Spotify", lyric: "Hidden") == "Something is playing. The button says Open Spotify, and the lyrics button is hidden.")
        #expect(MusicOpenAsk.line(see: "Live", app: "Music", lyric: "Shown") == "Something is playing. The button says Open Music, and the lyrics button is on the page.")
        #expect(hidden.boltCaption(at: 0) == "Open")
        #expect(hidden.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Lyric: Hidden")
        #expect(hidden.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(MusicOpenDraw.plan(see: "Idle", app: "Music", lyric: "Hidden")) == ["Open", "Can't"])
        #expect(cards(MusicOpenDraw.plan(see: "Live", app: "Radio", lyric: "Shown")) == ["Open", "Can't"])
        #expect(MusicOpenAsk.line(see: "Idle", app: "Spotify", lyric: "Hidden") == "I can't read the music open button.")
    }

    @Test func thePlayButtonAndTheLyricsStayOffThisAsk() {
        #expect(MusicOpenAsk.matches("what does the open music button say"))
        #expect(MusicOpenAsk.matches("Hey Zeus, is the lyrics button drawn?"))
        #expect(MusicOpenAsk.matches("how's the music open button set"))
        #expect(MusicOpenAsk.matches("does the open button say open spotify"))
        #expect(!MusicOpenAsk.matches("what does the play button say"))
        #expect(!MusicOpenAsk.matches("are the lyrics showing"))
        #expect(!MusicOpenAsk.matches("is the lyrics button on"))
        #expect(!MusicOpenAsk.matches("where is the music from"))
        #expect(!MusicOpenAsk.matches("is a speaker name waiting to be confirmed"))
        #expect(!MusicOpenAsk.matches("what does the recordly new button say"))
    }
}

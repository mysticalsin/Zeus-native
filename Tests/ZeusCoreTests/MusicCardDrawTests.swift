import Testing
@testable import ZeusCore

struct MusicCardDrawTests {
    private func cards(_ plan: MusicCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whichMusicFaceIsOnHome() {
        let disc = MusicCardDraw.plan(see: "On", face: "Disc", hear: "Playing")
        #expect(cards(disc) == ["Music", "See: On", "Face: Disc", "Hear: Playing"])
        #expect(MusicCardAsk.line(see: "Off", face: "Hidden", hear: "Hidden") == "The music card is not on Home.")
        #expect(MusicCardAsk.line(see: "On", face: "Art", hear: "Quiet") == "The music card is art, and nothing is playing.")
        #expect(MusicCardAsk.line(see: "On", face: "Disc", hear: "Playing") == "The music card is a disc, and a track is playing.")
        #expect(MusicCardAsk.line(see: "On", face: "Cassette", hear: "Quiet") == "The music card is a cassette, and nothing is playing.")
        #expect(MusicCardAsk.line(see: "On", face: "Wave", hear: "Playing") == "The music card is a wave, and a track is playing.")
        #expect(MusicCardAsk.line(see: "On", face: "Lyrics", hear: "Quiet") == "The music card is lyrics, and nothing is playing.")
        #expect(disc.boltCaption(at: 0) == "Music")
        #expect(disc.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Hear: Playing")
        #expect(disc.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(MusicCardDraw.plan(see: "Off", face: "Art", hear: "Quiet")) == ["Music", "Can't"])
        #expect(cards(MusicCardDraw.plan(see: "On", face: "Art", hear: "Hidden")) == ["Music", "Can't"])
        #expect(MusicCardAsk.line(see: "On", face: "Vinyl", hear: "Quiet") == "I can't read the music card.")
    }

    @Test func theTrackNameStaysOffThisAsk() {
        #expect(MusicCardAsk.matches("which music face is on home"))
        #expect(MusicCardAsk.matches("Hey Zeus, is the music card on home?"))
        #expect(MusicCardAsk.matches("how's the music card set"))
        #expect(MusicCardAsk.matches("is the home music card playing"))
        #expect(!MusicCardAsk.matches("what does the play button say"))
        #expect(!MusicCardAsk.matches("are skip buttons on the music card"))
        #expect(!MusicCardAsk.matches("are the lyrics showing"))
        #expect(!MusicCardAsk.matches("what is the music style"))
        #expect(!MusicCardAsk.matches("which clock face is on home"))
        #expect(!MusicCardAsk.matches("what is playing"))
    }
}

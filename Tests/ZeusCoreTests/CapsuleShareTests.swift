import Foundation
import Testing
@testable import ZeusCore

@Suite("Preferred Record experience and music capsule share")
struct CapsuleShareTests {
    @Test func preferredExperienceStaysTheFixedGrid() {
        #expect(RecordExperience.preferred == .fixedGrid)
        #expect(RecordExperience.resolve(nil) == .fixedGrid)
        #expect(RecordExperience.resolve("") == .fixedGrid)
        #expect(RecordExperience.resolve("  fixedGrid  ") == .fixedGrid)
        #expect(RecordExperience.resolve("scroll") == .fixedGrid)
        #expect(RecordExperience.resolve("stage") == .fixedGrid)
        #expect(RecordExperience.fixedGrid.isPreferred)
        #expect(RecordExperience.windowPageColumns == 2)
        #expect(RecordExperience.windowPageRows == 3)
        #expect(RecordExperience.windowPageSize == 6)
        #expect(RecordExperience.settingID == "record.experience")
    }

    @Test func aFullPageDoesNotScrollAndAShortMeasurementDoes() {
        let minimum = 204.0
        #expect(RecordExperience.scrolls(offeredHeight: 0, minimumHeight: minimum) == false)
        #expect(RecordExperience.scrolls(offeredHeight: -1, minimumHeight: minimum) == false)
        #expect(RecordExperience.scrolls(offeredHeight: minimum, minimumHeight: minimum) == false)
        #expect(RecordExperience.scrolls(offeredHeight: minimum + 20, minimumHeight: minimum) == false)
        #expect(RecordExperience.scrolls(offeredHeight: minimum - 1, minimumHeight: minimum))
        #expect(RecordExperience.scrolls(offeredHeight: 80, minimumHeight: 0) == false)
    }

    @Test func anEmptyTitleIsNotShared() {
        let blank = MusicCapsuleShare.Facts(title: " \n\t ", artist: "M83", sourceName: "Spotify",
                                             trackURI: "spotify:track:6rqhFgbbKwnb9MLmUQDhG6")
        #expect(MusicCapsuleShare.card(blank) == nil)
        let titled = MusicCapsuleShare.Facts(title: "Midnight City", artist: "M83", sourceName: "Spotify",
                                              trackURI: "spotify:track:6rqhFgbbKwnb9MLmUQDhG6")
        let card = MusicCapsuleShare.card(titled)
        #expect(card?.text == "Midnight City \u{00B7} M83")
        #expect(card?.spoken == "Midnight City by M83")
        #expect(card?.label == "Share")
        #expect(card?.symbol == "square.and.arrow.up")
        #expect(card?.link == "https://open.spotify.com/track/6rqhFgbbKwnb9MLmUQDhG6")
        #expect(card.map(MusicCapsuleShare.items) == [
            "Midnight City \u{00B7} M83",
            "https://open.spotify.com/track/6rqhFgbbKwnb9MLmUQDhG6",
        ])
        #expect(card?.text.contains("Spotify") == false)
    }

    @Test func aTrackWithoutALinkSharesTheLineOnly() {
        let music = MusicCapsuleShare.Facts(title: "Midnight City", artist: "", sourceName: "Music")
        let card = MusicCapsuleShare.card(music)
        #expect(card?.text == "Midnight City")
        #expect(card?.spoken == "Midnight City")
        #expect(card?.link == nil)
        #expect(card.map(MusicCapsuleShare.items) == ["Midnight City"])
        let episode = MusicCapsuleShare.Facts(title: "Show", artist: "Host", sourceName: "Spotify",
                                               trackURI: "spotify:episode:6rqhFgbbKwnb9MLmUQDhG6")
        #expect(MusicCapsuleShare.card(episode)?.link == nil)
        let http = MusicCapsuleShare.Facts(title: "Show", artist: "Host", sourceName: "Chrome",
                                            pageURL: "http://example.com/watch")
        #expect(MusicCapsuleShare.card(http)?.link == nil)
        let local = MusicCapsuleShare.Facts(title: "Show", artist: "Host", sourceName: "Chrome",
                                             pageURL: "https://files.local/watch")
        #expect(MusicCapsuleShare.card(local)?.link == nil)
        let address = MusicCapsuleShare.Facts(title: "Show", artist: "Host", sourceName: "Chrome",
                                               pageURL: "https://127.0.0.1/watch")
        #expect(MusicCapsuleShare.card(address)?.link == nil)
    }

    @Test func anHttpsPageAndASpotifyURLCanBeShared() {
        let page = MusicCapsuleShare.Facts(title: "Talk", artist: "Ada", sourceName: "Chrome",
                                            pageURL: "https://example.com/talk")
        #expect(MusicCapsuleShare.card(page)?.link == "https://example.com/talk")
        let open = MusicCapsuleShare.Facts(title: "Midnight City", artist: "M83", sourceName: "Spotify",
                                            trackURI: "https://open.spotify.com/track/6rqhFgbbKwnb9MLmUQDhG6")
        #expect(MusicCapsuleShare.card(open)?.link == "https://open.spotify.com/track/6rqhFgbbKwnb9MLmUQDhG6")
        let wrapped = MusicCapsuleShare.Facts(title: "Midnight\nCity", artist: "M83", sourceName: "Music")
        #expect(MusicCapsuleShare.card(wrapped)?.text == "Midnight City \u{00B7} M83")
    }
}

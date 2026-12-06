import Foundation
import Testing
@testable import ZeusCore

@Suite struct PlaybackClockLiveAlignmentTests {
    @Test func callerSuppliedMarksMoveTheUpwardArrowAndDoNotCallAProvider() throws {
        let speech = RoadsterFixture.thrustSpeech
        let characters = speech.map(String.init)
        let starts = (0..<characters.count).map { Double($0) * 0.01 }
        let ends = starts.map { $0 + 0.01 }
        let duration = try #require(RoadsterFixture.phrases.first { $0.beatID == "thrust" }?.duration)
        #expect((ends.last ?? 0) <= duration)
        let fragment = ExplanationElevenLabsAlignment.Fragment(characters: characters, starts: starts, ends: ends)
        let marks = PlaybackClockLiveAlignment.marks(from: [fragment], duration: duration)
        let word = RoadsterFixture.tokenIndex(speech, "upward")
        let upward = try #require(marks.first { $0.wordIndex == word })
        #expect(upward.start > 0.05)
        #expect(upward.start != RoadsterFixture.upwardMark.start)

        var player = RoadsterPlayer()
        player.liveMarks = ["thrust-speech": marks]
        let report = player.liveAlignment()
        #expect(report.pass == 2)
        #expect(report.providerCalled == false)
        #expect(PlaybackClockLiveAlignment.providerCalled == false)
        #expect(report.source == PlaybackClockLiveAlignment.callerSource)
        #expect(report.replacedChunks == ["thrust-speech"])
        #expect(report.phraseFallbackChunks.isEmpty)
        #expect(RoadsterFixture.alignmentReport.liveProvider == "not run")

        let onset = RoadsterFixture.phraseStart("thrust") + upward.start
        let scheduled = try #require(try player.schedule().first { $0.cueID == "thrust-up" })
        #expect(scheduled.alignment == .word)
        #expect(abs(scheduled.onset - onset) < 1e-9)
        player.clock.seek(to: onset - 0.05)
        #expect(try player.admittedScene().objects["thrust"] == nil)
        #expect(try player.frame().mark("thrust") == nil)
        player.clock.seek(to: onset + RoadsterFixture.revealDuration)
        #expect(try player.admittedScene().objects["thrust"]?.geometry.kind == .arrow)
        #expect(try player.frame().mark("thrust")?.kind == .arrow)
        let error = PlaybackClockLiveAlignment.onsetError(onset: onset,
                                                          sample: PlaybackClockSample(presentationTime: onset))
        #expect(error == 0)

        var fixture = RoadsterPlayer()
        let fixtureOnset = try #require(try fixture.schedule().first { $0.cueID == "thrust-up" })
        #expect(fixtureOnset.alignment == .word)
        #expect(abs(fixtureOnset.onset - (RoadsterFixture.phraseStart("thrust") + RoadsterFixture.upwardMark.start)) < 1e-9)
        #expect(fixture.liveAlignment().source == PlaybackClockLiveAlignment.fixtureSource)
        fixture.clock.seek(to: onset)
        #expect(try fixture.frame().mark("thrust") == nil)
    }

    @Test func aPartialLiveMarkSetFallsTheChunkBackToThePhrase() throws {
        let climbs = ExplanationAlignmentMark(
            wordIndex: RoadsterFixture.tokenIndex(RoadsterFixture.jumpSpeech, "climbs"),
            start: RoadsterFixture.climbsMark.start, end: RoadsterFixture.climbsMark.end)
        var player = RoadsterPlayer()
        player.liveMarks = ["jump-speech": [climbs]]
        let report = player.liveAlignment()
        #expect(report.providerCalled == false)
        #expect(report.pass == 2)
        #expect(report.source == PlaybackClockLiveAlignment.callerSource)
        #expect(report.phraseFallbackChunks == ["jump-speech"])
        #expect(report.replacedChunks.isEmpty)

        let schedule = try player.schedule()
        let jumpIDs = ["jump-climbs", "jump-leaves", "jump-arc", "jump-lands", "jump-label"]
        let phraseStart = RoadsterFixture.phraseStart("jump")
        for id in jumpIDs {
            let entry = try #require(schedule.first { $0.cueID == id })
            #expect(entry.alignment == .phrase)
            #expect(entry.onset == phraseStart)
        }
        let thrust = try #require(schedule.first { $0.cueID == "thrust-up" })
        #expect(thrust.alignment == .word)
        #expect(abs(thrust.onset - (RoadsterFixture.phraseStart("thrust") + RoadsterFixture.upwardMark.start)) < 1e-9)

        player.clock.seek(to: phraseStart + 0.05)
        let early = try player.frame()
        #expect(early.mark("car") != nil)
        #expect(early.admitted.contains { $0.cueID == "jump-climbs" })

        let past = ExplanationAlignmentMark(wordIndex: RoadsterFixture.tokenIndex(RoadsterFixture.thrustSpeech, "upward"),
                                            start: 0.2, end: 9)
        let rejected = PlaybackClockLiveAlignment.apply(
            fixture: RoadsterFixture.alignment, live: ["thrust-speech": [past]],
            events: RoadsterFixture.buildEvents, phrases: RoadsterFixture.phrases)
        #expect(rejected.report.phraseFallbackChunks == ["thrust-speech"])
        #expect(rejected.alignment["thrust-speech"]?.isEmpty == true)
        #expect(rejected.alignment["jump-speech"] == RoadsterFixture.alignment["jump-speech"])

        let unknown = PlaybackClockLiveAlignment.apply(
            fixture: RoadsterFixture.alignment,
            live: ["no-such": [climbs]],
            events: RoadsterFixture.buildEvents, phrases: RoadsterFixture.phrases)
        #expect(unknown.report.replacedChunks.isEmpty)
        #expect(unknown.report.phraseFallbackChunks.isEmpty)
        #expect(unknown.alignment["jump-speech"] == RoadsterFixture.alignment["jump-speech"])
    }

    @Test func pauseAndBufferingHoldAnAlignedPlayhead() {
        var clock = FixturePlaybackClock()
        clock.seek(to: 1)
        clock.align(to: PlaybackClockObservation(mediaPosition: .nan), origin: 0)
        clock.align(to: PlaybackClockObservation(mediaPosition: 1), origin: -1)
        clock.align(to: PlaybackClockObservation(mediaPosition: -0.1), origin: 0)
        #expect(clock.sample.presentationTime == 1)
        #expect(clock.sample.rate == 1)

        clock.align(to: PlaybackClockObservation(mediaPosition: 1.5, rate: 8), origin: 2)
        #expect(clock.sample.presentationTime == 3.5)
        #expect(clock.sample.rate == 1)
        clock.align(to: PlaybackClockObservation(mediaPosition: 1.5, paused: true), origin: 2)
        #expect(clock.sample.paused)
        #expect(clock.sample.presentationTime == 3.5)
        clock.align(to: PlaybackClockObservation(mediaPosition: 9, paused: true), origin: 2)
        clock.advance(by: 4)
        clock.seek(to: 20)
        #expect(clock.sample.presentationTime == 3.5)

        clock.align(to: PlaybackClockObservation(mediaPosition: 2, rate: 2), origin: 2)
        #expect(clock.sample.presentationTime == 4)
        #expect(!clock.sample.paused)
        #expect(clock.sample.rate == 2)
        clock.advance(by: 0.5)
        #expect(clock.sample.presentationTime == 5)

        clock.align(to: PlaybackClockObservation(mediaPosition: 1.25, buffering: true), origin: 0)
        #expect(clock.sample.buffering)
        #expect(clock.sample.presentationTime == 1.25)
        clock.align(to: PlaybackClockObservation(mediaPosition: 8, buffering: true), origin: 0)
        clock.advance(by: 3)
        #expect(clock.sample.presentationTime == 1.25)
        let held = clock.sample
        #expect(PlaybackClockLiveAlignment.onsetError(onset: 1, sample: held) == nil)
        var playing = held
        playing.buffering = false
        #expect(PlaybackClockLiveAlignment.onsetError(onset: 1, sample: playing) == 0.25)
        #expect(PlaybackClockLiveAlignment.onsetError(onset: 4, sample: playing) == nil)
    }

    @Test func systemSpeechMarkersKeepTheUtteranceWordIndex() throws {
        let speech = RoadsterFixture.thrustSpeech
        let duration = try #require(RoadsterFixture.phrases.first { $0.beatID == "thrust" }?.duration)
        let fact = wordFact(speech, "upward", time: 0.55)
        let dense = SystemSpeechMarkerAlignment.wordMarks(text: speech, markers: [fact], duration: duration)
        let playback = PlaybackClockLiveAlignment.marks(text: speech, markers: [fact], duration: duration)
        #expect(dense.first?.wordIndex == 0)
        let word = RoadsterFixture.tokenIndex(speech, "upward")
        #expect(word == 5)
        #expect(playback.first?.wordIndex == word)
        #expect(playback.first?.start == 0.55)

        var player = RoadsterPlayer()
        player.liveMarks = ["thrust-speech": playback]
        let entry = try #require(try player.schedule().first { $0.cueID == "thrust-up" })
        #expect(entry.alignment == .word)
        #expect(abs(entry.onset - (RoadsterFixture.phraseStart("thrust") + 0.55)) < 1e-9)
        #expect(player.liveAlignment().providerCalled == false)
        #expect(player.liveAlignment().replacedChunks == ["thrust-speech"])

        var held = RoadsterPlayer(staticFallback: true)
        held.liveMarks = ["thrust-speech": playback]
        let atZero = try held.frame()
        #expect(atZero.admitted.allSatisfy { $0.alignment == .staticFallback && $0.onset == 0 })
    }

    private func wordFact(_ speech: String, _ word: String, time: Double) -> SystemSpeechMarkerFact {
        let units = Array(speech.utf16)
        let needle = Array(word.utf16)
        var index = 0
        while index + needle.count <= units.count {
            if Array(units[index..<(index + needle.count)]) == needle {
                let beforeBlank = index == 0 || units[index - 1] == 32
                let after = index + needle.count
                let afterBlank = after == units.count || units[after] == 32
                if beforeBlank && afterBlank {
                    return SystemSpeechMarkerFact(kind: .word, utf16Location: index,
                                                  utf16Length: needle.count, time: time)
                }
            }
            index += 1
        }
        preconditionFailure("missing \(word)")
    }
}

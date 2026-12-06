import Foundation
import Testing
@testable import ZeusCore

@Suite struct OverlaySpeechClockTests {
    @Test func providerBoundariesRevealMarksWithTheSpokenPhrase() throws {
        let phrases = [
            OverlayPhrase(id: "rest", duration: 1.2),
            OverlayPhrase(id: "lift", duration: 1.6),
        ]
        let marks = [
            OverlayMark(id: "fulcrum", phraseID: "rest", sentenceIndex: 0),
            OverlayMark(id: "load-card", phraseID: "lift", sentenceIndex: 1),
        ]
        var clock = try #require(OverlaySpeechClock(phrases: phrases, marks: marks, generation: 3))
        #expect(clock.wallScheduleMayContinue)
        #expect(clock.presentationTime == 0)
        let early = clock.apply(ProviderSpeechBoundary(generation: 3, kind: .phrase, phraseID: "lift", time: 0, wordIndex: nil))
        #expect(!early.accepted)
        #expect(clock.presentationTime == 0)
        #expect(clock.visibleMarkIDs().isEmpty)
        let rest = clock.apply(ProviderSpeechBoundary(generation: 3, kind: .phrase, phraseID: "rest", time: 0.2, wordIndex: nil))
        #expect(rest.accepted)
        #expect(rest.audiblePhraseID == "rest")
        #expect(rest.audibleWordIndex == nil)
        #expect(rest.presentationTime == 0.2)
        #expect(rest.revealedMarkIDs == ["fulcrum"])
        #expect(rest.revealedSentenceIndexes == [0])
        #expect(!clock.wallScheduleMayContinue)
        #expect(!rest.visibleMarkIDs.contains("load-card"))
        let lift = clock.apply(ProviderSpeechBoundary(generation: 3, kind: .phrase, phraseID: "lift", time: 1.4, wordIndex: nil))
        #expect(lift.accepted)
        #expect(lift.audiblePhraseID == "lift")
        #expect(lift.presentationTime == 1.4)
        #expect(lift.revealedMarkIDs == ["load-card"])
        #expect(lift.revealedSentenceIndexes == [1])
        #expect(!lift.revealedMarkIDs.contains("fulcrum"))
        let again = clock.apply(ProviderSpeechBoundary(generation: 3, kind: .phrase, phraseID: "lift", time: 1.4, wordIndex: nil))
        #expect(!again.accepted)
        #expect(clock.presentationTime == 1.4)
    }

    @Test func draftCueTimesDoNotMoveTheOverlayClock() throws {
        let turn = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how a lever lifts a load"))
        #expect(turn.phrases.map(\.id) == ["subject", "relation", "question"])
        #expect(!turn.phrases.contains { $0.text.localizedCaseInsensitiveContains("roadster") })
        let drafts = turn.events.compactMap { $0.cue?.atMs }
        #expect(drafts.contains(500))
        #expect(drafts.contains(1000))
        var clock = try #require(OverlaySpeechClock(
            phrases: [
                OverlayPhrase(id: "subject", duration: 1.5),
                OverlayPhrase(id: "relation", duration: 1.5),
                OverlayPhrase(id: "question", duration: 1.5),
            ],
            marks: turn.overlayMarks(),
            generation: 4))
        let subject = clock.apply(ProviderSpeechBoundary(generation: 4, kind: .phrase, phraseID: "subject", time: 0, wordIndex: nil))
        #expect(subject.accepted)
        #expect(subject.revealedSentenceIndexes == [0])
        #expect(subject.presentationTime == 0)
        let drafted = clock.apply(ProviderSpeechBoundary(generation: 4, kind: .phrase, phraseID: "relation", time: 0.5, wordIndex: nil))
        #expect(!drafted.accepted)
        #expect(clock.presentationTime == 0)
        #expect(clock.visibleMarkIDs().allSatisfy { id in
            turn.overlayMarks().first { $0.id == id }?.sentenceIndex == 0
        })
        let relation = clock.apply(ProviderSpeechBoundary(generation: 4, kind: .phrase, phraseID: "relation", time: 1.5, wordIndex: nil))
        #expect(relation.accepted)
        #expect(relation.audiblePhraseID == "relation")
        #expect(relation.revealedSentenceIndexes == [1])
        #expect(relation.presentationTime == 1.5)
    }

    @Test func aWordBoundaryDrawsWithThatWord() throws {
        var clock = try #require(leverClock(generation: 5))
        let phrase = clock.apply(ProviderSpeechBoundary(generation: 5, kind: .phrase, phraseID: "lift", time: 1, wordIndex: nil))
        #expect(phrase.accepted)
        #expect(phrase.audiblePhraseID == "lift")
        #expect(phrase.audibleWordIndex == nil)
        #expect(!phrase.visibleMarkIDs.contains("load-arrow"))
        let word = clock.apply(ProviderSpeechBoundary(generation: 5, kind: .word, phraseID: "lift", time: 1.45, wordIndex: 3))
        #expect(word.accepted)
        #expect(word.audiblePhraseID == "lift")
        #expect(word.audibleWordIndex == 3)
        #expect(word.revealedMarkIDs == ["load-arrow"])
        #expect(word.revealedSentenceIndexes == [1])
        #expect(word.presentationTime == 1.45)
        #expect(!word.visibleMarkIDs.contains("missing-word"))
        let repeatWord = clock.apply(ProviderSpeechBoundary(generation: 5, kind: .word, phraseID: "lift", time: 1.45, wordIndex: 3))
        #expect(!repeatWord.accepted)
        #expect(clock.presentationTime == 1.45)
    }

    @Test func aWordPastThePhraseOrAMissingWordDoesNotDraw() throws {
        var clock = try #require(leverClock(generation: 6))
        let beforePhrase = clock.apply(ProviderSpeechBoundary(generation: 6, kind: .word, phraseID: "lift", time: 0.2, wordIndex: 3))
        #expect(!beforePhrase.accepted)
        #expect(clock.presentationTime == 0)
        #expect(clock.visibleMarkIDs().isEmpty)
        #expect(clock.apply(ProviderSpeechBoundary(generation: 6, kind: .phrase, phraseID: "lift", time: 1, wordIndex: nil)).accepted)
        let word = clock.apply(ProviderSpeechBoundary(generation: 6, kind: .word, phraseID: "lift", time: 1.4, wordIndex: 3))
        #expect(word.accepted)
        #expect(word.revealedMarkIDs == ["load-arrow"])
        #expect(!word.visibleMarkIDs.contains("missing-word"))
        let lateMissing = clock.apply(ProviderSpeechBoundary(generation: 6, kind: .word, phraseID: "lift", time: 1.3, wordIndex: 2))
        #expect(!lateMissing.accepted)
        #expect(!clock.visibleMarkIDs().contains("missing-word"))
        let atEnd = clock.apply(ProviderSpeechBoundary(generation: 6, kind: .word, phraseID: "lift", time: 3, wordIndex: 4))
        #expect(!atEnd.accepted)
        #expect(clock.presentationTime == 1.4)
        let earlyNext = clock.apply(ProviderSpeechBoundary(generation: 6, kind: .phrase, phraseID: "next", time: 2.5, wordIndex: nil))
        #expect(!earlyNext.accepted)
        #expect(!clock.visibleMarkIDs().contains("next-card"))
        let backwards = clock.apply(ProviderSpeechBoundary(generation: 6, kind: .word, phraseID: "lift", time: 1.1, wordIndex: 4))
        #expect(!backwards.accepted)
        #expect(clock.presentationTime == 1.4)
        let untimed = clock.apply(ProviderSpeechBoundary(generation: 6, kind: .word, phraseID: "lift", time: .nan, wordIndex: 4))
        #expect(!untimed.accepted)
        #expect(clock.presentationTime == 1.4)
    }

    @Test func pauseBufferingCancelAndAStaleGenerationHoldTheClock() throws {
        var clock = try #require(leverClock(generation: 9))
        #expect(clock.apply(ProviderSpeechBoundary(generation: 9, kind: .phrase, phraseID: "lift", time: 1, wordIndex: nil)).accepted)
        let shown = clock.visibleMarkIDs()
        clock.pause()
        let held = clock.apply(ProviderSpeechBoundary(generation: 9, kind: .word, phraseID: "lift", time: 1.4, wordIndex: 3))
        #expect(!held.accepted)
        #expect(clock.presentationTime == 1)
        #expect(clock.visibleMarkIDs() == shown)
        clock.resume()
        clock.setBuffering(true)
        #expect(!clock.apply(ProviderSpeechBoundary(generation: 9, kind: .word, phraseID: "lift", time: 1.4, wordIndex: 3)).accepted)
        clock.setBuffering(false)
        let stale = clock.apply(ProviderSpeechBoundary(generation: 2, kind: .word, phraseID: "lift", time: 1.4, wordIndex: 3))
        #expect(!stale.accepted)
        #expect(clock.presentationTime == 1)
        clock.setRate(2)
        #expect(clock.rate == 2)
        #expect(clock.presentationTime == 1)
        clock.setRate(.infinity)
        #expect(clock.rate == 2)
        #expect(clock.visibleMarkIDs() == shown)
        clock.cancel()
        #expect(!clock.apply(ProviderSpeechBoundary(generation: 9, kind: .word, phraseID: "lift", time: 1.4, wordIndex: 3)).accepted)
        #expect(clock.presentationTime == 1)
        #expect(!clock.visibleMarkIDs().contains("load-arrow"))
        #expect(OverlaySpeechClock(phrases: [], marks: [], generation: 1) == nil)
        #expect(OverlaySpeechClock(phrases: [OverlayPhrase(id: "lift", duration: 0)], marks: [], generation: 1) == nil)
    }

    private func leverClock(generation: Int) -> OverlaySpeechClock? {
        OverlaySpeechClock(
            phrases: [OverlayPhrase(id: "lift", duration: 2), OverlayPhrase(id: "next", duration: 1)],
            marks: [
                OverlayMark(id: "missing-word", phraseID: "lift", wordIndex: 2, sentenceIndex: 0),
                OverlayMark(id: "load-arrow", phraseID: "lift", wordIndex: 3, sentenceIndex: 1),
                OverlayMark(id: "next-card", phraseID: "next", sentenceIndex: 2),
            ],
            generation: generation)
    }
}

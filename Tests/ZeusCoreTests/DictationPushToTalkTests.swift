import Foundation
import Testing
@testable import ZeusCore

/// One dictation / push-to-talk path. Hold-to-speak and talk share the Murmur Command-hold cue.
private struct HoldRun {
    var state = DictationPushToTalk.State()
    var cues: [DictationPushToTalk.Cue] = []
    var holds: [Bool] = []
    var volumeHUD: [Bool] = []

    mutating func send(_ step: DictationPushToTalk.Step, lane: DictationPushToTalk.Lane, flowListening: Bool = false, reduceMotion: Bool = false) {
        let (next, outcome) = DictationPushToTalk.reduce(
            state, step, lane: lane, flowListening: flowListening, reduceMotion: reduceMotion)
        state = next
        cues += outcome.cues
        if let held = outcome.publishHold { holds.append(held) }
        volumeHUD.append(outcome.volumeHUD)
    }
}

@Suite("Dictation push-to-talk")
struct DictationPushToTalkTests {
    @Test func aCommandHoldPublishesTheMarkAndPlaysTheClassicCueTogether() {
        var run = HoldRun()
        run.send(.press, lane: .dictation(.holdToSpeak))
        #expect(run.cues == [.classic(.start)])
        #expect(run.holds == [true])
        #expect(run.volumeHUD == [false])
        #expect(run.state.phase == .holding)
        run.send(.press, lane: .dictation(.holdToSpeak))
        #expect(run.cues == [.classic(.start)])
        #expect(run.holds == [true])
        #expect(run.volumeHUD == [false, false])
        run.send(.release, lane: .dictation(.holdToSpeak))
        #expect(run.cues == [.classic(.start), .classic(.end)])
        #expect(run.holds == [true, false])
        #expect(run.volumeHUD == [false, false, true])
        #expect(run.state.phase == .idle)
        #expect(!DictationPushToTalk.allowsVolumeHUD(holdPublished: true))
        #expect(DictationPushToTalk.allowsVolumeHUD(holdPublished: false))
    }

    @Test func aRefusedHoldClosesTheClassicCueAndClearsTheMark() {
        var run = HoldRun()
        run.send(.press, lane: .dictation(.holdToSpeak))
        run.send(.beginRefused, lane: .dictation(.holdToSpeak))
        #expect(run.cues == [.classic(.start), .classic(.end)])
        #expect(run.holds == [true, false])
        #expect(run.state.phase == .idle)
        run.send(.beginRefused, lane: .dictation(.holdToSpeak))
        #expect(run.cues == [.classic(.start), .classic(.end)])
    }

    @Test func aCancelClosesTheHoldWithTheClassicEndCue() {
        var run = HoldRun()
        run.send(.press, lane: .dictation(.holdToSpeak))
        run.send(.cancel, lane: .dictation(.holdToSpeak))
        #expect(run.cues == [.classic(.start), .classic(.end)])
        #expect(run.holds == [true, false])
        #expect(run.state.phase == .idle)
        run.send(.cancel, lane: .dictation(.holdToSpeak))
        #expect(run.cues.count == 2)
    }

    @Test func pressToToggleKeepsThePageCueAndLeavesTheVolumeHUD() {
        var run = HoldRun()
        run.send(.press, lane: .dictation(.pressToToggle))
        run.send(.release, lane: .dictation(.pressToToggle))
        #expect(run.cues == [.page(.start)])
        #expect(run.holds.isEmpty)
        #expect(run.volumeHUD == [true, true])
        run.send(.press, lane: .dictation(.pressToToggle), flowListening: true)
        #expect(run.cues == [.page(.start), .page(.stop)])
        #expect(run.state.phase == .idle)
        var cancelled = HoldRun()
        cancelled.send(.press, lane: .dictation(.pressToToggle))
        cancelled.send(.cancel, lane: .dictation(.pressToToggle))
        #expect(cancelled.cues == [.page(.start), .page(.cancel)])
        #expect(cancelled.holds.isEmpty)
        #expect(DictationPushToTalk.allowsVolumeHUD(holdPublished: false))
    }

    @Test func talkAndDictationHoldShareTheMurmurCommandCue() {
        var talk = HoldRun()
        talk.send(.press, lane: .talk, reduceMotion: true)
        talk.send(.release, lane: .talk, reduceMotion: false)
        var dictate = HoldRun()
        dictate.send(.press, lane: .dictation(.holdToSpeak), reduceMotion: false)
        dictate.send(.release, lane: .dictation(.holdToSpeak), reduceMotion: true)
        #expect(talk.cues == dictate.cues)
        #expect(talk.cues == [.classic(.start), .classic(.end)])
        #expect(talk.holds == [true, false])
        #expect(talk.holds == dictate.holds)
        #expect(DictationPushToTalk.usesClassicFiles(.talk))
        #expect(DictationPushToTalk.usesClassicFiles(.dictation(.holdToSpeak)))
        #expect(!DictationPushToTalk.usesClassicFiles(.dictation(.pressToToggle)))
    }

    @Test func aHoldThatIsAlreadyListeningDoesNotStartAgain() {
        var run = HoldRun()
        run.send(.press, lane: .dictation(.holdToSpeak), flowListening: true)
        #expect(run.cues.isEmpty)
        #expect(run.holds.isEmpty)
        #expect(run.state.phase == .idle)
    }

    @Test func theNotchMarkFollowsTheDictationHoldInTheSameStep() {
        let armed = DictationPushToTalk.notchMarks(
            talkHeld: false, talkListening: false, talkLevel: 0.4,
            dictationHold: true, dictationListening: false, dictationLevel: 0.9)
        #expect(armed == DictationPushToTalk.Marks(held: true, listening: false, level: 0))
        let live = DictationPushToTalk.notchMarks(
            talkHeld: true, talkListening: true, talkLevel: 0.2,
            dictationHold: true, dictationListening: true, dictationLevel: 1.4)
        #expect(live == DictationPushToTalk.Marks(held: true, listening: true, level: 1))
        let quiet = DictationPushToTalk.notchMarks(
            talkHeld: false, talkListening: false, talkLevel: .nan,
            dictationHold: false, dictationListening: false, dictationLevel: 1)
        #expect(quiet == DictationPushToTalk.Marks(held: false, listening: false, level: 0))
        let talk = DictationPushToTalk.notchMarks(
            talkHeld: true, talkListening: true, talkLevel: .infinity,
            dictationHold: false, dictationListening: false, dictationLevel: 0)
        #expect(talk.held)
        #expect(talk.listening)
        #expect(talk.level == 0)
    }
}

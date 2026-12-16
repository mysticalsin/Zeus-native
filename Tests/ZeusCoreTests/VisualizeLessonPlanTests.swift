import Foundation
import Testing
@testable import ZeusCore

@Suite("Visualize lesson plan: beat and voice sync state machine")
struct VisualizeLessonPlanTests {

    /// A plan that has started without an intro, with the stage ready and `beats` beats known.
    private func readyPlan(beats: Int, beatStreamEnded: Bool = false) -> (VisualizeLessonPlan, [VisualizeLessonCommand]) {
        var plan = VisualizeLessonPlan()
        _ = plan.handle(.beatsAppended(count: beats))
        if beatStreamEnded { _ = plan.handle(.beatStreamEnded) }
        _ = plan.handle(.start(introText: nil))
        let commands = plan.handle(.stageReady)
        return (plan, commands)
    }

    @Test func sceneLeadIsOneHundredTwentyMilliseconds() {
        #expect(VisualizeLessonPlan.sceneLeadSeconds == 0.12)
    }

    @Test func seekBeatPrecedesSpeakAndPrefetchOfNextBeatRidesAlong() {
        let (_, commands) = readyPlan(beats: 3)
        #expect(commands == [.seekBeat(0), .prefetch(1), .speak(beat: 0, token: 1)])
    }

    @Test func staleSpeechTokenIsIgnored() {
        var (plan, _) = readyPlan(beats: 3)
        #expect(plan.handle(.beatSpeechFinished(token: 99)).isEmpty)
        #expect(plan.handle(.beatSpeechFinished(token: 1)) == [.seekBeat(1), .prefetch(2), .speak(beat: 1, token: 2)])
        // The first line's token is stale now.
        #expect(plan.handle(.beatSpeechFinished(token: 1)).isEmpty)
    }

    @Test func beatsHeldBeforeStageReadyAreReleasedOnStageReady() {
        var plan = VisualizeLessonPlan()
        #expect(plan.handle(.beatsAppended(count: 2)).isEmpty)
        #expect(plan.handle(.start(introText: nil)).isEmpty)
        #expect(plan.handle(.stageReady) == [.seekBeat(0), .prefetch(1), .speak(beat: 0, token: 1)])
    }

    @Test func introSpeaksImmediatelyAndFirstBeatWaitsForItToFinish() {
        var plan = VisualizeLessonPlan()
        #expect(plan.handle(.start(introText: "Let's look at how a bicycle works.")) == [
            .speakIntro(text: "Let's look at how a bicycle works.", token: 1),
        ])
        #expect(plan.handle(.beatsAppended(count: 2)).isEmpty)
        // Stage ready during the intro only prefetches beat 0.
        #expect(plan.handle(.stageReady) == [.prefetch(0)])
        #expect(plan.handle(.beatSpeechFinished(token: 1)) == [.seekBeat(0), .prefetch(1), .speak(beat: 0, token: 2)])
    }

    @Test func introSentenceUsesTheTopic() {
        #expect(VisualizeLessonPlan.introSentence(forTopic: "a jet engine") == "Let's look at how a jet engine works.")
        #expect(VisualizeLessonPlan.introSentence(forTopic: "How a fridge works") == "Let's look at how a fridge works.")
        #expect(VisualizeLessonPlan.introSentence(forTopic: "   ") == nil)
    }

    @Test func lateBeatPlaysOnArrival() {
        var (plan, _) = readyPlan(beats: 1)
        // Beat 0 ends and the model has not sent beat 1 yet: stop and wait, do not finish.
        #expect(plan.handle(.beatSpeechFinished(token: 1)) == [.stopSpeech])
        #expect(plan.handle(.beatsAppended(count: 1)) == [.seekBeat(1), .speak(beat: 1, token: 2)])
    }

    @Test func nextBeatArrivingWhileSpeakingIsPrefetchedOnce() {
        var (plan, _) = readyPlan(beats: 1)
        #expect(plan.handle(.beatsAppended(count: 1)) == [.prefetch(1)])
        // A beat further ahead is not worth downloading yet.
        #expect(plan.handle(.beatsAppended(count: 1)).isEmpty)
    }

    @Test func finishesOnlyAfterStreamEndedAndLastBeatSpoken() {
        var (plan, _) = readyPlan(beats: 2)
        _ = plan.handle(.beatSpeechFinished(token: 1)) // now speaking beat 1, token 2
        // Last beat finishes but the stream has not ended: wait, no `finished`.
        #expect(plan.handle(.beatSpeechFinished(token: 2)) == [.stopSpeech])
        #expect(plan.handle(.beatStreamEnded) == [.finished])
    }

    @Test func finishesImmediatelyWhenStreamAlreadyEndedBeforeLastBeatSpeech() {
        var (plan, _) = readyPlan(beats: 1, beatStreamEnded: true)
        #expect(plan.handle(.beatSpeechFinished(token: 1)) == [.finished])
    }

    @Test func streamEndingWhileLastBeatSpeaksDoesNotFinishEarly() {
        var (plan, _) = readyPlan(beats: 1)
        #expect(plan.handle(.beatStreamEnded).isEmpty)
        #expect(plan.handle(.beatSpeechFinished(token: 1)) == [.finished])
    }

    @Test func pauseStopsSpeechAndResumeReplaysTheCurrentBeat() {
        var (plan, _) = readyPlan(beats: 3)
        _ = plan.handle(.beatSpeechFinished(token: 1)) // speaking beat 1, token 2
        #expect(plan.handle(.userPaused) == [.stopSpeech, .pauseStage])
        // The line that was playing when the user paused finishes late: ignored.
        #expect(plan.handle(.beatSpeechFinished(token: 2)).isEmpty)
        #expect(plan.handle(.userResumed) == [.seekBeat(1), .prefetch(2), .speak(beat: 1, token: 3)])
    }

    @Test func pauseDuringIntroResumesAtBeatZero() {
        var plan = VisualizeLessonPlan()
        _ = plan.handle(.start(introText: "Intro."))
        _ = plan.handle(.beatsAppended(count: 1))
        _ = plan.handle(.stageReady)
        #expect(plan.handle(.userPaused) == [.stopSpeech, .pauseStage])
        #expect(plan.handle(.userResumed) == [.seekBeat(0), .speak(beat: 0, token: 2)])
    }

    @Test func resumeWhenNotPausedDoesNothing() {
        var (plan, _) = readyPlan(beats: 2)
        #expect(plan.handle(.userResumed).isEmpty)
    }

    @Test func selectingABeatStopsSpeechAndJumpsThere() {
        var (plan, _) = readyPlan(beats: 4)
        #expect(plan.handle(.userSelectedBeat(2)) == [.stopSpeech, .seekBeat(2), .prefetch(3), .speak(beat: 2, token: 2)])
        #expect(plan.handle(.userSelectedBeat(9)).isEmpty)
        #expect(plan.handle(.userSelectedBeat(-1)).isEmpty)
    }

    @Test func resumingAFinishedLessonDoesNotReplayIt() {
        var (plan, _) = readyPlan(beats: 1, beatStreamEnded: true)
        _ = plan.handle(.beatSpeechFinished(token: 1))
        #expect(plan.handle(.userResumed).isEmpty)
    }

    @Test func replayAfterFinishingIsSelectingBeatZero() {
        var (plan, _) = readyPlan(beats: 1, beatStreamEnded: true)
        _ = plan.handle(.beatSpeechFinished(token: 1))
        #expect(plan.handle(.userSelectedBeat(0)) == [.stopSpeech, .seekBeat(0), .speak(beat: 0, token: 2)])
    }

    @Test func pausingAFinishedLessonPausesTheStageAndResumeReturnsToTheSilentLoop() {
        var (plan, _) = readyPlan(beats: 1, beatStreamEnded: true)
        _ = plan.handle(.beatSpeechFinished(token: 1))
        #expect(plan.handle(.userPaused) == [.pauseStage])
        #expect(plan.handle(.userPaused).isEmpty)
        #expect(plan.handle(.userResumed).isEmpty)
        // Back in the finished state: a pause works again.
        #expect(plan.handle(.userPaused) == [.pauseStage])
    }

    @Test func aFailedStageStaysFailed() {
        var plan = VisualizeLessonPlan()
        _ = plan.handle(.beatsAppended(count: 2))
        _ = plan.handle(.start(introText: nil))
        _ = plan.handle(.stageReady)
        #expect(plan.handle(.stageFailed) == [.stopSpeech, .finished])
        #expect(plan.handle(.stageFailed).isEmpty)
        #expect(plan.handle(.userResumed).isEmpty)
        #expect(plan.handle(.userSelectedBeat(0)).isEmpty)
        #expect(plan.handle(.beatsAppended(count: 1)).isEmpty)
        #expect(plan.handle(.stageReady).isEmpty)
        #expect(plan.handle(.lessonClosed) == [.stopSpeech])
    }

    @Test func selectingABeatBeforeTheLessonStartedDoesNothing() {
        var plan = VisualizeLessonPlan()
        _ = plan.handle(.beatsAppended(count: 3))
        _ = plan.handle(.stageReady)
        #expect(plan.handle(.userSelectedBeat(1)).isEmpty)
        #expect(plan.handle(.start(introText: nil)) == [.seekBeat(0), .prefetch(1), .speak(beat: 0, token: 1)])
    }

    @Test func selectingABeatWhilePausedOnlySeeksAndStaysPaused() {
        var (plan, _) = readyPlan(beats: 4)
        _ = plan.handle(.userPaused)
        #expect(plan.handle(.userSelectedBeat(2)) == [.seekBeat(2)])
        // The line that was playing is stale and nothing speaks while paused.
        #expect(plan.handle(.beatSpeechFinished(token: 1)).isEmpty)
        // Resume plays the beat that was selected.
        #expect(plan.handle(.userResumed) == [.seekBeat(2), .prefetch(3), .speak(beat: 2, token: 2)])
    }

    @Test func closedLessonIgnoresEverything() {
        var (plan, _) = readyPlan(beats: 3)
        #expect(plan.handle(.lessonClosed) == [.stopSpeech])
        #expect(plan.handle(.beatSpeechFinished(token: 1)).isEmpty)
        #expect(plan.handle(.beatsAppended(count: 2)).isEmpty)
        #expect(plan.handle(.userResumed).isEmpty)
    }

    @Test func stageFailureFinishesTheLesson() {
        var plan = VisualizeLessonPlan()
        _ = plan.handle(.start(introText: "Intro."))
        #expect(plan.handle(.stageFailed) == [.stopSpeech, .finished])
    }

    @Test func beatsAppendedAfterStreamEndedAreIgnored() {
        var (plan, _) = readyPlan(beats: 1, beatStreamEnded: true)
        #expect(plan.handle(.beatsAppended(count: 3)).isEmpty)
        #expect(plan.handle(.beatSpeechFinished(token: 1)) == [.finished])
    }
}

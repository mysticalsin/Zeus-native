import Testing
@testable import ZeusCore

@Suite struct SpeechCueSchedulerTests {
    private func spoken(_ seconds: Double = 30) -> SpeechCueSession {
        let session = SpeechCueSession()
        _ = session.speak(
            SpeechScript(id: "fixture", phrases: [SpeechPhrase(id: "line", text: "Hello.", anchor: nil)]),
            using: FixtureSpeechOutput(secondsPerPhrase: ["line": seconds])
        )
        return session
    }

    private func fire(_ session: SpeechCueSession, through end: Double, quantum: Double) -> [CueOnset] {
        var onsets: [CueOnset] = []
        var step = 0
        let quantumSteps = max(1, Int((quantum * 100).rounded()))
        let last = Int((end * 100).rounded())
        while step < last {
            step += quantumSteps
            let frame = session.advance(to: Double(step) / 100)
            onsets.append(contentsOf: frame.onsets)
        }
        return onsets
    }

    @Test func fakeClockCueErrorStaysInsideTheFiftyMillisecondBudget() {
        let session = spoken()
        for index in 1...40 {
            let time = Double(index * 3) / 100
            let receipt = session.scheduleCue(at: .media(time), id: "cue-\(index)", duration: 0.4)
            guard case .scheduled = receipt.status else {
                Issue.record("cue \(index) was not scheduled")
                return
            }
        }
        let onsets = fire(session, through: 1.3, quantum: 0.03)
        let errors = onsets.map(\.absoluteError)
        #expect(errors.count == 40)
        #expect(errors.allSatisfy { $0 <= 0.03 })
        #expect(CueTimingBudget.meetsFakeClockBudget(errors))
        let p95 = CueTimingBudget.percentile95(errors)
        #expect(p95 != nil && p95! <= CueTimingBudget.fakeClockAbsoluteErrorP95)
        #expect(!CueTimingBudget.meetsFakeClockBudget(Array(repeating: 0.051, count: 10)))
        #expect(CueTimingBudget.liveSpeechToCueTarget == 0.120)
    }

    @Test func firstVisibleMarkLandsWithinOneHundredMilliseconds() {
        let session = spoken()
        _ = session.scheduleCue(at: .media(1.0), id: "mark", duration: 0.4)
        var fired: CueOnset?
        var step = 0
        while step < 200, fired == nil {
            step += 1
            let frame = session.advance(to: Double(step) / 100)
            fired = frame.onsets.first { $0.id == "mark" }
        }
        let onset = fired
        #expect(onset != nil)
        #expect(onset!.absoluteError <= CueTimingBudget.firstVisibleMarkSlack)
        #expect(onset!.firedAt - 1.0 <= CueTimingBudget.firstVisibleMarkSlack)
        let drawn = session.advance(to: onset!.firedAt + CueTimingBudget.frameSeconds)
        let pose = drawn.poses.first { $0.id == "mark" }
        #expect(pose != nil && pose!.progress > 0)
    }

    @Test func phraseOnsetFiresWithinTwoHundredFiftyMilliseconds() {
        let session = SpeechCueSession()
        let synthesis = session.speak(SpeechCueFixtures.rampJumpNarration, using: FixtureSpeechOutput(secondsPerPhrase: SpeechCueFixtures.rampJumpDurations))
        let phrase = synthesis.phrase("ramp-jump")
        #expect(phrase != nil)
        let start = phrase!.start
        let receipt = session.scheduleCue(at: .phrase(id: "ramp-jump", edge: .start), id: "arc", duration: 0.4)
        guard case .scheduled(let mediaTime, let quality, _) = receipt.status else {
            Issue.record("ramp-jump cue was not scheduled")
            return
        }
        #expect(mediaTime == start)
        #expect(quality == .phrase)
        var step = 0
        var onset: CueOnset?
        let limit = Int((start * 100).rounded()) + 25
        while step < limit, onset == nil {
            step += 1
            onset = session.advance(to: Double(step) / 100).onsets.first { $0.id == "arc" }
        }
        #expect(onset != nil)
        #expect(onset!.firedAt - start <= CueTimingBudget.phraseOnsetSlack)
        #expect(onset!.firedAt - start <= CueTimingBudget.firstVisibleMarkSlack)
    }

    @Test func pauseFreezesPlayheadAndResumeContinues() {
        let session = spoken()
        _ = session.scheduleCue(at: .media(0.6), id: "later", duration: 0.4)
        _ = session.advance(to: 0.4)
        let paused = session.pause()
        #expect(paused.state == .paused)
        #expect(paused.playhead == 0.4)
        let ignored = session.advance(to: 0.9)
        #expect(ignored.playhead == 0.4)
        #expect(ignored.onsets.isEmpty)
        _ = session.resume()
        let frame = session.advance(to: 0.6)
        #expect(frame.playhead == 0.6)
        #expect(frame.onsets.contains { $0.id == "later" })
    }

    @Test func seekReplaysOrderedCuesWithoutStretchingTheTimeline() {
        let session = spoken()
        _ = session.scheduleCue(at: .media(0.2), id: "first", duration: 0.4)
        _ = session.scheduleCue(at: .media(0.5), id: "second", duration: 0.4)
        _ = session.advance(to: 0.7)
        let rewound = session.seek(to: 0.3)
        #expect(rewound.playhead == 0.3)
        #expect(rewound.poses.contains { $0.id == "first" })
        #expect(!rewound.poses.contains { $0.id == "second" })
        #expect(rewound.onsets.isEmpty)
        let again = session.advance(to: 0.5)
        #expect(again.onsets.contains { $0.id == "second" && $0.firedAt == 0.5 })
    }

    @Test func bufferingDoesNotAdvanceVisualsPastAudibleAudio() {
        let session = SpeechCueSession()
        _ = session.speak(
            SpeechScript(id: "gap", phrases: [SpeechPhrase(id: "line", text: "Wait.", anchor: nil)]),
            using: FixtureSpeechOutput(secondsPerPhrase: ["line": 0.25])
        )
        _ = session.scheduleCue(at: .media(0.5), id: "early", duration: 0.4)
        let blocked = session.advance(to: 1.0)
        #expect(blocked.state == .buffering)
        #expect(blocked.playhead == 0.25)
        #expect(blocked.onsets.isEmpty)
        session.clock.setAudibleThrough(1)
        let released = session.advance(to: 0.5)
        #expect(released.onsets.contains { $0.id == "early" })
        #expect(released.playhead == 0.5)
    }

    @Test func aDroppedFrameEvaluatesCurrentStateWithoutReplaying() {
        let session = spoken()
        _ = session.scheduleCue(at: .media(0.2), id: "stroke", duration: 0.4)
        let frame = session.advance(to: 0.6)
        #expect(frame.onsets.count == 1)
        #expect(frame.onsets[0].firedAt == 0.6)
        #expect(frame.onsets[0].disposition == .applied)
        #expect(abs(frame.onsets[0].absoluteError - 0.4) < 0.000_001)
        let stroke = frame.poses.first { $0.id == "stroke" }
        #expect(stroke != nil && stroke!.progress > 0.99)
        let quiet = session.tick()
        #expect(quiet.onsets.isEmpty)
    }

    @Test func aLateTransientPulseIsSkippedAndALateHoldApplies() {
        let session = spoken()
        _ = session.scheduleCue(at: .media(0.2), id: "flash", duration: 0.4, kind: .pulse)
        _ = session.scheduleCue(at: .media(0.2), id: "label", duration: 0.4, kind: .hold)
        let frame = session.advance(to: 0.7)
        let flash = frame.onsets.first { $0.id == "flash" }
        let label = frame.onsets.first { $0.id == "label" }
        #expect(flash?.disposition == .skippedObsolete)
        #expect(label?.disposition == .applied)
        #expect(!frame.poses.contains { $0.id == "flash" })
        #expect(frame.poses.contains { $0.id == "label" })
    }

    @Test func bargeInInvalidatesTheOldGenerationAndKeepsPersistentCues() {
        let session = spoken()
        _ = session.scheduleCue(at: .media(0.1), id: "ring", duration: 0.4, persistence: .persistent, kind: .hold)
        _ = session.scheduleCue(at: .media(0.1), id: "ink", duration: 0.4, kind: .reveal)
        _ = session.advance(to: 0.2)
        let old = session.generation
        let cut = session.bargeIn(policy: .stop)
        #expect(cut.invalidated == old)
        #expect(cut.generation != old)
        #expect(cut.preservedIDs == ["ring"])
        #expect(cut.stopsPlayback)
        #expect(cut.duckSupported == false)
        #expect(session.clock.sample.playhead == 0)
        let stale = session.ingest(playhead: 0.9, audibleThrough: 2, generation: old)
        #expect(stale.onsets.isEmpty)
        #expect(session.clock.sample.playhead == 0)
        session.clock.setAudibleThrough(2)
        _ = session.scheduleCue(at: .media(0.2), id: "next", duration: 0.4)
        let frame = session.advance(to: 0.2)
        #expect(frame.onsets.contains { $0.id == "next" })
        #expect(!frame.onsets.contains { $0.id == "ink" })
        #expect(frame.poses.contains { $0.id == "ring" })
        let ducked = session.bargeIn(policy: .duck)
        #expect(ducked.duckSupported)
        #expect(!ducked.stopsPlayback)
        #expect(ducked.preservedIDs == ["ring"])
        let decision = SpeechBargeInDecision.decide(.duck)
        #expect(decision.duckFraction == SpeechBargeInDecision.duckFraction)
        #expect(AudioQuiet.duckTarget(snapshotVolume: 1, snapshotMuted: false, fraction: SpeechBargeInDecision.duckFraction) == 0.35)
    }

    @Test func outputLatencyHoldsVisualsUntilTheSoundIsHeard() {
        let session = spoken()
        session.outputLatency = 0.08
        _ = session.scheduleCue(at: .media(0.05), id: "heard", duration: 0.4)
        let early = session.ingest(playhead: 0.10, audibleThrough: 5, generation: session.generation)
        #expect(early.onsets.isEmpty)
        #expect(abs(early.playhead - 0.02) < 0.000_001)
        let heard = session.ingest(playhead: 0.14, audibleThrough: 5, generation: session.generation)
        #expect(heard.onsets.contains { $0.id == "heard" })
    }

    @Test func deviceChangeRestartsTheTimelineWithoutDroppingPersistentCues() {
        let session = spoken()
        _ = session.scheduleCue(at: .media(0.2), id: "kept", duration: 0, persistence: .persistent, kind: .hold)
        _ = session.scheduleCue(at: .media(1.5), id: "later", duration: 0.4)
        _ = session.advance(to: 0.4)
        let frozen = session.noteDeviceChange()
        #expect(!frozen.timingAvailable)
        #expect(frozen.playhead == 0.4)
        #expect(frozen.poses.contains { $0.id == "kept" })
        let continued = session.ingest(playhead: 0.05, audibleThrough: 5, generation: session.generation)
        #expect(abs(continued.playhead - 0.45) < 0.000_001)
        #expect(continued.onsets.isEmpty)
        #expect(continued.poses.contains { $0.id == "kept" })
    }

    @Test func phraseSampleCountsResolveTheNextCue() {
        let session = spoken()
        #expect(session.openChunk(phraseID: "spoken-1", atFrame: 0, sampleRate: 24_000) == nil)
        let closed = session.openChunk(phraseID: "spoken-2", atFrame: 24_000, sampleRate: 24_000)
        #expect(closed?.phraseID == "spoken-1")
        #expect(closed?.sampleCount == 24_000)
        #expect(closed?.end == 1)
        let receipt = session.scheduleCue(at: .phrase(id: "spoken-1", edge: .end), id: "join", duration: 0.4)
        guard case .scheduled(let time, let quality, _) = receipt.status else {
            Issue.record("sample range did not resolve")
            return
        }
        #expect(time == 1)
        #expect(quality == .phrase)
    }

    @Test func echoFromTheSpeakerIsNotUserSpeech() {
        #expect(!SpeechEchoGate.acceptsUserSpeech(inputLevel: 0.2, outputLevel: 0.2, outputActive: true))
        #expect(SpeechEchoGate.acceptsUserSpeech(inputLevel: 0.4, outputLevel: 0.2, outputActive: true))
        #expect(SpeechEchoGate.acceptsUserSpeech(inputLevel: 0.2, outputLevel: 0, outputActive: false))
        #expect(!SpeechEchoGate.acceptsUserSpeech(inputLevel: .nan, outputLevel: 0.2, outputActive: true))
    }

    @Test func timingReportMarksAShortSamplePreliminary() {
        let session = spoken()
        for index in 1...40 {
            _ = session.scheduleCue(at: .media(Double(index * 3) / 100), id: "n-\(index)", duration: 0.4)
        }
        _ = fire(session, through: 1.3, quantum: 0.03)
        let report = session.timingReport
        #expect(!report.preliminary)
        #expect(report.meetsFakeClockBudget)
        #expect(report.p95 != nil && report.worst != nil && report.p50 != nil)
        let short = CueTimingReport(absoluteErrors: [0, 0.01, 0.02])
        #expect(short.preliminary)
        #expect(!short.meetsFakeClockBudget)
    }

    @Test func cancelDropsFutureCues() {
        let session = spoken()
        _ = session.scheduleCue(at: .media(0.4), id: "later", duration: 0.4)
        let frame = session.cancel()
        #expect(frame.state == .canceled)
        let after = session.advance(to: 0.5)
        #expect(after.playhead == 0)
        #expect(after.onsets.isEmpty)
    }

    @Test func fixtureScriptSpeaksPhraseMarksAndFiresCuesTogether() {
        let session = SpeechCueSession()
        let synthesis = session.speak(
            SpeechCueFixtures.rampJumpNarration,
            using: FixtureSpeechOutput(secondsPerPhrase: SpeechCueFixtures.rampJumpDurations)
        )
        #expect(synthesis.provider == SpeechCueRoute.fixture)
        #expect(synthesis.quality == .phrase)
        #expect(synthesis.phrases.count == 7)
        var expected = 0.0
        for phrase in synthesis.phrases {
            #expect(abs(phrase.start - expected) < 0.000_001)
            expected = phrase.end
        }
        let anchors = ["car-and-ground", "ramp", "ramp-jump", "hypothetical-hover", "downward-air", "upward-thrust", "distinction"]
        for anchor in anchors {
            let receipt = session.scheduleCue(at: .phrase(id: anchor, edge: .start), id: "cue-" + anchor, duration: 0.4)
            guard case .scheduled(let time, let quality, let duration) = receipt.status else {
                Issue.record("missing schedule for \(anchor)")
                return
            }
            #expect(time == synthesis.phrase(anchor)?.start)
            #expect(quality == .phrase)
            #expect(duration == 0.4)
        }
        var seen: [String] = []
        var step = 0
        let limit = Int((synthesis.duration * 100).rounded()) + 2
        while step < limit {
            step += 1
            let frame = session.advance(to: Double(step) / 100)
            for onset in frame.onsets {
                seen.append(onset.id)
                let anchor = String(onset.id.dropFirst(4))
                let start = synthesis.phrase(anchor)?.start ?? -1
                #expect(onset.absoluteError <= CueTimingBudget.fakeClockAbsoluteErrorP95)
                #expect(onset.firedAt - start <= CueTimingBudget.phraseOnsetSlack)
            }
        }
        #expect(seen == anchors.map { "cue-" + $0 })
        #expect(session.onsetErrors.count == anchors.count)
        #expect(session.onsetErrors.allSatisfy { $0 <= CueTimingBudget.fakeClockAbsoluteErrorP95 })
    }

    @Test func textLengthDoesNotInventAWordRate() {
        let provider = FixtureSpeechOutput(secondsPerPhrase: ["a": 0.5])
        let short = provider.synthesize(SpeechScript(id: "s", phrases: [SpeechPhrase(id: "a", text: "Hi.", anchor: nil)]))
        let long = provider.synthesize(SpeechScript(id: "s", phrases: [SpeechPhrase(id: "a", text: String(repeating: "word ", count: 40), anchor: nil)]))
        #expect(short.phrases[0].sampleCount == long.phrases[0].sampleCount)
        #expect(short.phrases[0].sampleCount == 12_000)
    }

    @Test func reducedMotionKeepsOrderWithoutTravel() {
        let session = spoken()
        session.reducedMotion = true
        _ = session.scheduleCue(at: .media(0.2), id: "now", duration: 0.4)
        _ = session.scheduleCue(at: .media(0.5), id: "next", duration: 0.4)
        let early = session.advance(to: 0.25)
        let now = early.poses.first { $0.id == "now" }
        #expect(now?.progress == 1)
        #expect(now?.opacity == 1)
        #expect(!early.poses.contains { $0.id == "next" })
        let moving = SpeechCueSession()
        _ = moving.speak(
            SpeechScript(id: "m", phrases: [SpeechPhrase(id: "line", text: "Hi.", anchor: nil)]),
            using: FixtureSpeechOutput(secondsPerPhrase: ["line": 5])
        )
        _ = moving.scheduleCue(at: .media(0.2), id: "now", duration: 0.4)
        let partial = moving.advance(to: 0.25)
        let pose = partial.poses.first { $0.id == "now" }
        #expect(pose != nil && pose!.progress > 0 && pose!.progress < 1)
    }

    @Test func easingStaysInsideZeroToOneWithoutOvershoot() {
        var previous = 0.0
        for step in 0...20 {
            let eased = SpeechCueMotion.ease(Double(step) / 20)
            #expect(eased >= previous)
            #expect(eased <= 1)
            previous = eased
        }
        #expect(SpeechCueMotion.clampedStroke(0.1) == 0.3)
        #expect(SpeechCueMotion.clampedStroke(0.9) == 0.5)
        #expect(SpeechCueMotion.clampedStroke(0.4) == 0.4)
    }

    @Test func strokeRevealDurationStaysInsideTheProposedRange() {
        let session = spoken()
        let short = session.scheduleCue(at: .media(0.2), id: "short", duration: 0.1)
        let long = session.scheduleCue(at: .media(0.2), id: "long", duration: 0.9)
        let fit = session.scheduleCue(at: .media(0.2), id: "fit", duration: 0.4)
        guard case .scheduled(_, _, let shortDuration) = short.status,
              case .scheduled(_, _, let longDuration) = long.status,
              case .scheduled(_, _, let fitDuration) = fit.status else {
            Issue.record("stroke cues were not scheduled")
            return
        }
        #expect(CueTimingBudget.strokeRevealSeconds.contains(shortDuration))
        #expect(CueTimingBudget.strokeRevealSeconds.contains(longDuration))
        #expect(fitDuration == 0.4)
    }

    @Test func missingAlignmentUsesALabeledStaticFallback() {
        let session = SpeechCueSession()
        let synthesis = session.speak(
            SpeechScript(id: "bare", phrases: [SpeechPhrase(id: "missing", text: "No clock.", anchor: "when the diagram appears")]),
            using: FixtureSpeechOutput(secondsPerPhrase: [:])
        )
        #expect(synthesis.quality == .staticFallback)
        let parked = session.scheduleCue(at: .phrase(id: "missing", edge: .start), id: "diagram", duration: 0.4)
        guard case .pending = parked.status else {
            Issue.record("unaligned cue should wait")
            return
        }
        let resolved = session.useStaticFallback()
        #expect(resolved.count == 1)
        guard case .scheduled(let time, let quality, _) = resolved[0].status else {
            Issue.record("fallback did not resolve")
            return
        }
        #expect(time == 0)
        #expect(quality == .staticFallback)
    }

    @Test func wordAlignmentWinsAndAGapFallsBackForTheWholePhrase() {
        let marks = [
            SpeechWordMark(wordIndex: 0, time: 0.20),
            SpeechWordMark(wordIndex: 1, time: 0.55),
        ]
        #expect(SpeechPhraseAudio.wordQuality(marks: marks, expectedCount: 2) == .word)
        #expect(SpeechPhraseAudio.wordQuality(marks: [marks[0]], expectedCount: 2) == .phrase)
        let session = SpeechCueSession()
        _ = session.speak(
            SpeechScript(id: "words", phrases: [SpeechPhrase(id: "line", text: "Ramp jump.", anchor: nil)]),
            using: FixtureSpeechOutput(secondsPerPhrase: ["line": 1], wordMarks: ["line": marks])
        )
        let first = session.scheduleCue(at: .word(phraseID: "line", wordIndex: 0), id: "w0", duration: 0.4)
        let second = session.scheduleCue(at: .word(phraseID: "line", wordIndex: 1), id: "w1", duration: 0.4)
        guard case .scheduled(let firstTime, let firstQuality, _) = first.status,
              case .scheduled(let secondTime, let secondQuality, _) = second.status else {
            Issue.record("word cues were not scheduled")
            return
        }
        #expect(firstTime == 0.20)
        #expect(secondTime == 0.55)
        #expect(firstQuality == .word)
        #expect(secondQuality == .word)
        let partial = SpeechCueSession()
        _ = partial.speak(
            SpeechScript(id: "partial", phrases: [SpeechPhrase(id: "line", text: "Ramp jump.", anchor: nil)]),
            using: FixtureSpeechOutput(secondsPerPhrase: ["line": 1], wordMarks: ["line": [marks[0]]])
        )
        _ = partial.scheduleCue(at: .word(phraseID: "line", wordIndex: 0), id: "kept", duration: 0.4)
        let gap = partial.scheduleCue(at: .word(phraseID: "line", wordIndex: 1), id: "gap", duration: 0.4)
        guard case .scheduled(let gapTime, let gapQuality, _) = gap.status else {
            Issue.record("gap cue was not scheduled")
            return
        }
        #expect(gapTime == 0)
        #expect(gapQuality == .phrase)
        let frame = partial.advance(to: 0.05)
        let kept = frame.onsets.first { $0.id == "kept" }
        #expect(kept?.quality == .phrase)
        #expect(kept?.scheduledAt == 0)
    }

    @Test func aBoundaryCallbackIsLabeledAndDoesNotUseWordsPerMinute() {
        let session = spoken(5)
        let boundary = PhraseBoundary(phraseID: "spoken-2", edge: .start, mediaTime: 1.25, quality: .boundaryCallback)
        _ = session.onPhraseBoundary(boundary)
        let receipt = session.scheduleCue(at: .phrase(id: "spoken-2", edge: .start), id: "follow", duration: 0.4)
        guard case .scheduled(let time, let quality, _) = receipt.status else {
            Issue.record("boundary cue was not scheduled")
            return
        }
        #expect(time == 1.25)
        #expect(quality == .boundaryCallback)
        let frame = session.advance(to: 1.25)
        #expect(frame.onsets.contains { $0.id == "follow" && $0.quality == .boundaryCallback })
    }

    @Test func aBoundaryWithoutAClockFillsFromTheNextPlayhead() {
        let session = spoken(5)
        _ = session.onPhraseBoundary(PhraseBoundary(phraseID: "spoken-1", edge: .start, mediaTime: nil, quality: .boundaryCallback))
        let parked = session.scheduleCue(at: .phrase(id: "spoken-1", edge: .start), id: "wait", duration: 0.4)
        guard case .pending = parked.status else {
            Issue.record("unmeasured boundary should stay pending")
            return
        }
        let frame = session.ingest(playhead: 0.4, audibleThrough: 5, generation: session.generation)
        #expect(frame.onsets.contains { $0.id == "wait" && $0.quality == .boundaryCallback && abs($0.scheduledAt - 0.4) < 0.000_001 })
    }

    @Test func rateChangeDoesNotMoveCueTimes() {
        let session = spoken()
        let receipt = session.scheduleCue(at: .media(0.8), id: "fixed", duration: 0.4)
        #expect(session.setRate(1.5))
        #expect(!session.setRate(4))
        guard case .scheduled(let time, _, _) = receipt.status else {
            Issue.record("cue missing")
            return
        }
        #expect(time == 0.8)
        #expect(session.clock.sample.rate == 1.5)
        let frame = session.advance(to: 0.8)
        #expect(frame.playhead == 0.8)
        #expect(frame.onsets.first?.scheduledAt == 0.8)
    }

    @Test func anOldGenerationCallbackCannotFireCues() {
        let session = spoken()
        _ = session.scheduleCue(at: .media(0.2), id: "old", duration: 0.4)
        let generation = session.generation
        _ = session.bargeIn()
        session.clock.setAudibleThrough(3)
        let frame = session.ingest(playhead: 1, audibleThrough: 3, generation: generation)
        #expect(frame.onsets.isEmpty)
        #expect(session.clock.sample.generation != generation)
    }

    @Test func speechDrawClockFollowsThePlayheadAndFreezesWithoutIt() {
        let playing = SpeechDrawClock.choose(playhead: 1.2, state: .playing, timingAvailable: true, speechEnabled: true, frozen: 0.4)
        #expect(playing.elapsed == 1.2)
        #expect(playing.quality == .phrase)
        #expect(!playing.frozen)
        #expect(!playing.usePhraseSchedule)
        let paused = SpeechDrawClock.choose(playhead: 2, state: .paused, timingAvailable: true, speechEnabled: true, frozen: 1.2)
        #expect(paused.frozen)
        #expect(paused.elapsed == 1.2)
        let silent = SpeechDrawClock.choose(playhead: 0, state: .waiting, timingAvailable: true, speechEnabled: false, frozen: 0)
        #expect(silent.usePhraseSchedule)
        #expect(silent.quality == .staticFallback)
        let unavailable = SpeechDrawClock.choose(playhead: 3, state: .playing, timingAvailable: false, speechEnabled: true, frozen: 1.2)
        #expect(unavailable.frozen)
        #expect(unavailable.elapsed == 1.2)
    }

    @Test func seekFrameStaysInsideRetainedAudio() {
        let inside = PlaybackSeek.frame(at: 0.5, sampleRate: 24_000, availableFrames: 24_000)
        #expect(inside.available)
        #expect(inside.frame == 12_000)
        let past = PlaybackSeek.frame(at: 2, sampleRate: 24_000, availableFrames: 24_000)
        #expect(!past.available)
        #expect(past.frame == 24_000)
        let bad = PlaybackSeek.frame(at: .nan, sampleRate: 24_000, availableFrames: 100)
        #expect(!bad.available)
    }

    @Test func bargeInClockAndEchoStayOnTheLiveListenPath() {
        #expect(!SpeechEchoGate.acceptsListen(outputActive: true, inputLevel: 0.2, outputLevel: 0.2))
        #expect(SpeechEchoGate.acceptsListen(outputActive: true, inputLevel: 0.5, outputLevel: 0.2))
        #expect(SpeechEchoGate.acceptsListen(outputActive: true, inputLevel: 0, outputLevel: 0))
        #expect(SpeechEchoGate.acceptsListen(outputActive: false, inputLevel: 0, outputLevel: 0.4))
        #expect(!SpeechEchoGate.acceptsCommitted(acceptedLive: false, rejectedEcho: false, outputActive: true, inputLevel: 0.2, outputLevel: 0.2))
        #expect(SpeechEchoGate.acceptsCommitted(acceptedLive: true, rejectedEcho: true, outputActive: true, inputLevel: 0.1, outputLevel: 0.4))
        #expect(!SpeechEchoGate.acceptsCommitted(acceptedLive: false, rejectedEcho: true, outputActive: false, inputLevel: 0.9, outputLevel: 0))
        #expect(SpeechEchoGate.acceptsCommitted(acceptedLive: false, rejectedEcho: false, outputActive: false, inputLevel: 0, outputLevel: 0))
        #expect(MediaClockGate.playhead(scheduledEpoch: 1, liveEpoch: 2, renderPlayhead: 3) == nil)
        #expect(MediaClockGate.playhead(scheduledEpoch: 4, liveEpoch: 4, renderPlayhead: 1.25) == 1.25)
        let ducked = MediaClockGate.playhead(scheduledEpoch: 4, liveEpoch: 4, renderPlayhead: 5.2, origin: 5, audibleSinceOrigin: 0.4)
        #expect(ducked != nil && abs((ducked ?? 0) - 0.2) < 0.000_001)
        #expect(MediaClockGate.playhead(scheduledEpoch: 4, liveEpoch: 4, renderPlayhead: 4.2, origin: 5, audibleSinceOrigin: 0.4) == nil)
        #expect(SpeechDuckRelease.stillDucked(newSchedule: true, drained: false) == false)
        #expect(SpeechDuckRelease.stillDucked(newSchedule: false, drained: true) == false)
        #expect(SpeechDuckRelease.stillDucked(newSchedule: false, drained: false))
    }

    @Test func anyExplainScriptUsesTheSamePhraseClock() {
        let tides = [
            ExplainLine(text: "The moon pulls the ocean.", cueID: "moon", anchor: "when the tide is named"),
            ExplainLine(text: "Water rises and falls.", cueID: "rise"),
            ExplainLine(text: "That is a tide, not a wave.", cueID: "tide"),
        ]
        let calendar = [
            ExplainLine(text: "Today has two meetings.", cueID: "meetings"),
            ExplainLine(text: "The next one is at noon.", cueID: "noon", anchor: "when noon is named"),
        ]
        let tidePlan = ExplainCueTimeline.make(lines: tides)
        let calendarPlan = ExplainCueTimeline.make(lines: calendar)
        #expect(tidePlan.script.phrases.map(\.id) == ["phrase-0", "phrase-1", "phrase-2"])
        #expect(tidePlan.phraseID(anchor: "when the tide is named") == "phrase-0")
        #expect(tidePlan.phraseID(anchor: "when noon is named") == nil)
        #expect(calendarPlan.phraseID(anchor: "when noon is named") == "phrase-1")
        #expect(!tidePlan.script.phrases.contains { $0.text.localizedCaseInsensitiveContains("ramp") })

        let session = SpeechCueSession()
        let tideSpeech = session.armExplain(tides, seconds: [0.40, 0.50, 0.60])
        #expect(tideSpeech?.phrases.count == 3)
        var seen: [String] = []
        var step = 0
        while step < 200 {
            step += 1
            seen.append(contentsOf: session.advance(to: Double(step) / 100).onsets.map(\.id))
        }
        #expect(seen == ["moon", "rise", "tide"])

        let next = session.armExplain(calendar, seconds: [0.30, 0.40])
        #expect(next?.scriptID == "explain")
        seen = []
        step = 0
        while step < 100 {
            step += 1
            let ids = session.advance(to: Double(step) / 100).onsets.map(\.id)
            #expect(!ids.contains("moon") && !ids.contains("tide"))
            seen.append(contentsOf: ids)
        }
        #expect(seen == ["meetings", "noon"])
        #expect(session.takeLivePhraseID(fallback: 1) == "phrase-0")
        #expect(session.takeLivePhraseID(fallback: 1) == "phrase-1")
        #expect(session.takeLivePhraseID(fallback: 4) == "spoken-4")
    }

    @Test func speakerAndMicLevelsShareOneScale() {
        #expect(SpeechLevelScale.unit(rms: 0) == 0)
        #expect(SpeechLevelScale.unit(rms: 0.008) == 0)
        let loud = SpeechLevelScale.unit(rms: 0.2)
        #expect(loud > 0.5)
        #expect(loud <= 1)
        #expect(!SpeechEchoGate.acceptsUserSpeech(inputLevel: loud, outputLevel: loud, outputActive: true))
    }
}

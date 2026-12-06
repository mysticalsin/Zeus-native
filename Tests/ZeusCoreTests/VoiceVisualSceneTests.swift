import Foundation
import Testing
@testable import ZeusCore

@Suite struct VoiceVisualSceneTests {
    private let outline = """
    {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":4,"type":"visualCue","payload":{"cueId":"composer-outline","clock":"turnAudioMs","atMs":1200,"durationMs":400,"ops":[{"op":"upsert","object":{"id":"composer-frame","revision":1,"owner":"assistant","scope":"turn","kind":"frame","anchor":{"kind":"target","targetId":"message-composer","captureRevision":7},"style":{"stroke":"#E34242","strokeWidthPt":2,"cornerRadiusPt":16}}},{"op":"reveal","objectId":"composer-frame","durationMs":400}]}}
    """

    @Test func theIllustrativeCueDecodesAndAGapDoesNotChangeTheScene() throws {
        let event = try VoiceVisualDecoder.event(from: outline)
        #expect(event.sequence == 4)
        #expect(event.cue?.atMs == 1200)
        #expect(event.cue?.ops.count == 2)
        let scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        #expect(throws: VoiceVisualFailure.sequenceGap) {
            try VoiceVisualSceneReducer.apply(event, to: scene)
        }
        #expect(scene.objects.isEmpty)
    }

    @Test func aCueAppliesAndAnIdenticalRetryDoesNot() throws {
        let event = try VoiceVisualDecoder.event(from: cue(seq: 0, id: "frame-a"))
        let scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let drawn = try VoiceVisualSceneReducer.apply(event, to: scene)
        let frame = try #require(drawn.objects["frame-a"])
        #expect(frame.kind == .frame)
        #expect(frame.style?.stroke == "#E34242")
        #expect(frame.motion?.name == "reveal")
        #expect(frame.accessibleDescription == "frame frame-a")
        let retry = try VoiceVisualSceneReducer.apply(event, to: drawn)
        #expect(retry == drawn)
    }

    @Test func aConflictingDuplicateAndABadCueLeaveTheScene() throws {
        let scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let event = try VoiceVisualDecoder.event(from: cue(seq: 0, id: "frame-a"))
        let drawn = try VoiceVisualSceneReducer.apply(event, to: scene)
        let changed = try VoiceVisualDecoder.event(from: cue(seq: 0, id: "frame-b"))
        #expect(throws: VoiceVisualFailure.conflictingDuplicate) {
            try VoiceVisualSceneReducer.apply(changed, to: drawn)
        }
        #expect(drawn.objects["frame-a"] != nil)
        #expect(drawn.objects["frame-b"] == nil)
        #expect(throws: VoiceVisualFailure.unknownOperation) {
            try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"exec","objectId":"frame-a"}]}}"#)
        }
        #expect(throws: VoiceVisualFailure.nonfinite) {
            try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":true,"durationMs":10,"ops":[]}}"#)
        }
        #expect(throws: VoiceVisualFailure.executableContent) {
            try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":{"id":"pic","revision":1,"owner":"assistant","scope":"turn","kind":"image","assetId":"https://evil.example/a.png"}}]}}"#)
        }
        #expect(throws: VoiceVisualFailure.missingField("values")) {
            try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":{"id":"chart","revision":1,"owner":"assistant","scope":"turn","kind":"chart","units":"m"}}]}}"#)
        }
    }

    @Test func aUserEditWinsAndTurnClearKeepsPersistentMarks() throws {
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        scene.objects["kept"] = VoiceVisualObject(id: "kept", revision: 2, owner: .user, scope: .turn, kind: .label,
                                                   anchor: VoiceVisualAnchor(kind: .normalized, u: 0.2, v: 0.2),
                                                   text: "mine", accessibleDescription: "user label")
        scene.objects["stay"] = VoiceVisualObject(id: "stay", revision: 1, owner: .assistant, scope: .persistent, kind: .card,
                                                   text: "saved", accessibleDescription: "saved card")
        let patched = try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"patch","id":"kept","expectedRevision":2,"text":"theirs"}]}}"#)
        #expect(throws: VoiceVisualFailure.userEditKept) {
            try VoiceVisualSceneReducer.apply(patched, to: scene)
        }
        #expect(scene.objects["kept"]?.text == "mine")
        let cleared = try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"clearScope","scope":"turn"}]}}"#)
        let next = try VoiceVisualSceneReducer.apply(cleared, to: scene)
        #expect(next.objects["kept"]?.text == "mine")
        #expect(next.objects["stay"]?.text == "saved")
        let cancel = try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"cancellation","payload":{"reason":"barge-in"}}"#)
        let stopped = try VoiceVisualSceneReducer.apply(cancel, to: next)
        #expect(stopped.cancelled)
        #expect(stopped.objects["stay"] != nil)
        let late = try VoiceVisualDecoder.event(from: cue(seq: 2, id: "frame-a"))
        #expect(throws: VoiceVisualFailure.completed) {
            try VoiceVisualSceneReducer.apply(late, to: stopped)
        }
    }

    @Test func aWireUpsertCannotMintAUserOwnerAndAnOversizedEventIsRefused() throws {
        let scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let minted = try VoiceVisualDecoder.event(from: ownedFrame(seq: 0, id: "sticky", revision: 1, owner: "user"))
        #expect(throws: VoiceVisualFailure.outOfRange("owner")) {
            try VoiceVisualSceneReducer.apply(minted, to: scene)
        }
        #expect(scene.objects.isEmpty)
        let drawn = try VoiceVisualSceneReducer.apply(try VoiceVisualDecoder.event(from: cue(seq: 0, id: "frame-a")), to: scene)
        #expect(drawn.objects["frame-a"]?.owner == .assistant)
        let escalated = try VoiceVisualDecoder.event(from: ownedFrame(seq: 1, id: "frame-a", revision: 2, owner: "user"))
        #expect(throws: VoiceVisualFailure.outOfRange("owner")) {
            try VoiceVisualSceneReducer.apply(escalated, to: drawn)
        }
        #expect(drawn.objects["frame-a"]?.owner == .assistant)
        let cleared = try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"clearScope","scope":"turn"}]}}"#)
        let open = try VoiceVisualSceneReducer.apply(cleared, to: drawn)
        #expect(open.objects["frame-a"] == nil)
        #expect(throws: VoiceVisualFailure.oversized("event")) {
            try VoiceVisualDecoder.event(from: String(repeating: "x", count: VoiceVisualLimits.maxEventBytes + 1))
        }
    }

    private func ownedFrame(seq: Int, id: String, revision: Int, owner: String) -> String {
        let color = "#E34242"
        return """
        {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":\(seq),"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":{"id":"\(id)","revision":\(revision),"owner":"\(owner)","scope":"turn","kind":"frame","anchor":{"kind":"target","targetId":"message-composer","captureRevision":7},"style":{"stroke":"\(color)","strokeWidthPt":2,"cornerRadiusPt":16}}}]}}
        """
    }

    private func cue(seq: Int, id: String) -> String {
        let color = "#E34242"
        return """
        {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":\(seq),"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":400,"ops":[{"op":"upsert","object":{"id":"\(id)","revision":1,"owner":"assistant","scope":"turn","kind":"frame","anchor":{"kind":"target","targetId":"message-composer","captureRevision":7},"style":{"stroke":"\(color)","strokeWidthPt":2,"cornerRadiusPt":16}}},{"op":"reveal","objectId":"\(id)","durationMs":400}]}}
        """
    }
}

@Suite struct VoiceVisualFakeClockTests {
    @Test func phraseSpansAndThePlayheadAreSampleExact() throws {
        let clock = try VoiceVisualFakeClock(generationId: "g1")
        let spans = try VoiceVisualFakeClock.spans([
            ("question", 16_000),
            ("ramp", 8_000),
        ])
        #expect(spans[0].startSample == 0)
        #expect(spans[1].startSample == 16_000)
        #expect(clock.phraseHasStarted(spans[0]))
        #expect(clock.onsetErrorMs(spans[0]) == 0)
        #expect(clock.phraseHasStarted(spans[1]) == false)
        var running = clock
        running.advance(samples: 16_000)
        #expect(running.playheadMs == 1000)
        #expect(running.onsetErrorMs(spans[0]) == 1000)
        #expect(running.phraseHasStarted(spans[1]))
        #expect(running.onsetErrorMs(spans[1]) == 0)
        #expect(running.timing(atMs: 1000, durationMs: 400) == .due(onsetErrorMs: 0))
        running.pause()
        running.advance(samples: 8_000)
        #expect(running.playhead == 16_000)
        running.resume()
        try running.seek(to: 0)
        #expect(running.timing(atMs: 1000, durationMs: 400) == .waiting)
        running.advance(samples: 16_000 + 16_000)
        #expect(running.timing(atMs: 1000, durationMs: 400) == .late(latenessMs: 600))
        running.cancelGeneration()
        #expect(running.timing(atMs: 0, durationMs: 400) == .dropped)
        running.advance(samples: 100)
        #expect(running.playhead == 32_000)
    }

    @Test func aTTSMarkCannotBecomeDueBeforeItsSample() throws {
        let clock = try VoiceVisualFakeClock(generationId: "g1")
        let span = try VoiceVisualFakeClock.spans([("phrase", 16_000)])[0]
        let seconds = 17.0 / 16_000.0
        let marks = clock.align([
            VoiceVisualTTSMark(wordIndex: 0, start: 0, end: 0.0005),
            VoiceVisualTTSMark(wordIndex: 2, start: seconds, end: seconds + 0.05),
        ], in: span)
        #expect(marks.map(\.wordIndex) == [0, 2])
        let spoken = try #require(marks.last)
        #expect(spoken.startSample == 17)
        #expect(spoken.atMs == clock.milliseconds(for: 17))
        var early = clock
        try early.seek(to: spoken.startSample - 1)
        #expect(early.playheadMs == spoken.atMs)
        #expect(early.timing(atMs: spoken.atMs, durationMs: 400) == .due(onsetErrorMs: 0))
        #expect(early.timing(of: spoken, durationMs: 400) == .waiting)
        try early.seek(to: spoken.startSample)
        #expect(early.timing(of: spoken, durationMs: 400) == .due(onsetErrorMs: 0))
        #expect(early.resolvedAtMs(declared: 0, mark: spoken) == spoken.atMs)
        #expect(early.resolvedAtMs(declared: spoken.atMs + 40, mark: spoken) == spoken.atMs + 40)
        early.pause()
        early.advance(samples: 8_000)
        #expect(early.timing(of: spoken, durationMs: 400) == .waiting)
        early.cancelGeneration()
        #expect(early.timing(of: spoken, durationMs: 400) == .dropped)
    }

    @Test func aMarkPastThePhraseOrARepeatedWordIsLeftOut() throws {
        let clock = try VoiceVisualFakeClock(generationId: "g1")
        let span = try VoiceVisualFakeClock.spans([("phrase", 8_000)])[0]
        let marks = clock.align([
            VoiceVisualTTSMark(wordIndex: 1, start: 0.1, end: 0.2),
            VoiceVisualTTSMark(wordIndex: 1, start: 0.15, end: 0.25),
            VoiceVisualTTSMark(wordIndex: 0, start: 0.05, end: 0.1),
            VoiceVisualTTSMark(wordIndex: 4, start: 0.6, end: 0.9),
            VoiceVisualTTSMark(wordIndex: 3, start: .nan, end: 0.2),
        ], in: span)
        #expect(marks.map(\.wordIndex) == [1])
        #expect(marks[0].startSample >= span.startSample)
        #expect(marks[0].endSample <= span.endSample)
        #expect(clock.resolvedAtMs(declared: -5, mark: nil) == 0)
    }

    @Test func aZeroSamplePhraseAndABadRateAreRefused() throws {
        #expect(throws: VoiceVisualFailure.outOfRange("sampleCount")) {
            try VoiceVisualFakeClock.spans([("a", 0)])
        }
        var clock = try VoiceVisualFakeClock(generationId: "g1")
        #expect(throws: VoiceVisualFailure.outOfRange("rate")) {
            try clock.setRate(4)
        }
    }
}

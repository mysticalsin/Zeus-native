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

@Suite struct VoiceVisualSpeechPlayheadTests {
    @Test func theSpeechPlayheadAdvancesOnlyOnPhraseAndWordBoundaries() throws {
        let question = try VoiceVisualDecoder.event(from: """
        {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"alignment","payload":{"phraseId":"question","startSample":0,"sampleCount":16000,"words":[{"wordIndex":0,"startSample":0,"sampleCount":3200},{"wordIndex":2,"startSample":4800,"sampleCount":3200}]}}
        """)
        let ramp = try VoiceVisualDecoder.event(from: """
        {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"alignment","payload":{"phraseId":"ramp","startSample":16000,"sampleCount":8000}}
        """)
        #expect(try VoiceVisualDecoder.event(from: VoiceVisualEncoder.json(question)) == question)
        #expect(try VoiceVisualEncoder.json(ramp).contains("\"words\"") == false)
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        scene = try VoiceVisualSceneReducer.apply(question, to: scene)
        scene = try VoiceVisualSceneReducer.apply(ramp, to: scene)
        #expect(scene.objects.isEmpty)
        #expect(scene.nextSequence == 2)

        var head = try VoiceVisualSpeechPlayhead(generationId: "g1")
        try head.install(question)
        try head.install(ramp)
        #expect(head.boundaries.contains { $0.wordIndex == 1 } == false)
        let phrase = head.advance()
        #expect(phrase?.kind == .phraseStart && phrase?.sample == 0)
        #expect(head.advance()?.kind == .wordStart)
        let firstWordEnd = head.advance()
        #expect(firstWordEnd?.kind == .wordEnd && firstWordEnd?.sample == 3200)
        #expect(head.playheadMs == 200)
        #expect(head.timing(atMs: 210, durationMs: 40) == .waiting)
        let secondWord = head.advance()
        #expect(secondWord?.kind == .wordStart && secondWord?.wordIndex == 2 && secondWord?.sample == 4800)
        #expect(head.playheadMs == 300)
        #expect(head.timing(atMs: 210, durationMs: 40) == .late(latenessMs: 50))
        #expect(head.timing(atMs: 300, durationMs: 400) == .due(onsetErrorMs: 0))
        #expect(head.advance()?.kind == .wordEnd)
        #expect(head.advance()?.kind == .phraseEnd && head.playheadMs == 1000)
        #expect(head.advance()?.phraseId == "ramp" && head.playhead == 16_000)
        #expect(head.advance()?.kind == .phraseEnd && head.playhead == 24_000 && head.playheadMs == 1500)
        #expect(head.advance() == nil)

        var held = try VoiceVisualSpeechPlayhead(generationId: "g1")
        try held.install(question)
        held.pause()
        #expect(held.advance() == nil)
        #expect(throws: VoiceVisualFailure.outOfRange("boundary")) { _ = try held.advance(to: 4000) }
        #expect(try held.advance(to: 4800) == nil)
        #expect(held.playhead == 0)
        #expect(held.timing(atMs: 0, durationMs: 400) == .waiting)
        held.resume()
        let jumped = try held.advance(to: 4800)
        #expect(jumped?.kind == .wordStart && jumped?.wordIndex == 2 && held.playhead == 4800)
        #expect(throws: VoiceVisualFailure.outOfRange("playhead")) { _ = try held.advance(to: 3200) }
        #expect(held.playhead == 4800)
        #expect(try held.advance(to: 4800)?.sample == 4800)
        held.cancelGeneration()
        #expect(held.advance() == nil)
        #expect(try held.advance(to: 8000) == nil)
        #expect(held.playhead == 4800)
        #expect(held.timing(atMs: 300, durationMs: 400) == .dropped)
        #expect(throws: VoiceVisualFailure.completed) {
            try held.install(phraseId: "later", startSample: 16_000, sampleCount: 10, words: [])
        }
        held.resume()
        #expect(held.advance() == nil && held.playhead == 4800)

        var fresh = try VoiceVisualSpeechPlayhead(generationId: "g1")
        let metadata = VoiceVisualEvent(sessionId: "s1", turnId: "t1", generationId: "g1", sequence: 0, type: .audioMetadata,
                                        payload: .audioMetadata(phraseId: "question", sampleRate: 16_000, sampleCount: 16_000))
        #expect(throws: VoiceVisualFailure.missingField("alignment")) { try fresh.install(metadata) }
        var stale = question
        stale.generationId = "g2"
        #expect(throws: VoiceVisualFailure.staleGeneration) { try fresh.install(stale) }
        #expect(fresh.boundaries.isEmpty)
        #expect(fresh.advance() == nil)
    }

    @Test func aWordOutsideItsPhraseOrARepeatedIndexIsRefused() throws {
        #expect(throws: VoiceVisualFailure.outOfRange("sampleCount")) {
            try VoiceVisualDecoder.event(from: """
            {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"alignment","payload":{"phraseId":"question","startSample":0,"sampleCount":100,"words":[{"wordIndex":0,"startSample":0,"sampleCount":200}]}}
            """)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("startSample")) {
            try VoiceVisualDecoder.event(from: """
            {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"alignment","payload":{"phraseId":"question","startSample":0,"sampleCount":1000,"words":[{"wordIndex":0,"startSample":0,"sampleCount":100},{"wordIndex":1,"startSample":50,"sampleCount":10}]}}
            """)
        }
        #expect(throws: VoiceVisualFailure.conflictingDuplicate) {
            try VoiceVisualDecoder.event(from: """
            {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"alignment","payload":{"phraseId":"question","startSample":0,"sampleCount":1000,"words":[{"wordIndex":1,"startSample":0,"sampleCount":10},{"wordIndex":1,"startSample":10,"sampleCount":10}]}}
            """)
        }
        #expect(throws: VoiceVisualFailure.unknownField("guess")) {
            try VoiceVisualDecoder.event(from: """
            {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"alignment","payload":{"phraseId":"question","startSample":0,"sampleCount":1000,"words":[{"wordIndex":0,"startSample":0,"sampleCount":10,"guess":1}]}}
            """)
        }
        var words = "["
        for index in 0..<65 {
            if index > 0 { words += "," }
            words += "{\"wordIndex\":\(index),\"startSample\":\(index),\"sampleCount\":1}"
        }
        words += "]"
        #expect(throws: VoiceVisualFailure.oversized("words")) {
            try VoiceVisualDecoder.event(from: """
            {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"alignment","payload":{"phraseId":"question","startSample":0,"sampleCount":128,"words":\(words)}}
            """)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("wordIndex")) {
            try VoiceVisualDecoder.event(from: """
            {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"alignment","payload":{"phraseId":"question","startSample":0,"sampleCount":10,"words":[{"wordIndex":4097,"startSample":0,"sampleCount":1}]}}
            """)
        }

        var head = try VoiceVisualSpeechPlayhead(generationId: "g1")
        try head.install(phraseId: "question", startSample: 0, sampleCount: 16_000, words: [
            VoiceVisualAlignmentWord(wordIndex: 0, startSample: 0, sampleCount: 3200),
        ])
        let saved = head.boundaries
        #expect(throws: VoiceVisualFailure.outOfRange("phrase")) {
            try head.install(phraseId: "early", startSample: 15_999, sampleCount: 10, words: [])
        }
        #expect(throws: VoiceVisualFailure.conflictingDuplicate) {
            try head.install(phraseId: "question", startSample: 16_000, sampleCount: 10, words: [])
        }
        #expect(throws: VoiceVisualFailure.executableContent) {
            try head.install(phraseId: "http://no", startSample: 16_000, sampleCount: 10, words: [])
        }
        #expect(throws: VoiceVisualFailure.outOfRange("sampleRate")) {
            try VoiceVisualSpeechPlayhead(sampleRate: 1000, generationId: "g1")
        }
        #expect(head.boundaries == saved)
        #expect(head.playhead == 0)
    }
}

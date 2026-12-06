import Foundation
import Testing
@testable import ZeusCore

@Suite struct VoiceVisualExplainTests {
    @Test func anyExplainAskDrawsAndSpeaksWithoutUsingTheRoadsterFixture() throws {
        let bread = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises"))
        let mutex = try #require(VoiceVisualExplainRouter.plan(utterance: "what is a mutex"))
        #expect(bread.speaksWhileDrawing)
        #expect(mutex.speaksWhileDrawing)
        #expect(bread.usedModelDraft == false)
        #expect(bread.phrases.count == 3)
        #expect(bread.phrases[0].text.contains("bread rises"))
        #expect(mutex.phrases[0].text.contains("mutex"))
        #expect(bread.phrases[0].text != mutex.phrases[0].text)
        let kinds = kinds(in: bread)
        #expect(kinds.isSuperset(of: [.ring, .arrow, .path, .card, .label]))
        let overlay = Set(bread.overlay.marks.map { mark -> String in
            switch mark.shape {
            case .ring: return "ring"
            case .arrow: return "arrow"
            case .ink: return "ink"
            case .card: return "card"
            }
        })
        #expect(overlay.isSuperset(of: ["ring", "arrow", "ink", "card"]))
        #expect(!bread.events.contains { $0.cue?.ops.contains { if case .upsert(let object) = $0 { return object.id == VoiceVisualRoadsterFixture.thrustId }; return false } ?? false })
        #expect(VoiceVisualExplainRouter.plan(utterance: "how can I open Safari") == nil)
        #expect(VoiceVisualExplainRouter.plan(utterance: "point at the password") == nil)
        #expect(VoiceVisualExplainRouter.handles("why is the sky") == false)
        #expect(VoiceVisualExplainRouter.plan(utterance: "why is the sky blue today") == nil)
        let why = try #require(VoiceVisualExplainRouter.plan(utterance: "explain why the sky is blue"))
        #expect(why.speaksWhileDrawing)
        #expect(why.phrases[0].text.contains("sky is blue"))
        #expect(VoiceVisualRoadsterFixture.thrustId == "up-thrust")
    }

    @Test func aModelDraftBecomesTheSceneAndGroundingReplacesItsTarget() throws {
        let draft = """
        [{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"Magnets align.","phraseId":"subject"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"subject","phraseId":"subject","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"magnet-ring","revision":1,"owner":"assistant","scope":"turn","kind":"ring","anchor":{"kind":"target","targetId":"invented","captureRevision":999}}}]}}]
        """
        let hint = VoiceVisualScreenHint(targetId: "message-composer", captureRevision: 4, words: ["Magnets"])
        let turned = try #require(VoiceVisualExplainRouter.plan(utterance: "explain magnets", grounding: hint, modelJSON: draft))
        #expect(turned.usedModelDraft)
        #expect(turned.speaksWhileDrawing)
        #expect(turned.phrases.contains { $0.text == "Magnets align." })
        let bound = found(in: turned, id: "magnet-ring")
        #expect(bound?.targetId == "message-composer")
        #expect(bound?.captureRevision == 4)
        let ungrounded = try #require(VoiceVisualExplainRouter.plan(utterance: "explain magnets", modelJSON: draft))
        #expect(found(in: ungrounded, id: "magnet-ring")?.kind == .normalized)
        #expect(found(in: ungrounded, id: "magnet-ring")?.captureRevision == nil)
        let broken = #"[{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":{"id":"pic","revision":1,"owner":"assistant","scope":"turn","kind":"image","assetId":"https://evil.example/a.png"}}]}}]"#
        let fallback = try #require(VoiceVisualExplainRouter.plan(utterance: "explain magnets", modelJSON: broken))
        #expect(fallback.usedModelDraft == false)
        #expect(fallback.phrases[0].text.contains("magnets"))
    }

    @Test func generalExplainCuesStayOnThePlayingSentenceWhileThePenGrows() throws {
        let bread = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises"))
        #expect(bread.speaksWhileDrawing)
        let clock = try VoiceVisualFakeClock(sampleRate: VoiceVisualExplainClock.sampleRate, generationId: "explain")
        let spans = try VoiceVisualExplainClock.spans(for: bread.phrases)
        #expect(VoiceVisualExplainClock.phraseSeconds == 0.5)
        for event in bread.events {
            let cue = try #require(event.cue)
            let span = try #require(spans.first { $0.id == cue.phraseId })
            #expect(cue.atMs == clock.milliseconds(for: span.startSample))
        }
        #expect(bread.events.compactMap { $0.cue?.atMs } == [0, 0, 500, 500, 1000])

        let opening = bread.playbackFrame(at: 0)
        #expect(opening.finished == false)
        #expect(opening.pointCount == 2)
        #expect(opening.sentence == 0)
        #expect(opening.draw.marks.allSatisfy { $0.at <= 0 })
        #expect(bread.playbackFrame(at: .nan).sentence == 0)
        #expect(bread.playbackFrame(at: -1).pointCount == opening.pointCount)

        let quiet = bread.playbackFrame(at: 0.8)
        let voiced = bread.playbackFrame(at: 0.8, audioStarts: [0, 2, 4])
        #expect(voiced.sentence == 0)
        #expect(voiced.pointCount < quiet.pointCount)
        #expect(voiced.draw.marks.allSatisfy { $0.at <= voiced.sentence })
        #expect(quiet.draw.marks.contains { $0.at == 1 })
        #expect(quiet.draw.marks.contains { $0.at == 2 } == false)
        let held = bread.playbackFrame(at: 0.8, holdForSpeech: true)
        #expect(held.sentence == 0)
        #expect(held.draw.marks.allSatisfy { $0.at <= 0 })
        #expect(held.pointCount < quiet.pointCount)
        let done = bread.playbackFrame(at: 3, audioStarts: [0, 1, 2])
        #expect(done.finished)
        #expect(done.sentence == 2)
        #expect(done.pointCount == VoiceVisualExplainClock.pen.count)
        guard case .ink(let grown) = done.draw.marks.first?.shape else {
            Issue.record("the pen did not grow an ink stroke")
            return
        }
        #expect(grown.count == VoiceVisualExplainClock.pen.count)

        let draft = """
        [{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"First sentence.","phraseId":"one"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"textSegment","payload":{"text":"Second sentence.","phraseId":"two"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":2,"type":"visualCue","payload":{"cueId":"early","phraseId":"one","clock":"turnAudioMs","atMs":9000,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"early-ring","revision":1,"owner":"assistant","scope":"turn","kind":"ring","anchor":{"kind":"normalized","u":0.2,"v":0.2}}}]}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":3,"type":"visualCue","payload":{"cueId":"later","phraseId":"two","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"later-ring","revision":1,"owner":"assistant","scope":"turn","kind":"ring","anchor":{"kind":"normalized","u":0.8,"v":0.2}}}]}}]
        """
        let turned = try #require(VoiceVisualExplainRouter.plan(utterance: "explain sentences", modelJSON: draft))
        #expect(turned.speaksWhileDrawing)
        #expect(turned.usedModelDraft)
        #expect(turned.phrases.map(\.id) == ["one", "two"])
        let early = try #require(turned.events.compactMap(\.cue).first { $0.cueId == "early" })
        let later = try #require(turned.events.compactMap(\.cue).first { $0.cueId == "later" })
        #expect(early.atMs == 0)
        #expect(later.atMs == clock.milliseconds(for: 8_000))
        let before = turned.playbackFrame(at: 0)
        #expect(before.draw.marks.allSatisfy { $0.at <= 0 })
        let during = turned.playbackFrame(at: 0.5)
        #expect(during.sentence == 1)
        #expect(during.draw.marks.contains { $0.at == 1 })
    }

    private func kinds(in turn: VoiceVisualExplainTurn) -> Set<VoiceVisualKind> {
        Set(turn.events.flatMap { event in
            event.cue?.ops.compactMap { op -> VoiceVisualKind? in
                if case .upsert(let object) = op { return object.kind }
                return nil
            } ?? []
        })
    }

    private func found(in turn: VoiceVisualExplainTurn, id: String) -> VoiceVisualAnchor? {
        for event in turn.events {
            for op in event.cue?.ops ?? [] {
                if case .upsert(let object) = op, object.id == id { return object.anchor }
            }
        }
        return nil
    }
}

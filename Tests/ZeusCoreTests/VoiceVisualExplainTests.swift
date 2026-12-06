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

    @Test func aLongModelMotionIsCutToTheExplainDrawBudget() throws {
        let bread = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises"))
        let subject = try #require(cue(bread, id: "subject"))
        let relation = try #require(cue(bread, id: "relation"))
        let question = try #require(cue(bread, id: "question"))
        #expect(subject.atMs == 0)
        #expect(subject.durationMs == 400)
        #expect(reveal(subject) == 300)
        #expect(relation.atMs == 500)
        #expect(relation.durationMs == 400)
        #expect(question.atMs == 1000)
        #expect(question.atMs + question.durationMs < ExplainDrawMotionBudget.turnBudgetMs)

        let settled = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises", reduceMotion: true))
        for id in ["subject", "relation", "question"] {
            let line = try #require(cue(settled, id: id))
            #expect(line.durationMs == 0)
            #expect(reveal(line) == 0)
        }
        #expect(try #require(cue(settled, id: "relation")).atMs == 500)

        let late = """
        [{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"Too long.","phraseId":"subject"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"late","phraseId":"subject","clock":"turnAudioMs","atMs":3200,"durationMs":9000,"ops":[{"op":"upsert","object":{"id":"late-ring","revision":1,"owner":"assistant","scope":"turn","kind":"ring","anchor":{"kind":"normalized","u":0.4,"v":0.4}}},{"op":"reveal","objectId":"late-ring","durationMs":9000}]}}]
        """
        let cut = try #require(VoiceVisualExplainRouter.plan(utterance: "explain magnets", modelJSON: late))
        #expect(cut.usedModelDraft)
        let line = try #require(cue(cut, id: "late"))
        #expect(line.atMs == 3200)
        #expect(line.durationMs == 300)
        #expect(line.atMs + line.durationMs == ExplainDrawMotionBudget.turnBudgetMs)
        #expect(reveal(line) == 300)

        let past = """
        [{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"Past the turn.","phraseId":"subject"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"past","phraseId":"subject","clock":"turnAudioMs","atMs":8000,"durationMs":9000,"ops":[{"op":"upsert","object":{"id":"past-ring","revision":1,"owner":"assistant","scope":"turn","kind":"ring","anchor":{"kind":"normalized","u":0.4,"v":0.4}}},{"op":"pulse","objectId":"past-ring","durationMs":9000}]}}]
        """
        let ended = try #require(VoiceVisualExplainRouter.plan(utterance: "explain magnets", modelJSON: past))
        let endedCue = try #require(cue(ended, id: "past"))
        #expect(endedCue.atMs == ExplainDrawMotionBudget.turnBudgetMs)
        #expect(endedCue.durationMs == 0)
        #expect(pulse(endedCue) == 0)
    }

    private func cue(_ turn: VoiceVisualExplainTurn, id: String) -> VoiceVisualCue? {
        turn.events.compactMap(\.cue).first { $0.cueId == id }
    }

    private func reveal(_ cue: VoiceVisualCue) -> Int? {
        for op in cue.ops {
            if case .reveal(_, let duration) = op { return duration }
        }
        return nil
    }

    private func pulse(_ cue: VoiceVisualCue) -> Int? {
        for op in cue.ops {
            if case .pulse(_, let duration) = op { return duration }
        }
        return nil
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

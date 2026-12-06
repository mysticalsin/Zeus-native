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
        #expect(shapeKinds(bread.openingOverlay).isSuperset(of: ["ring", "ink", "card"]))
        #expect(shapeKinds(bread.openingOverlay) != Set(["ring"]))
        #expect(!shapeKinds(bread.openingOverlay).contains("arrow"))
        #expect(shapeKinds(bread.scheduledOverlay(at: TalkDrawTiming.beatGap)).contains("arrow"))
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
        #expect(shapeKinds(turned.openingOverlay).isSuperset(of: ["ring", "ink", "card"]))
        #expect(shapeKinds(turned.openingOverlay) != Set(["ring"]))
        #expect(shapeKinds(turned.overlay).isSuperset(of: ["ring", "arrow", "ink", "card"]))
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
        #expect(fallback.speaksWhileDrawing)
        #expect(shapeKinds(fallback.openingOverlay).isSuperset(of: ["ring", "ink", "card"]))
    }

    @Test func aGeneralExplainSpeaksWhileDrawingRingsArrowInkAndCards() throws {
        let asks = [
            "what is a mutex",
            "how does photosynthesis work",
            "explain why the sky is blue",
            "explain how bread rises",
        ]
        for ask in asks {
            let turn = try #require(VoiceVisualExplainRouter.plan(utterance: ask))
            #expect(turn.speaksWhileDrawing)
            #expect(turn.usedModelDraft == false)
            #expect(turn.phrases.count >= 3)
            let spoken = turn.phrases.map(\.text).joined(separator: " ")
            #expect(spoken.localizedCaseInsensitiveContains(topicWord(in: ask)))
            #expect(!spoken.contains("Message Zeus"))
            #expect(!spoken.localizedCaseInsensitiveContains("Roadster"))
            #expect(shapeKinds(turn.openingOverlay).isSuperset(of: ["ring", "ink", "card"]))
            #expect(shapeKinds(turn.openingOverlay) != Set(["ring"]))
            #expect(!shapeKinds(turn.openingOverlay).contains("arrow"))
            #expect(turn.openingOverlay.marks.count > 1)
            #expect(shapeKinds(turn.overlay).isSuperset(of: ["ring", "arrow", "ink", "card"]))
            let parsed = try #require(TalkDrawParser.parse(turn.overlay.json))
            #expect(parsed.marks.count == turn.overlay.marks.count)
            #expect(shapeKinds(parsed) == shapeKinds(turn.overlay))
            let parsedOpening = try #require(TalkDrawParser.parse(turn.openingOverlay.json))
            #expect(parsedOpening.marks.count == turn.openingOverlay.marks.count)
            #expect(shapeKinds(parsedOpening) == shapeKinds(turn.openingOverlay))
            let held = turn.scheduledOverlay(at: 1, audioStarts: [0, 5, 9])
            #expect(!shapeKinds(held).contains("arrow"))
            #expect(held.marks.filter { if case .card = $0.shape { return true }; return false }.allSatisfy { $0.at == 0 })
            let released = turn.scheduledOverlay(at: 5, audioStarts: [0, 5, 9])
            #expect(shapeKinds(released).isSuperset(of: ["ring", "ink", "arrow", "card"]))
            #expect(released.marks.filter { if case .card = $0.shape { return true }; return false }.allSatisfy { $0.at == 0 })
            let finished = turn.scheduledOverlay(at: 9, audioStarts: [0, 5, 9])
            #expect(finished.marks.contains { if case .card = $0.shape { return $0.at == 2 }; return false })
            #expect(!turn.events.contains { event in
                event.cue?.ops.contains { op in
                    if case .upsert(let object) = op {
                        return object.id == VoiceVisualRoadsterFixture.thrustId || object.text == VoiceVisualComposerFixture.pillText
                    }
                    return false
                } ?? false
            })
        }
        let ringOnly = """
        [{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"A battery stores charge.","phraseId":"subject"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"subject","phraseId":"subject","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"only-ring","revision":1,"owner":"assistant","scope":"turn","kind":"ring","anchor":{"kind":"normalized","u":0.4,"v":0.4}}}]}}]
        """
        let filled = try #require(VoiceVisualExplainRouter.plan(utterance: "explain batteries", modelJSON: ringOnly))
        #expect(filled.usedModelDraft)
        #expect(filled.speaksWhileDrawing)
        #expect(filled.phrases.contains { $0.text == "A battery stores charge." })
        #expect(shapeKinds(filled.openingOverlay).isSuperset(of: ["ring", "ink", "card"]))
        #expect(shapeKinds(filled.openingOverlay) != Set(["ring"]))
        #expect(shapeKinds(filled.overlay) == Set(["ring", "arrow", "ink", "card"]))
        #expect(filled.overlay.marks.count <= TalkDraw.maxMarks)
        let quiet = try #require(VoiceVisualExplainRouter.plan(utterance: "what is a mutex"))
        #expect(quiet.scheduledOverlay(at: 0).marks.allSatisfy { $0.at == 0 })
        #expect(shapeKinds(quiet.scheduledOverlay(at: TalkDrawTiming.beatGap * 2)) == Set(["ring", "arrow", "ink", "card"]))
    }

    private func topicWord(in ask: String) -> String {
        if ask.contains("mutex") { return "mutex" }
        if ask.contains("photosynthesis") { return "photosynthesis" }
        if ask.contains("sky") { return "sky" }
        return "bread"
    }

    private func shapeKinds(_ draw: TalkDraw) -> Set<String> {
        var names: Set<String> = []
        for mark in draw.marks {
            switch mark.shape {
            case .ring: names.insert("ring")
            case .arrow: names.insert("arrow")
            case .ink: names.insert("ink")
            case .card: names.insert("card")
            }
        }
        return names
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

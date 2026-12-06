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

    /// The live overlay is TalkDraw: ring, arrow, ink, and card, at most six marks.
    /// Chart, image, and the 3D kinds become the single Question card. Speech follows the
    /// cue kind, so a point draws a ring and does not set speaksWhileDrawing.
    @Test func everyKindProjectsOntoTheLiveTalkDrawShapesOrAQuestionCard() throws {
        let speechKinds: Set<VoiceVisualKind> = [.ring, .arrow, .path, .label, .card]
        for kind in VoiceVisualKind.allCases {
            let turned = try plan(kind)
            #expect(turned.usedModelDraft)
            #expect(turned.speaksWhileDrawing == speechKinds.contains(kind))
            #expect(turned.overlay.screen == 1)
            #expect(turned.overlay.marks.count == 1)
            #expect(turned.overlay.marks.count <= TalkDraw.maxMarks)
            let mark = turned.overlay.marks[0]
            switch kind {
            case .point, .ring, .frame, .highlight:
                #expect(shapeName(mark) == "ring")
            case .arrow, .connector:
                #expect(shapeName(mark) == "arrow")
            case .path, .underline:
                #expect(shapeName(mark) == "ink")
            case .label, .badge, .pill, .card:
                #expect(shapeName(mark) == "card")
                #expect(cardText(mark) != "Question")
            case .chart, .image, .box, .sphere, .cylinder, .cone, .plane:
                #expect(shapeName(mark) == "card")
                #expect(cardText(mark) == "Question")
            }
        }
        let ring = VoiceVisualKindCatalog.event(VoiceVisualKindCatalog.sample(.ring), sequence: 0)
        let chart = VoiceVisualKindCatalog.event(VoiceVisualKindCatalog.sample(.chart), sequence: 1)
        let mixed = "[\(try VoiceVisualEncoder.json(ring)),\(try VoiceVisualEncoder.json(chart))]"
        let beside = try #require(VoiceVisualExplainRouter.plan(utterance: "explain magnets", modelJSON: mixed))
        #expect(beside.speaksWhileDrawing)
        #expect(beside.overlay.marks.count == 1)
        #expect(shapeName(beside.overlay.marks[0]) == "ring")
    }

    private func plan(_ kind: VoiceVisualKind) throws -> VoiceVisualExplainTurn {
        let event = VoiceVisualKindCatalog.event(VoiceVisualKindCatalog.sample(kind))
        let draft = "[\(try VoiceVisualEncoder.json(event))]"
        return try #require(VoiceVisualExplainRouter.plan(utterance: "explain magnets", modelJSON: draft))
    }

    private func shapeName(_ mark: TalkDraw.Mark) -> String {
        switch mark.shape {
        case .ring: "ring"
        case .arrow: "arrow"
        case .ink: "ink"
        case .card: "card"
        }
    }

    private func cardText(_ mark: TalkDraw.Mark) -> String {
        if case .card(_, let text) = mark.shape { return text }
        return ""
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

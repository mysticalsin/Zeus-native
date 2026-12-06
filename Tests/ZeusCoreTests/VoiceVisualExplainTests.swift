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

    @Test func anyExplainGrowsTheInkWhileTheLinesAreArmed() throws {
        let bread = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises"))
        let mutex = try #require(VoiceVisualExplainRouter.plan(utterance: "what is a mutex"))
        let lever = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how a lever lifts a load"))
        let roadster = try #require(VoiceVisualExplainRouter.plan(utterance: "How could a Tesla Roadster appear to fly?"))
        for turn in [bread, mutex, lever, roadster] {
            #expect(turn.speaksWhileDrawing)
            #expect(turn.phrases.count == 3)
            let opening = try #require(turn.flyFrame(at: 0))
            let next = try #require(turn.flyFrame(at: VoiceVisualExplainRouter.flyGap))
            let done = try #require(turn.flyFrame(at: VoiceVisualExplainRouter.flyGap * 8))
            #expect(opening.finished == false)
            #expect(opening.inkCount == 2)
            #expect(next.inkCount == opening.inkCount + 1)
            #expect(inkPoints(next.draw).starts(with: inkPoints(opening.draw)))
            #expect(done.finished)
            #expect(done.inkCount > opening.inkCount)
            #expect(opening.draw.marks.count > 1)
            #expect(!hasArrow(opening.draw))
            #expect(hasArrow(done.draw))
            #expect(TalkDrawParser.parse(opening.draw.json) == opening.draw)
            #expect(opening.bolt == inkPoints(opening.draw).last)
            let spoken = turn.phrases.map(\.text).joined(separator: " ")
            #expect(!spoken.contains("ramp jump"))
            #expect(!spoken.contains("hypothetical hover"))
            #expect(!spoken.contains("ballistic"))
            #expect(!spoken.lowercased().contains("it flies"))
        }
        #expect(bread.phrases[0].text.contains("bread rises"))
        #expect(bread.phrases[1].text.contains("upward force"))
        #expect(mutex.phrases[0].text.contains("mutex"))
        #expect(!mutex.phrases.map(\.text).joined(separator: " ").contains("upward force"))
        #expect(bread.phrases[0].text != mutex.phrases[0].text)
        #expect(lever.phrases[0].text.contains("lever lifts"))
        #expect(roadster.phrases[0].text.contains("tesla roadster"))
        let quiet = try #require(bread.flyFrame(at: 0.8))
        let voiced = try #require(bread.flyFrame(at: 0.8, audioStarts: [0, 2, 4]))
        #expect(voiced.inkCount < quiet.inkCount)
        #expect(!roadster.events.contains { event in
            event.cue?.ops.contains { op in
                if case .upsert(let object) = op { return object.id == "thrust" || object.id == VoiceVisualRoadsterFixture.thrustId }
                return false
            } ?? false
        })
    }

    private func hasArrow(_ draw: TalkDraw) -> Bool {
        draw.marks.contains { mark in
            if case .arrow = mark.shape { return true }
            return false
        }
    }

    private func inkPoints(_ draw: TalkDraw) -> [TalkDraw.Point] {
        for mark in draw.marks {
            if case .ink(let points) = mark.shape { return points }
        }
        return []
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

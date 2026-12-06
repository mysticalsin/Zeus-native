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

    @Test func theHeyClickyBarVisitsRingsArrowsInkAndCardsWhileLinesAreArmed() throws {
        let prompts = [
            "explain how bread rises",
            "what is a mutex",
            "How could a Tesla Roadster appear to fly?",
            "how can this Tesla fly",
            "explain why the sky is blue",
        ]
        for prompt in prompts {
            let turn = try #require(VoiceVisualExplainRouter.plan(utterance: prompt))
            let bar = try #require(HeyClickyExplainBar.plan(for: turn))
            #expect(turn.speaksWhileDrawing)
            #expect(Set(bar.stops.map(\.kind)) == Set([HeyClickyExplainStop.Kind.ring, .arrow, .ink, .card]))
            let opening = bar.visibleStops(at: 0, speechArmed: true)
            #expect(opening.contains { $0.kind == .ring })
            #expect(opening.contains { $0.kind != .ring })
            #expect(bar.bolt(at: 0, speechArmed: true)?.kind == .ring)
            let moved = try #require(bar.bolt(at: 1.5, audioStarts: [0, 2, 4], speechArmed: true))
            #expect(moved.kind != .ring)
            let waiting = bar.visibleStops(at: HeyClickyExplainBar.gap * 3, speechArmed: true)
            #expect(!waiting.contains { $0.kind == .arrow })
            let early = bar.visibleStops(at: 0.4, audioStarts: [0, 2, 4], speechArmed: true)
            #expect(!early.contains { $0.kind == .arrow })
            #expect(early.contains { $0.kind == .ink })
            let mid = bar.visibleStops(at: 2.1, audioStarts: [0, 2, 4], speechArmed: true)
            #expect(mid.contains { $0.kind == .arrow })
            #expect(mid.contains { $0.kind == .ink })
            let quiet = bar.visibleStops(at: HeyClickyExplainBar.gap * 3, speechArmed: false)
            #expect(Set(quiet.map(\.kind)).isSuperset(of: [.ring, .arrow, .ink, .card]))
            #expect(bar.isSettled(at: HeyClickyExplainBar.gap * 3, speechArmed: false))
            #expect(bar.stops.allSatisfy { $0.label.count <= 40 && !$0.label.isEmpty })
            let spoken = turn.phrases.map(\.text).joined(separator: " ")
            #expect(!spoken.contains("ramp jump"))
            #expect(!spoken.contains("hypothetical hover"))
            #expect(!spoken.contains("ballistic"))
            #expect(!turn.events.contains { event in
                event.cue?.ops.contains { op in
                    if case .upsert(let object) = op { return object.id == VoiceVisualRoadsterFixture.thrustId }
                    return false
                } ?? false
            })
        }
        let ringOnly = """
        [{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"Magnets align.","phraseId":"subject"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"subject","phraseId":"subject","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"magnet-ring","revision":1,"owner":"assistant","scope":"turn","kind":"ring","anchor":{"kind":"target","targetId":"invented","captureRevision":999}}}]}}]
        """
        let hint = VoiceVisualScreenHint(targetId: "message-composer", captureRevision: 4)
        let fixed = try #require(VoiceVisualExplainRouter.plan(utterance: "explain magnets", grounding: hint, modelJSON: ringOnly))
        let fixedBar = try #require(HeyClickyExplainBar.plan(for: fixed))
        #expect(fixed.usedModelDraft)
        #expect(fixed.speaksWhileDrawing)
        #expect(Set(fixedBar.stops.map(\.kind)).isSuperset(of: [.ring, .arrow, .ink, .card]))
        #expect(fixedBar.opensBeyondARing)
        #expect(found(in: fixed, id: "magnet-ring")?.targetId == "message-composer")
        #expect(!fixed.events.contains { event in
            event.cue?.ops.contains { op in
                if case .upsert(let object) = op { return object.id == VoiceVisualRoadsterFixture.thrustId }
                return false
            } ?? false
        })
        #expect(VoiceVisualExplainRouter.plan(utterance: "point at the password") == nil)
        #expect(VoiceVisualExplainRouter.plan(utterance: "how can I open Safari") == nil)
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

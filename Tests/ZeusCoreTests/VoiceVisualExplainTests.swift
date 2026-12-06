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

    /// A caller-supplied word box is the landing place. This test does not capture the screen.
    @Test func aGrantedOCRWordMovesTheExplainRingOntoThatWord() throws {
        let display = VoiceVisualDisplayBox(minX: 0, minY: 0, width: 1440, height: 900)
        let bread = VoiceVisualWordBox(text: "bread", minX: 200, minY: 400, width: 80, height: 24)
        let password = VoiceVisualWordBox(text: "password", minX: 900, minY: 100, width: 120, height: 20)
        let how = VoiceVisualWordBox(text: "how", minX: 40, minY: 400, width: 28, height: 14)
        let line = VoiceVisualWordBox(text: "fresh bread rises overnight", minX: 500, minY: 380, width: 420, height: 28)
        let hint = VoiceVisualScreenHint(words: ["how", "bread", "password"], boxes: [how, line, password, bread], display: display)
        let spans = VoiceVisualExplainRouter.wordSpans(in: "fresh bread rises")
        #expect(spans.map(\.text) == ["fresh", "bread", "rises"])
        #expect(spans[1].utf16Start == 6)
        #expect(spans[1].utf16End == 11)
        let turn = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises", grounding: hint))
        let u = (200.0 + 40.0) / 1440.0
        let v = (900.0 - (400.0 + 12.0)) / 900.0
        let halfU = (80.0 / 1440.0) / 2
        let halfV = (24.0 / 900.0) / 2
        let radius = min(TalkDraw.maxRingRadius, max(TalkDraw.minRingRadius, max(halfU * 1280, halfV * 720) + 6))
        #expect(turn.phrases[0].text.contains("on that word"))
        #expect(!turn.phrases[0].text.contains("password"))
        let ring = try #require(Self.overlayRing(turn.overlay))
        #expect(abs(ring.center.x - u * 1280) < 0.001)
        #expect(abs(ring.center.y - v * 720) < 0.001)
        #expect(abs(ring.radius - radius) < 0.001)
        let anchor = found(in: turn, id: "subject-ring")
        #expect(anchor?.kind == .normalized)
        #expect(abs((anchor?.u ?? -1) - u) < 0.000_001)
        #expect(abs((anchor?.v ?? -1) - v) < 0.000_001)
        let arrow = try #require(Self.overlayArrow(turn.overlay))
        #expect(abs(arrow.to.x - ring.center.x) < 0.001)
        #expect(abs(arrow.to.y - ring.center.y) < 0.001)
        let ink = try #require(Self.overlayInk(turn.overlay))
        let base = (900.0 - 400.0) / 900.0
        #expect(abs(ink.first.x - (200.0 / 1440.0) * 1280) < 0.001)
        #expect(abs(ink.second.x - (280.0 / 1440.0) * 1280) < 0.001)
        #expect(abs(ink.first.y - base * 720) < 0.001)
        #expect(abs(ink.second.y - base * 720) < 0.001)

        let plain = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises"))
        let plainRing = try #require(Self.overlayRing(plain.overlay))
        #expect(abs(plainRing.center.x - 0.34 * 1280) < 0.001)
        #expect(abs(plainRing.center.y - 0.46 * 720) < 0.001)
        #expect(abs(plainRing.radius - 28) < 0.001)
        #expect(!plain.phrases[0].text.contains("on that word"))

        let secret = VoiceVisualScreenHint(
            words: ["API key"],
            boxes: [VoiceVisualWordBox(text: "API key", minX: 300, minY: 300, width: 90, height: 22)],
            display: display)
        let refused = try #require(VoiceVisualExplainRouter.plan(utterance: "explain the api key", grounding: secret))
        let refusedRing = try #require(Self.overlayRing(refused.overlay))
        #expect(abs(refusedRing.center.x - 0.34 * 1280) < 0.001)
        #expect(!refused.phrases[0].text.contains("on that word"))
        #expect(!refused.phrases[0].text.contains("on the screen"))

        let outside = VoiceVisualScreenHint(
            words: ["bread"],
            boxes: [VoiceVisualWordBox(text: "bread", minX: 2000, minY: 400, width: 80, height: 24)],
            display: display)
        let missed = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises", grounding: outside))
        let missedRing = try #require(Self.overlayRing(missed.overlay))
        #expect(abs(missedRing.center.x - 0.34 * 1280) < 0.001)

        let draft = """
        [{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"Bread rises.","phraseId":"subject"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"subject","phraseId":"subject","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"bread-ring","revision":1,"owner":"assistant","scope":"turn","kind":"ring","anchor":{"kind":"target","targetId":"invented","captureRevision":999}}}]}}]
        """
        let draftedHint = VoiceVisualScreenHint(targetId: "message-composer", captureRevision: 4, words: ["bread"], boxes: [bread], display: display)
        let drafted = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises", grounding: draftedHint, modelJSON: draft))
        #expect(drafted.usedModelDraft)
        let draftedAnchor = found(in: drafted, id: "bread-ring")
        #expect(draftedAnchor?.kind == .normalized)
        #expect(draftedAnchor?.targetId == nil)
        #expect(abs((draftedAnchor?.u ?? -1) - u) < 0.000_001)
        let draftedRing = try #require(Self.overlayRing(drafted.overlay))
        #expect(abs(draftedRing.center.x - u * 1280) < 0.001)
        #expect(abs(draftedRing.center.y - v * 720) < 0.001)
    }

    private func kinds(in turn: VoiceVisualExplainTurn) -> Set<VoiceVisualKind> {
        Set(turn.events.flatMap { event in
            event.cue?.ops.compactMap { op -> VoiceVisualKind? in
                if case .upsert(let object) = op { return object.kind }
                return nil
            } ?? []
        })
    }

    private static func overlayRing(_ draw: TalkDraw) -> (center: TalkDraw.Point, radius: Double)? {
        for mark in draw.marks {
            if case .ring(let center, let radius) = mark.shape { return (center, radius) }
        }
        return nil
    }

    private static func overlayArrow(_ draw: TalkDraw) -> (from: TalkDraw.Point, to: TalkDraw.Point)? {
        for mark in draw.marks {
            if case .arrow(let from, let to) = mark.shape { return (from, to) }
        }
        return nil
    }

    private static func overlayInk(_ draw: TalkDraw) -> (first: TalkDraw.Point, second: TalkDraw.Point)? {
        for mark in draw.marks {
            if case .ink(let points) = mark.shape, points.count >= 2 { return (points[0], points[1]) }
        }
        return nil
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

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
        #expect(!shapeKinds(bread.openingOverlay).contains("arrow"))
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
            #expect(!shapeKinds(turn.openingOverlay).contains("arrow"))
            #expect(turn.openingOverlay.marks.count > 1)
            #expect(shapeKinds(turn.overlay).isSuperset(of: ["ring", "arrow", "ink", "card"]))
            #expect(cardOrigins(turn.overlay).count >= 2)
            #expect(Set(cardOrigins(turn.overlay)).count == cardOrigins(turn.overlay).count)
            #expect(arrowIsDistinctFromInk(turn.overlay))
            let parsed = try #require(TalkDrawParser.parse(turn.overlay.json))
            #expect(parsed.marks.count == turn.overlay.marks.count)
            #expect(shapeKinds(parsed) == shapeKinds(turn.overlay))
            let held = turn.scheduledOverlay(at: 5, audioStarts: [0, nil, nil])
            #expect(!shapeKinds(held).contains("arrow"))
            #expect(held.marks.allSatisfy { $0.at == 0 })
            let released = turn.scheduledOverlay(at: 1.2, audioStarts: [0, 1.2, nil])
            #expect(shapeKinds(released).contains("arrow"))
            #expect(!released.marks.contains { $0.at == 2 })
            let finished = turn.scheduledOverlay(at: 4, audioStarts: [0, 1.2, 4])
            #expect(finished.marks.contains { $0.at == 2 })
            let quiet = turn.scheduledOverlay(at: TalkDrawTiming.beatGap * 2)
            #expect(shapeKinds(quiet).isSuperset(of: ["ring", "arrow", "ink", "card"]))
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
        #expect(!shapeKinds(filled.openingOverlay).contains("arrow"))
        #expect(shapeKinds(filled.overlay).isSuperset(of: ["ring", "arrow", "ink", "card"]))
        #expect(filled.overlay.marks.count <= TalkDraw.maxMarks)
        let waiting = ExplainDrawClock.startsForDrawing(recorded: [nil, nil, nil], elapsed: 0.2, speak: true, speechIdle: true)
        #expect(waiting == [0])
        let drawing = ExplainDrawClock.dueSentenceIndexes(maxBeat: 2, elapsed: 0.2, audioStarts: waiting)
        #expect(drawing == [0])
    }

    @Test func aRetiredAudioStartCannotStampTheNextTurn() {
        var ledger = ExplainAudioLedger()
        let retired = ledger.generation
        ledger.beginTurn(count: 3)
        let rejected = ledger.note(index: 0, elapsed: 0.4, generation: retired)
        #expect(rejected == false)
        #expect(ledger.starts.allSatisfy { $0 == nil })
        let accepted = ledger.note(index: 0, elapsed: 0.4, generation: ledger.generation)
        #expect(accepted)
        #expect(ledger.starts[0] == 0.4)
        let badTime = ledger.note(index: 1, elapsed: .nan, generation: ledger.generation)
        #expect(badTime == false)
        #expect(ledger.starts[1] == nil)
        let live = ledger.generation
        ledger.beginTurn(count: 3)
        #expect(ledger.generation != live)
        let late = ledger.note(index: 0, elapsed: 9, generation: live)
        #expect(late == false)
        #expect(ledger.starts.allSatisfy { $0 == nil })
        let held = ExplainDrawClock.dueSentenceIndexes(maxBeat: 2, elapsed: 5, audioStarts: [0, nil, nil])
        #expect(held == [0])
        let afterSpeech = ExplainDrawClock.startsForDrawing(recorded: [0.2, nil, nil], elapsed: 0.2 + TalkDrawTiming.beatGap, speak: true, speechIdle: true)
        #expect(afterSpeech.isEmpty)
        let caughtUp = ExplainDrawClock.dueSentenceIndexes(maxBeat: 2, elapsed: 3, audioStarts: afterSpeech)
        #expect(caughtUp == [0, 1, 2])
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

    private func cardOrigins(_ draw: TalkDraw) -> [String] {
        draw.marks.compactMap { mark in
            if case .card(let origin, _) = mark.shape { return "\(origin.x),\(origin.y)" }
            return nil
        }
    }

    private func arrowIsDistinctFromInk(_ draw: TalkDraw) -> Bool {
        let ink = draw.marks.compactMap { mark -> [TalkDraw.Point]? in
            if case .ink(let points) = mark.shape { return points }
            return nil
        }
        for mark in draw.marks {
            guard case .arrow(let from, let to) = mark.shape else { continue }
            for points in ink {
                guard points.count >= 2 else { continue }
                for index in points.indices.dropLast() {
                    let start = points[index]
                    let end = points[index + 1]
                    if start == from && end == to { return false }
                    if start == to && end == from { return false }
                }
            }
        }
        return draw.marks.contains { if case .arrow = $0.shape { return true }; return false }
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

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
        #expect(kinds(in: turned).isSuperset(of: [.ring, .arrow, .path, .card]))
    }

    @Test func aGeneralExplainDrawsWithSpeechInsteadOfAGuessedGap() throws {
        let bread = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises"))
        let tides = try #require(VoiceVisualExplainRouter.plan(utterance: "what are ocean tides"))
        let spoken = (bread.phrases + tides.phrases).map(\.text).joined(separator: " ")
        #expect(!spoken.lowercased().contains("roadster"))
        #expect(!spoken.lowercased().contains("tesla"))
        #expect(!spoken.contains("Message Zeus"))
        #expect(bread.speaksWhileDrawing)
        #expect(tides.speaksWhileDrawing)
        #expect(bread.phrases[0].text.contains("bread rises"))
        #expect(tides.phrases[0].text.contains("ocean tides"))
        #expect(bread.phrases[0].text != tides.phrases[0].text)
        #expect(bread.events.compactMap(\.cue).allSatisfy { $0.atMs == 0 })
        #expect(kinds(in: bread).isSuperset(of: [.ring, .arrow, .path, .card, .label]))
        #expect(Set(bread.overlay.marks.map(shapeName)).isSuperset(of: ["ring", "arrow", "ink", "card"]))
        #expect(!bread.events.contains { event in
            event.cue?.ops.contains { op in
                if case .upsert(let object) = op {
                    return object.id == VoiceVisualRoadsterFixture.thrustId || object.id == "composer-pill"
                }
                return false
            } ?? false
        })

        let indexes = bread.overlay.marks.map(\.at)
        let hidden = [TimeInterval?](repeating: nil, count: bread.phrases.count)
        let openingBeats = VoiceVisualExplainPlayback.visibleBeats(
            markIndexes: indexes, phraseCount: bread.phrases.count, audioStarts: hidden,
            elapsed: VoiceVisualExplainPlayback.silentGap, speak: true)
        let opening = VoiceVisualExplainPlayback.visibleMarks(bread.overlay, beats: openingBeats)
        #expect(openingBeats == [0])
        #expect(Set(opening.map(shapeName)).isSuperset(of: ["ring", "card"]))
        #expect(opening.count > 1)
        #expect(!opening.map(shapeName).contains("arrow"))
        #expect(!opening.map(shapeName).contains("ink"))
        let silent = VoiceVisualExplainPlayback.visibleBeats(
            markIndexes: indexes, phraseCount: bread.phrases.count, audioStarts: hidden,
            elapsed: VoiceVisualExplainPlayback.silentGap, speak: false)
        #expect(silent == [0, 1])

        let relationStart = VoiceVisualExplainPlayback.silentGap
        let duringRelation = VoiceVisualExplainPlayback.visibleMarks(
            bread.overlay,
            beats: VoiceVisualExplainPlayback.visibleBeats(
                markIndexes: indexes, phraseCount: bread.phrases.count,
                audioStarts: [0.05, relationStart, nil], elapsed: relationStart, speak: true))
        #expect(Set(duringRelation.map(shapeName)).isSuperset(of: ["ring", "arrow", "ink", "card"]))
        #expect(!duringRelation.contains { $0.at == 2 })
        let earlyRelation = VoiceVisualExplainPlayback.visibleMarks(
            bread.overlay,
            beats: VoiceVisualExplainPlayback.visibleBeats(
                markIndexes: indexes, phraseCount: bread.phrases.count,
                audioStarts: [0.05, relationStart, nil], elapsed: relationStart - 0.01, speak: true))
        #expect(!earlyRelation.map(shapeName).contains("arrow"))
        let finished = VoiceVisualExplainPlayback.visibleMarks(
            bread.overlay,
            beats: VoiceVisualExplainPlayback.visibleBeats(
                markIndexes: indexes, phraseCount: bread.phrases.count,
                audioStarts: [0.05, relationStart, relationStart + 0.4],
                elapsed: relationStart + 0.4, speak: true))
        #expect(Set(finished.map(shapeName)) == Set(["ring", "arrow", "ink", "card"]))
        #expect(finished.contains { $0.at == 2 })

        var clocked = try VoiceVisualExplainScheduler.schedule(bread, sampleCounts: [9_600, 4_800, 12_800], generationId: "bread-clock")
        let other = try VoiceVisualExplainScheduler.schedule(bread, sampleCounts: [3_200, 3_200, 3_200], generationId: "bread-other")
        for cue in clocked.events.compactMap(\.cue) {
            let span = try #require(clocked.spans.first { $0.id == cue.phraseId })
            #expect(cue.atMs == clocked.clock.milliseconds(for: span.startSample))
        }
        let relationAt = try #require(clocked.cues(for: "relation").first?.atMs)
        let otherRelation = try #require(other.cues(for: "relation").first?.atMs)
        #expect(relationAt == clocked.clock.milliseconds(for: 9_600))
        #expect(relationAt != 500)
        #expect(relationAt != otherRelation)
        #expect(clocked.timing(for: "subject") == .due(onsetErrorMs: 0))
        #expect(clocked.timing(for: "relation") == .waiting)
        #expect(Set(clocked.visibleMarks().map(\.at)) == Set([0]))
        #expect(!clocked.visibleMarks().map(shapeName).contains("arrow"))

        clocked.clock.advance(samples: 9_600)
        #expect(clocked.timing(for: "relation") == .due(onsetErrorMs: 0))
        #expect(clocked.timing(for: "subject") == .late(latenessMs: 200))
        #expect(Set(clocked.marks(for: "relation").map(shapeName)).isSuperset(of: ["arrow", "ink"]))
        #expect(!clocked.visibleMarks().contains { $0.at == 2 })
        clocked.clock.pause()
        let held = clocked.visibleMarks()
        clocked.clock.advance(samples: 4_800)
        #expect(clocked.visibleMarks() == held)
        clocked.clock.resume()
        clocked.clock.advance(samples: 4_800)
        #expect(clocked.timing(for: "question") == .due(onsetErrorMs: 0))
        #expect(Set(clocked.visibleMarks().map(shapeName)).isSuperset(of: ["ring", "arrow", "ink", "card"]))

        var early = try VoiceVisualExplainScheduler.schedule(bread, sampleCounts: [9_600, 4_800, 12_800], generationId: "bread-cancel")
        early.clock.advance(samples: 9_600)
        early.clock.cancelGeneration()
        #expect(early.timing(for: "subject") == .late(latenessMs: 200))
        #expect(early.timing(for: "relation") == .due(onsetErrorMs: 0))
        #expect(early.timing(for: "question") == .dropped)
        #expect(early.visibleMarks().contains { $0.at == 1 })
        #expect(!early.visibleMarks().contains { $0.at == 2 })
        early.clock.advance(samples: 12_800)
        #expect(!early.visibleMarks().contains { $0.at == 2 })

        let ringOnly = """
        [{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"Yeast lifts dough.","phraseId":"subject"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"textSegment","payload":{"text":"Gas stays in the crumb.","phraseId":"later"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":2,"type":"visualCue","payload":{"cueId":"subject","phraseId":"subject","clock":"turnAudioMs","atMs":20,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"yeast-ring","revision":1,"owner":"assistant","scope":"turn","kind":"ring","anchor":{"kind":"normalized","u":0.4,"v":0.4}}}]}}]
        """
        let thin = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how dough rises", modelJSON: ringOnly))
        #expect(thin.usedModelDraft)
        #expect(thin.speaksWhileDrawing)
        #expect(kinds(in: thin).isSuperset(of: [.ring, .arrow, .path, .card]))
        #expect(!thin.phrases.map(\.text).joined(separator: " ").lowercased().contains("roadster"))
        var thinClock = try VoiceVisualExplainScheduler.schedule(thin, sampleCounts: [9_600, 6_400], generationId: "dough-clock")
        let yeast = try #require(thinClock.cues(for: "subject").first { cue in
            cue.ops.contains { if case .upsert(let object) = $0 { return object.id == "yeast-ring" }; return false }
        })
        #expect(yeast.atMs == 0)
        #expect(yeast.atMs != 20)
        #expect(Set(thinClock.visibleMarks().map(shapeName)) == Set(["ring"]))
        thinClock.clock.advance(samples: 9_600)
        #expect(Set(thinClock.marks(for: "later").map(shapeName)).isSuperset(of: ["arrow", "ink", "card"]))

        let cousins = """
        [{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"The pane is the subject.","phraseId":"subject"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"pane","phraseId":"subject","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"pane-frame","revision":1,"owner":"assistant","scope":"turn","kind":"frame","anchor":{"kind":"normalized","u":0.4,"v":0.4}}}]}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":2,"type":"visualCue","payload":{"cueId":"stroke","phraseId":"subject","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"pane-ink","revision":1,"owner":"assistant","scope":"turn","kind":"underline","points":[{"u":0.2,"v":0.6},{"u":0.6,"v":0.5}]}}]}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":3,"type":"visualCue","payload":{"cueId":"link","phraseId":"subject","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"pane-link","revision":1,"owner":"assistant","scope":"turn","kind":"connector","points":[{"u":0.2,"v":0.6},{"u":0.6,"v":0.5}]}}]}}]
        """
        let framed = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how a pane works", modelJSON: cousins))
        #expect(framed.speaksWhileDrawing)
        #expect(framed.usedModelDraft)
        #expect(!kinds(in: framed).contains(.ring))
        #expect(kinds(in: framed).isSuperset(of: [.frame, .underline, .connector, .card]))
        let framedClock = try VoiceVisualExplainScheduler.schedule(framed, sampleCounts: [8_000], generationId: "pane-clock")
        #expect(Set(framedClock.visibleMarks().map(shapeName)).isSuperset(of: ["ring", "arrow", "ink", "card"]))

        #expect(throws: VoiceVisualFailure.outOfRange("sampleCount")) {
            try VoiceVisualExplainScheduler.schedule(bread, sampleCounts: [9_600, 0, 12_800], generationId: "zero")
        }
        #expect(throws: VoiceVisualFailure.missingField("sampleCount")) {
            try VoiceVisualExplainScheduler.schedule(bread, sampleCounts: [9_600], generationId: "short")
        }
    }

    private func shapeName(_ mark: TalkDraw.Mark) -> String {
        switch mark.shape {
        case .ring: return "ring"
        case .arrow: return "arrow"
        case .ink: return "ink"
        case .card: return "card"
        }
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

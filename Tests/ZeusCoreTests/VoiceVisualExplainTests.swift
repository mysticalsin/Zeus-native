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

    @Test func aNonFixtureExplainSchedulesCuesAndMarksOnThePlaybackClock() throws {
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
        #expect(bread.overlay.marks.count > 1)
        #expect(!bread.events.contains { event in
            event.cue?.ops.contains { op in
                if case .upsert(let object) = op {
                    return object.id == VoiceVisualRoadsterFixture.thrustId || object.id == "composer-pill"
                }
                return false
            } ?? false
        })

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
        #expect(Set(clocked.visibleMarks().map(\.at)) == [0])
        #expect(Set(clocked.visibleMarks().map(shapeName)).isSuperset(of: ["ring"]))
        #expect(!clocked.visibleMarks().map(shapeName).contains("arrow"))
        #expect(!clocked.visibleMarks().map(shapeName).contains("ink"))

        clocked.clock.advance(samples: 9_600)
        #expect(clocked.timing(for: "relation") == .due(onsetErrorMs: 0))
        #expect(clocked.timing(for: "subject") == .late(latenessMs: 200))
        #expect(Set(clocked.visibleMarks().map(\.at)) == [0, 1])
        #expect(Set(clocked.marks(for: "relation").map(shapeName)).isSuperset(of: ["arrow", "ink"]))
        #expect(!clocked.visibleMarks().contains { $0.at == 2 })

        clocked.clock.pause()
        let held = clocked.visibleMarks()
        clocked.clock.advance(samples: 4_800)
        #expect(clocked.visibleMarks() == held)
        #expect(clocked.timing(for: "question") == .waiting)
        clocked.clock.resume()
        clocked.clock.advance(samples: 4_800)
        #expect(clocked.timing(for: "question") == .due(onsetErrorMs: 0))
        #expect(Set(clocked.visibleMarks().map(shapeName)).isSuperset(of: ["ring", "arrow", "ink", "card"]))
        #expect(clocked.visibleMarks().contains { $0.at == 2 })

        var early = try VoiceVisualExplainScheduler.schedule(bread, sampleCounts: [9_600, 4_800, 12_800], generationId: "bread-cancel")
        early.clock.advance(samples: 9_600)
        early.clock.cancelGeneration()
        #expect(early.timing(for: "question") == .dropped)
        #expect(early.visibleMarks().contains { $0.at == 1 })
        #expect(!early.visibleMarks().contains { $0.at == 2 })
        early.clock.advance(samples: 12_800)
        #expect(!early.visibleMarks().contains { $0.at == 2 })

        var tideClock = try VoiceVisualExplainScheduler.schedule(tides, sampleCounts: [4_000, 4_000, 4_000], generationId: "tide-clock")
        #expect(tideClock.phrases[0].text.contains("ocean tides"))
        #expect(tideClock.cues(for: "relation").first?.atMs == tideClock.clock.milliseconds(for: 4_000))
        tideClock.clock.advance(samples: 4_000)
        #expect(tideClock.timing(for: "relation") == .due(onsetErrorMs: 0))
        #expect(Set(tideClock.marks(for: "relation").map(shapeName)).isSuperset(of: ["arrow", "ink"]))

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
        #expect(yeast.atMs == thinClock.clock.milliseconds(for: 0))
        #expect(yeast.atMs != 20)
        #expect(Set(thinClock.visibleMarks().map(shapeName)) == ["ring"])
        thinClock.clock.advance(samples: 9_600)
        #expect(thinClock.timing(for: "later") == .due(onsetErrorMs: 0))
        #expect(Set(thinClock.marks(for: "later").map(shapeName)).isSuperset(of: ["arrow", "ink", "card"]))
        #expect(Set(thinClock.visibleMarks().map(shapeName)).isSuperset(of: ["ring", "arrow", "ink", "card"]))

        #expect(throws: VoiceVisualFailure.outOfRange("sampleCount")) {
            try VoiceVisualExplainScheduler.schedule(bread, sampleCounts: [9_600, 0, 12_800], generationId: "zero")
        }
        #expect(throws: VoiceVisualFailure.missingField("sampleCount")) {
            try VoiceVisualExplainScheduler.schedule(bread, sampleCounts: [9_600], generationId: "short")
        }
    }

    @Test func generalExplainRevealsMarksOnPhraseAudioStartAndHonorsCousinKinds() throws {
        let bread = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how sourdough bread rises"))
        let indexes = Array(Set(bread.overlay.marks.map(\.at))).sorted()
        let relationStart = 1.4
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

        var early = try VoiceVisualExplainScheduler.schedule(bread, sampleCounts: [9_600, 4_800, 12_800], generationId: "bread-cancel")
        early.clock.advance(samples: 9_600)
        early.clock.cancelGeneration()
        #expect(early.timing(for: "subject") == .late(latenessMs: 200))
        #expect(early.timing(for: "relation") == .due(onsetErrorMs: 0))
        #expect(early.timing(for: "question") == .dropped)

        let cousins = """
        [{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"The pane is the subject.","phraseId":"subject"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"pane","phraseId":"subject","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"pane-frame","revision":1,"owner":"assistant","scope":"turn","kind":"frame","anchor":{"kind":"normalized","u":0.4,"v":0.4}}}]}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":2,"type":"visualCue","payload":{"cueId":"stroke","phraseId":"subject","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"pane-ink","revision":1,"owner":"assistant","scope":"turn","kind":"underline","points":[{"u":0.2,"v":0.6},{"u":0.6,"v":0.5}]}}]}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":3,"type":"visualCue","payload":{"cueId":"link","phraseId":"subject","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"pane-link","revision":1,"owner":"assistant","scope":"turn","kind":"connector","points":[{"u":0.2,"v":0.6},{"u":0.6,"v":0.5}]}}]}}]
        """
        let framed = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how a pane works", modelJSON: cousins))
        #expect(framed.speaksWhileDrawing)
        #expect(framed.usedModelDraft)
        #expect(!kinds(in: framed).contains(.ring))
        #expect(kinds(in: framed).isSuperset(of: [.frame, .underline, .connector, .card]))
    }

    @Test func aGrantedOCRWordSeatsTheExplainRingOnThatWord() throws {
        let line = "how magnets don\u{2019}t"
        let spans = VoiceVisualExplainRouter.wordSpans(in: line)
        #expect(spans.map(\.text) == ["how", "magnets", "don\u{2019}t"])
        #expect(spans[0].utf16Start == 0 && spans[0].utf16End == 3)
        #expect(spans[1].utf16Start == 4 && spans[1].utf16End == 11)
        #expect(spans[2].utf16Start == 12 && spans[2].utf16End == 17)
        let magnets = try #require(spans.first { $0.text == "magnets" })
        let slice = try #require(VoiceVisualExplainRouter.wordSlice(magnets, in: line, minX: 0, minY: 10, width: 170, height: 20))
        #expect(abs(slice.minX - 40) < 0.001)
        #expect(abs(slice.width - 70) < 0.001)
        #expect(slice.minY == 10 && slice.height == 20)

        let display = VoiceVisualDisplayBox(minX: 0, minY: 0, width: 1000, height: 500)
        let boxes = [
            VoiceVisualWordBox(text: "how magnets work", minX: 0, minY: 0, width: 800, height: 400),
            VoiceVisualWordBox(text: "how", minX: 40, minY: 200, width: 40, height: 50),
            VoiceVisualWordBox(text: "magnets", minX: 200, minY: 40, width: 100, height: 50),
            VoiceVisualWordBox(text: "magnets", minX: 200, minY: 200, width: 100, height: 50),
            VoiceVisualWordBox(text: "work", minX: 400, minY: 200, width: 80, height: 50),
            VoiceVisualWordBox(text: "magnets", minX: 5000, minY: 200, width: 100, height: 50),
            VoiceVisualWordBox(text: "change password", minX: 200, minY: 200, width: 120, height: 40),
        ]
        let seated = try #require(VoiceVisualExplainRouter.plan(
            utterance: "explain how magnets work",
            grounding: VoiceVisualScreenHint(boxes: boxes, display: display)))
        #expect(seated.phrases[0].text == "You asked about how magnets work. The ring is on that word.")
        let ring = try #require(overlayRing(in: seated))
        #expect(abs(ring.x - 320) < 0.001)
        #expect(abs(ring.y - 396) < 0.001)
        #expect(abs(ring.radius - 70) < 0.001)
        let anchor = try #require(found(in: seated, id: "subject-ring"))
        #expect(anchor.kind == .normalized)
        #expect(abs((anchor.u ?? -1) - 0.25) < 0.001)
        #expect(abs((anchor.v ?? -1) - 0.55) < 0.001)
        let arrow = try #require(overlayArrow(in: seated))
        #expect(abs(arrow.toX - 320) < 0.001)
        #expect(abs(arrow.toY - 396) < 0.001)
        let ink = try #require(overlayInk(in: seated))
        #expect(abs(ink.y - 432) < 0.001)
        #expect(abs(ink.left - 256) < 0.001)
        #expect(abs(ink.right - 384) < 0.001)
        let label = try #require(seated.overlay.marks.first { mark in
            if case .card(_, let text) = mark.shape { return text == "how magnets work" }
            return false
        })
        if case .card(let origin, _) = label.shape {
            #expect(abs(origin.x - 320) < 0.001)
            #expect(abs(origin.y - 331.2) < 0.001)
        }

        let lineOnly = try #require(VoiceVisualExplainRouter.plan(
            utterance: "explain how magnets work",
            grounding: VoiceVisualScreenHint(boxes: [
                VoiceVisualWordBox(text: "how magnets work", minX: 0, minY: 0, width: 200, height: 100),
            ], display: display)))
        let lineRing = try #require(overlayRing(in: lineOnly))
        #expect(abs(lineRing.x - 128) < 0.001)
        #expect(abs(lineRing.y - 648) < 0.001)
        #expect(abs(lineRing.radius - 134) < 0.001)

        let left = try #require(VoiceVisualExplainRouter.plan(
            utterance: "explain magnets",
            grounding: VoiceVisualScreenHint(boxes: [
                VoiceVisualWordBox(text: "magnets", minX: 600, minY: 300, width: 40, height: 20),
                VoiceVisualWordBox(text: "magnets", minX: 100, minY: 300, width: 40, height: 20),
            ], display: display)))
        let leftRing = try #require(overlayRing(in: left))
        #expect(abs(leftRing.x - 153.6) < 0.001)
        #expect(abs(leftRing.y - 273.6) < 0.001)

        let shifted = VoiceVisualDisplayBox(minX: -1920, minY: 0, width: 1920, height: 1080)
        let shiftedWord = VoiceVisualWordBox(text: "magnets", minX: -1000, minY: 400, width: 100, height: 20)
        let negative = try #require(VoiceVisualExplainRouter.plan(
            utterance: "explain magnets",
            grounding: VoiceVisualScreenHint(boxes: [shiftedWord], display: shifted)))
        let negativeRing = try #require(overlayRing(in: negative))
        let centerX = shiftedWord.minX + shiftedWord.width / 2
        let centerY = shiftedWord.minY + shiftedWord.height / 2
        let u = (centerX - shifted.minX) / shifted.width
        let v = ((shifted.minY + shifted.height) - centerY) / shifted.height
        #expect(abs(negativeRing.x - u * 1280) < 0.001)
        #expect(abs(negativeRing.y - v * 720) < 0.001)

        let huge = try #require(VoiceVisualExplainRouter.plan(
            utterance: "explain magnets",
            grounding: VoiceVisualScreenHint(boxes: [
                VoiceVisualWordBox(text: "magnets", minX: 0, minY: 0, width: 1000, height: 500),
            ], display: display)))
        #expect(abs((overlayRing(in: huge)?.radius ?? 0) - TalkDraw.maxRingRadius) < 0.001)

        let sketch = TalkDraw.Point(x: 0.34 * 1280, y: 0.46 * 720)
        let wordsOnly = try #require(VoiceVisualExplainRouter.plan(
            utterance: "explain how magnets work",
            grounding: VoiceVisualScreenHint(words: ["magnets"])))
        #expect(wordsOnly.phrases[0].text.contains("A matching word is on the screen."))
        #expect(!wordsOnly.phrases[0].text.contains("The ring is on that word."))
        let wordsRing = try #require(overlayRing(in: wordsOnly))
        #expect(abs(wordsRing.x - sketch.x) < 0.001)
        #expect(abs(wordsRing.y - sketch.y) < 0.001)
        #expect(abs(wordsRing.radius - 28) < 0.001)

        for secret in ["explain api key", "explain card number", "explain the security code", "explain verification code"] {
            let parts = secret.split(separator: " ").map(String.init).filter { !["explain", "the"].contains($0) }
            var secretBoxes = parts.map { VoiceVisualWordBox(text: $0, minX: 200, minY: 200, width: 80, height: 40) }
            secretBoxes.append(VoiceVisualWordBox(text: parts.joined(separator: " "), minX: 180, minY: 180, width: 240, height: 60))
            let stayed = try #require(VoiceVisualExplainRouter.plan(
                utterance: secret,
                grounding: VoiceVisualScreenHint(boxes: secretBoxes, display: display)))
            #expect(!stayed.phrases[0].text.contains("The ring is on that word."))
            let stayedRing = try #require(overlayRing(in: stayed))
            #expect(abs(stayedRing.x - sketch.x) < 0.001)
            #expect(abs(stayedRing.y - sketch.y) < 0.001)
            #expect(abs(stayedRing.radius - 28) < 0.001)
        }

        for hint in [
            VoiceVisualScreenHint(boxes: boxes, display: nil),
            VoiceVisualScreenHint(boxes: [], display: display),
            VoiceVisualScreenHint(boxes: [
                VoiceVisualWordBox(text: "change password", minX: 200, minY: 200, width: 100, height: 40),
            ], display: display),
            VoiceVisualScreenHint(boxes: [
                VoiceVisualWordBox(text: "magnets", minX: 5000, minY: 200, width: 100, height: 40),
            ], display: display),
            VoiceVisualScreenHint(boxes: boxes, display: VoiceVisualDisplayBox(minX: 0, minY: 0, width: .nan, height: 500)),
        ] {
            let stayed = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how magnets work", grounding: hint))
            #expect(!stayed.phrases[0].text.contains("The ring is on that word."))
            let stayedRing = try #require(overlayRing(in: stayed))
            #expect(abs(stayedRing.x - sketch.x) < 0.001)
            #expect(abs(stayedRing.y - sketch.y) < 0.001)
            #expect(abs(stayedRing.radius - 28) < 0.001)
        }

        let draft = """
        [{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"Magnets align.","phraseId":"subject"}},{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"subject","phraseId":"subject","clock":"turnAudioMs","atMs":0,"durationMs":300,"ops":[{"op":"upsert","object":{"id":"magnet-ring","revision":1,"owner":"assistant","scope":"turn","kind":"ring","anchor":{"kind":"target","targetId":"invented","captureRevision":999}}}]}}]
        """
        let drafted = try #require(VoiceVisualExplainRouter.plan(
            utterance: "explain magnets",
            grounding: VoiceVisualScreenHint(targetId: "message-composer", captureRevision: 4, boxes: [
                VoiceVisualWordBox(text: "how magnets work", minX: 0, minY: 0, width: 800, height: 400),
                VoiceVisualWordBox(text: "magnets", minX: 200, minY: 200, width: 100, height: 50),
            ], display: display),
            modelJSON: draft))
        #expect(drafted.usedModelDraft)
        #expect(drafted.phrases.contains { $0.text == "Magnets align." })
        let bound = try #require(found(in: drafted, id: "magnet-ring"))
        #expect(bound.kind == .normalized)
        #expect(bound.targetId == nil)
        #expect(abs((bound.u ?? -1) - 0.25) < 0.001)
        #expect(abs((bound.v ?? -1) - 0.55) < 0.001)
        let draftedRing = try #require(overlayRing(in: drafted))
        #expect(abs(draftedRing.x - 320) < 0.001)
        #expect(abs(draftedRing.y - 396) < 0.001)
        #expect(abs(draftedRing.radius - 70) < 0.001)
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

    private func overlayRing(in turn: VoiceVisualExplainTurn) -> (x: Double, y: Double, radius: Double)? {
        for mark in turn.overlay.marks {
            if case .ring(let center, let radius) = mark.shape {
                return (center.x, center.y, radius)
            }
        }
        return nil
    }

    private func overlayArrow(in turn: VoiceVisualExplainTurn) -> (toX: Double, toY: Double)? {
        for mark in turn.overlay.marks {
            if case .arrow(_, let to) = mark.shape { return (to.x, to.y) }
        }
        return nil
    }

    private func overlayInk(in turn: VoiceVisualExplainTurn) -> (left: Double, right: Double, y: Double)? {
        for mark in turn.overlay.marks {
            if case .ink(let points) = mark.shape, let first = points.first, let last = points.last {
                return (first.x, last.x, first.y)
            }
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

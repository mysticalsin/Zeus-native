import Foundation
import Testing
@testable import ZeusCore

@Suite struct VoiceVisualFixtureTests {
    @Test func everyEventTypeIsCodableAndApprovalDoesNotDraw() throws {
        let samples: [(VoiceVisualEventType, String)] = [
            (.turnStart, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"turnStart"}"#),
            (.transcriptPartial, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"transcriptPartial","payload":{"text":"how could it"}}"#),
            (.transcriptFinal, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"transcriptFinal","payload":{"text":"how could a roadster appear to fly"}}"#),
            (.textSegment, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"textSegment","payload":{"text":"A ramp jump is not hover.","phraseId":"ramp-jump"}}"#),
            (.visualPlan, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"visualPlan","payload":{"text":"car, ramp, arc","phraseId":"question"}}"#),
            (.groundedTarget, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"groundedTarget","payload":{"targetId":"message-composer","captureRevision":7}}"#),
            (.audioMetadata, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"audioMetadata","payload":{"phraseId":"question","sampleRate":16000,"sampleCount":8000}}"#),
            (.audioReference, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"audioReference","payload":{"assetId":"phrase-question"}}"#),
            (.alignment, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"alignment","payload":{"phraseId":"question","startSample":0,"sampleCount":8000}}"#),
            (.assetStatus, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"assetStatus","payload":{"assetId":"approved-photo","status":"ready"}}"#),
            (.approvalState, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"approvalState","payload":{"state":"proposed"}}"#),
            (.recoverableError, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"recoverableError","payload":{"code":"schema"}}"#),
            (.cancellation, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"cancellation","payload":{"reason":"barge-in"}}"#),
            (.completion, #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"completion"}"#),
        ]
        #expect(samples.count == VoiceVisualEventType.allCases.count - 1)
        for (type, json) in samples {
            let event = try JSONDecoder().decode(VoiceVisualEvent.self, from: Data(json.utf8))
            #expect(event.type == type)
            let again = try JSONDecoder().decode(VoiceVisualEvent.self, from: try JSONEncoder().encode(event))
            #expect(again == event)
            let scene = try VoiceVisualSceneReducer.apply(event, to: VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1"))
            #expect(scene.objects.isEmpty)
        }
        #expect(VoiceVisualSchema.audioEncoding == "pcm-s16le-mono")
        #expect(VoiceVisualSchema.credentialsInAppBundle == false)
        #expect(VoiceVisualSchema.migration == "reject-unknown-version")
        #expect(throws: VoiceVisualFailure.outOfRange("state")) {
            try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"approvalState","payload":{"state":"confirmed"}}"#)
        }
    }

    @Test func everyKindRoundTripsAndAChartWithoutProvenanceIsRefused() throws {
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        for (index, kind) in VoiceVisualKind.allCases.enumerated() {
            let event = VoiceVisualKindCatalog.event(VoiceVisualKindCatalog.sample(kind), sequence: index)
            let again = try VoiceVisualDecoder.event(from: VoiceVisualEncoder.json(event))
            #expect(again == event)
            scene = try VoiceVisualSceneReducer.apply(again, to: scene)
            #expect(scene.objects[kind.rawValue]?.kind == kind)
        }
        #expect(throws: VoiceVisualFailure.missingField("provenance")) {
            try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":{"id":"chart","revision":1,"owner":"assistant","scope":"turn","kind":"chart","values":[1],"units":"m"}}]}}"#)
        }
    }

    @Test func aGapInsideTheWindowWaitsAndAWiderGapAsksForASnapshot() throws {
        var window = VoiceVisualReorderWindow()
        let first = VoiceVisualKindCatalog.event(VoiceVisualKindCatalog.sample(.point), sequence: 0)
        let second = VoiceVisualKindCatalog.event(VoiceVisualKindCatalog.sample(.ring), sequence: 1)
        #expect(try window.push(second) == .waiting)
        #expect(try window.push(first) == .ready([first, second]))
        let far = VoiceVisualKindCatalog.event(VoiceVisualKindCatalog.sample(.card), sequence: 2 + VoiceVisualLimits.reorderCapacity)
        #expect(try window.push(far) == .needsSnapshot)
        #expect(window.nextSequence == 2)
    }

    @Test func theComposerOutlineHugsCallerBoundsAndDoesNotSend() throws {
        let grounding = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 7, x: -1200, y: 40, width: 420, height: 52, cornerRadiusPt: 16)
        let outline = try VoiceVisualComposerFixture.outline(grounding: grounding, displayWidth: 1440, displayHeight: 900, originX: -1920, originY: 0, atMs: 1200)
        #expect(outline.passiveClickThrough)
        #expect(outline.sendsMessage == false)
        #expect(outline.stroke == "#E34242")
        #expect(outline.cornerRadiusPt == 16)
        #expect(outline.offsetPt == 2)
        let deviation = VoiceVisualComposerFixture.edgeDeviationPt()
        #expect(deviation.median <= 3)
        #expect(deviation.max <= 6)
        #expect(abs(outline.cornerRadiusPt - grounding.cornerRadiusPt) <= 4)
        let event = try #require(outline.events.first)
        #expect(event.cue?.atMs == 1200)
        #expect(event.cue?.ops.contains { if case .upsert(let object) = $0 { return object.anchor?.targetId == "message-composer" && object.anchor?.captureRevision == 7 }; return false } == true)
        let decoded = try VoiceVisualDecoder.event(from: VoiceVisualEncoder.json(event))
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        scene = try VoiceVisualSceneReducer.apply(decoded, to: scene)
        #expect(scene.objects["composer-pill"]?.text == "Message Zeus")
        #expect(scene.objects["composer-frame"]?.motion?.name == "reveal")
        let tight = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 10, y: 4, width: 200, height: 40, cornerRadiusPt: 12)
        let moved = try VoiceVisualComposerFixture.outline(grounding: tight, displayWidth: 800, displayHeight: 600)
        #expect(moved.pillV > (4 + 40) / 600)
    }

    @Test func theRoadsterHookKeepsTheJumpAndOnlyScalesTheThrustArrow() throws {
        let events = try VoiceVisualRoadsterFixture.events()
        #expect(events.count == 7)
        #expect(events.map { $0.cue?.phraseId } == VoiceVisualRoadsterFixture.phrases.map(\.id))
        let spoken = VoiceVisualRoadsterFixture.phrases.map(\.text).joined(separator: " ")
        #expect(spoken.contains("hypothetical hover"))
        #expect(spoken.contains("does not prove"))
        #expect(!spoken.lowercased().contains("already hovers"))
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        for event in events {
            let decoded = try VoiceVisualDecoder.event(from: VoiceVisualEncoder.json(event))
            scene = try VoiceVisualSceneReducer.apply(decoded, to: scene)
        }
        let before = scene.objects
        #expect(before["car"]?.kind == .box)
        #expect(before["ground"]?.kind == .path)
        #expect(before["ramp-jump"]?.text == "ramp jump")
        #expect(before["hover-card"]?.text == "hypothetical hover")
        #expect(before[VoiceVisualRoadsterFixture.thrustId]?.kind == .arrow)
        let follow = VoiceVisualRoadsterFixture.enlargeThrust(sequence: events.count)
        scene = try VoiceVisualSceneReducer.apply(follow, to: scene)
        #expect(scene.objects[VoiceVisualRoadsterFixture.thrustId]?.motion?.name == "scale")
        #expect(scene.objects[VoiceVisualRoadsterFixture.thrustId]?.motion?.scale == 1.6)
        #expect(scene.objects["car"] == before["car"])
        #expect(scene.objects["hover-card"] == before["hover-card"])
        #expect(scene.objects["ramp-jump"] == before["ramp-jump"])
    }

    @Test func shapesArrowsInkAndStickiesLandOnClearGlass() throws {
        let marks = glassMarks()
        #expect(ClearGlassBoard.clickThrough)
        #expect(ClearGlassBoard.performsAction == false)
        #expect(ClearGlassBoard.surface == "clearGlass")
        let snapped = try ClearGlassBoard.events(marks, sessionId: "s1", turnId: "t1", generationId: "g1", reduceMotion: true)
        #expect(snapped.count == 4)
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        for event in snapped {
            let decoded = try VoiceVisualDecoder.event(from: VoiceVisualEncoder.json(event))
            #expect(decoded == event)
            #expect(decoded.cue?.durationMs == 0)
            scene = try VoiceVisualSceneReducer.apply(decoded, to: scene)
        }
        let shape = try #require(scene.objects["box"])
        let arrow = try #require(scene.objects["thrust"])
        let ink = try #require(scene.objects["stroke"])
        let sticky = try #require(scene.objects["note"])
        #expect(shape.kind == .shape && shape.shape == "rounded" && shape.text == "Frame")
        #expect(shape.points == [VoiceVisualPoint(u: 0.1, v: 0.2), VoiceVisualPoint(u: 0.4, v: 0.35)])
        #expect(arrow.kind == .arrow && arrow.points?.count == 2)
        #expect(ink.kind == .ink && ink.points?.count == 3)
        #expect(sticky.kind == .sticky && sticky.text == "Check the glass" && sticky.accessibleDescription == "Check the glass")
        for object in [shape, arrow, ink, sticky] {
            #expect(object.style?.surface == ClearGlassBoard.surface)
            #expect(object.style?.opacity == ClearGlassBoard.opacity)
            #expect(object.owner == .assistant)
            #expect(object.motion?.name == "reveal" && object.motion?.durationMs == 0)
        }
        #expect(shape.zOrder < arrow.zOrder && arrow.zOrder < ink.zOrder && ink.zOrder < sticky.zOrder)
        let moving = try ClearGlassBoard.events(marks, sessionId: "s1", turnId: "t1", generationId: "g1", reduceMotion: false)
        #expect(moving[0].cue?.durationMs == ClearGlassBoard.revealMs)
    }

    @Test func aBrokenGlassMarkDoesNotEnterTheScene() throws {
        let session = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        #expect(session.objects.isEmpty)
        let at = VoiceVisualPoint(u: 0.2, v: 0.2)
        #expect(throws: VoiceVisualFailure.missingField("text")) {
            try ClearGlassBoard.events([.sticky(id: "note", at: at, text: "")], sessionId: "s1", turnId: "t1", generationId: "g1", reduceMotion: true)
        }
        #expect(throws: VoiceVisualFailure.missingField("points")) {
            try ClearGlassBoard.events([.ink(id: "stroke", points: [at])], sessionId: "s1", turnId: "t1", generationId: "g1", reduceMotion: true)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("shape")) {
            try ClearGlassBoard.events([.shape(id: "box", family: "triangle", from: at, to: VoiceVisualPoint(u: 0.4, v: 0.4), label: nil)], sessionId: "s1", turnId: "t1", generationId: "g1", reduceMotion: true)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("shape")) {
            try ClearGlassBoard.events([.shape(id: "box", family: "rect", from: at, to: at, label: nil)], sessionId: "s1", turnId: "t1", generationId: "g1", reduceMotion: true)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("point")) {
            try ClearGlassBoard.events([.arrow(id: "thrust", from: at, to: VoiceVisualPoint(u: 1.2, v: 0.2))], sessionId: "s1", turnId: "t1", generationId: "g1", reduceMotion: true)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("arrow")) {
            try ClearGlassBoard.events([.arrow(id: "thrust", from: at, to: at)], sessionId: "s1", turnId: "t1", generationId: "g1", reduceMotion: true)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("id")) {
            try ClearGlassBoard.events([
                .sticky(id: "note", at: at, text: "One"),
                .sticky(id: "note", at: VoiceVisualPoint(u: 0.5, v: 0.5), text: "Two"),
            ], sessionId: "s1", turnId: "t1", generationId: "g1", reduceMotion: true)
        }
        #expect(throws: VoiceVisualFailure.oversized("marks")) {
            let extra = (0..<ClearGlassBoard.maxMarks + 1).map { index in
                ClearGlassMark.sticky(id: "n\(index)", at: VoiceVisualPoint(u: 0.1, v: Double(index) / 20), text: "Note")
            }
            _ = try ClearGlassBoard.events(extra, sessionId: "s1", turnId: "t1", generationId: "g1", reduceMotion: true)
        }
        #expect(throws: VoiceVisualFailure.executableContent) {
            try ClearGlassBoard.events([.sticky(id: "note", at: at, text: "see https://example.com")], sessionId: "s1", turnId: "t1", generationId: "g1", reduceMotion: true)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("shape")) {
            try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":{"id":"card","revision":1,"owner":"assistant","scope":"turn","kind":"card","text":"Hi","shape":"rect"}}]}}"#)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("surface")) {
            try VoiceVisualDecoder.event(from: ##"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":{"id":"card","revision":1,"owner":"assistant","scope":"turn","kind":"card","text":"Hi","style":{"stroke":"#F7F4EE","strokeWidthPt":1.25,"cornerRadiusPt":16,"opacity":0.25,"surface":"frosted"}}}]}}"##)
        }
        #expect(throws: VoiceVisualFailure.unknownKind) {
            try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":{"id":"board","revision":1,"owner":"assistant","scope":"turn","kind":"whiteboard"}}]}}"#)
        }
        #expect(session.objects.isEmpty)
    }

    private func glassMarks() -> [ClearGlassMark] {
        [
            .shape(id: "box", family: "rounded", from: VoiceVisualPoint(u: 0.4, v: 0.35), to: VoiceVisualPoint(u: 0.1, v: 0.2), label: "Frame"),
            .arrow(id: "thrust", from: VoiceVisualPoint(u: 0.4, v: 0.35), to: VoiceVisualPoint(u: 0.7, v: 0.2)),
            .ink(id: "stroke", points: [VoiceVisualPoint(u: 0.15, v: 0.6), VoiceVisualPoint(u: 0.4, v: 0.55), VoiceVisualPoint(u: 0.62, v: 0.7)]),
            .sticky(id: "note", at: VoiceVisualPoint(u: 0.72, v: 0.62), text: "Check the glass"),
        ]
    }
}

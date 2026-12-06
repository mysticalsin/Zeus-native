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
        #expect(VoiceVisualComposerFixture.authorizeClick == false)
        #expect(outline.stroke == "#E34242")
        #expect(outline.cornerRadiusPt == 16)
        #expect(outline.strokeCornerRadiusPt == 18)
        #expect(outline.offsetPt == 2)
        let deviation = outline.edge
        #expect(abs(deviation.medianGapPt - 2) < 0.001)
        #expect(abs(deviation.maxGapPt - 2) < 0.001)
        #expect(deviation.medianGapPt <= 3)
        #expect(deviation.maxGapPt <= 6)
        #expect(deviation.medianErrorPt <= 3)
        #expect(deviation.maxErrorPt <= 6)
        #expect(abs(outline.strokeCornerRadiusPt - grounding.cornerRadiusPt) <= 4)
        let event = try #require(outline.events.first)
        #expect(event.cue?.atMs == 1200)
        #expect(event.cue?.ops.contains { if case .upsert(let object) = $0 { return object.anchor?.targetId == "message-composer" && object.anchor?.captureRevision == 7 }; return false } == true)
        let decoded = try VoiceVisualDecoder.event(from: VoiceVisualEncoder.json(event))
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        scene = try VoiceVisualSceneReducer.apply(decoded, to: scene)
        #expect(scene.objects["composer-pill"]?.text == "Message Zeus")
        #expect(scene.objects["composer-pill"]?.accessibleDescription == "Message Zeus")
        #expect(scene.objects["composer-frame"]?.motion?.name == "reveal")
        #expect(scene.objects["composer-frame"]?.motion?.durationMs == 400)
        #expect(scene.objects["composer-frame"]?.points?.count == 4)
        #expect(scene.objects["composer-frame"]?.style?.cornerRadiusPt == outline.strokeCornerRadiusPt)
        let tight = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 10, y: 4, width: 200, height: 40, cornerRadiusPt: 12)
        let moved = try VoiceVisualComposerFixture.outline(grounding: tight, displayWidth: 800, displayHeight: 600)
        #expect(moved.pillV > (4 + 40) / 600)
        let touching = VoiceVisualComposerBox(x: tight.x, y: tight.y + tight.height, width: tight.width, height: 12, cornerRadiusPt: 6)
        let field = VoiceVisualComposerBox(x: tight.x, y: tight.y, width: tight.width, height: tight.height, cornerRadiusPt: tight.cornerRadiusPt)
        #expect(VoiceVisualComposerFixture.covers(touching, field) == false)
        var overlap = touching
        overlap.y -= 1
        #expect(VoiceVisualComposerFixture.covers(overlap, field))
    }

    @Test func aComposerClickPassesThroughAndDoesNotSend() throws {
        let grounding = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 7, x: -1200, y: 40, width: 420, height: 52, cornerRadiusPt: 16)
        let outline = try VoiceVisualComposerFixture.outline(grounding: grounding, displayWidth: 1440, displayHeight: 900, originX: -1920, originY: 0, atMs: 1200)
        let draft = VoiceVisualComposerDraft(text: "keep this")
        let field = (x: outline.field.x + outline.field.width / 2, y: outline.field.y + outline.field.height / 2)
        let stroke = (x: outline.centerline.x + outline.centerline.width / 2, y: outline.centerline.y)
        let pill = (x: outline.pill.x + outline.pill.width / 2, y: outline.pill.y + outline.pill.height / 2)
        let corner = (x: outline.field.x, y: outline.field.y)
        let outside = (x: 8.0, y: 8.0)
        let samples: [(x: Double, y: Double)] = [field, stroke, pill, corner, outside]
        for point in samples {
            let hit = VoiceVisualComposerFixture.click(outline, at: point, draft: draft)
            #expect(hit.capturesPointer == false)
            #expect(hit.sendsMessage == false)
            #expect(hit.draft == draft)
        }
        #expect(VoiceVisualComposerFixture.click(outline, at: field, draft: draft).region == .field)
        #expect(VoiceVisualComposerFixture.click(outline, at: field, draft: draft).reachesComposer)
        #expect(VoiceVisualComposerFixture.click(outline, at: stroke, draft: draft).region == .stroke)
        #expect(VoiceVisualComposerFixture.click(outline, at: stroke, draft: draft).reachesComposer == false)
        #expect(VoiceVisualComposerFixture.click(outline, at: pill, draft: draft).region == .pill)
        #expect(VoiceVisualComposerFixture.click(outline, at: pill, draft: draft).reachesComposer == false)
        #expect(VoiceVisualComposerFixture.click(outline, at: corner, draft: draft).region != .field)
        #expect(VoiceVisualComposerFixture.click(outline, at: corner, draft: draft).reachesComposer == false)
        #expect(VoiceVisualComposerFixture.click(outline, at: outside, draft: draft).region == .outside)
        let quiet = VoiceVisualComposerFixture.click(outline, at: (x: .nan, y: 1), draft: draft)
        #expect(quiet.region == .outside && quiet.sendsMessage == false && quiet.draft == draft)
        let missing = try VoiceVisualComposerFixture.presented(grounding: nil, displayWidth: 1440, displayHeight: 900)
        #expect(missing == nil)
        let absent = VoiceVisualComposerFixture.click(missing, at: field, draft: draft)
        #expect(absent.sendsMessage == false && absent.reachesComposer == false && absent.draft == draft)
        let still = try VoiceVisualComposerFixture.outline(grounding: grounding, displayWidth: 1440, displayHeight: 900, originX: -1920, originY: 0, reduceMotion: true)
        let stillEvent = try #require(still.events.first)
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        scene = try VoiceVisualSceneReducer.apply(try VoiceVisualDecoder.event(from: VoiceVisualEncoder.json(stillEvent)), to: scene)
        #expect(scene.objects["composer-frame"]?.motion?.name == "reveal")
        #expect(scene.objects["composer-frame"]?.motion?.durationMs == 0)
        #expect(scene.objects["composer-pill"]?.motion?.durationMs == 0)
        let narrow = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 2, x: 8, y: 80, width: 60, height: 36, cornerRadiusPt: 8)
        let shortened = try VoiceVisualComposerFixture.outline(grounding: narrow, displayWidth: 90, displayHeight: 400)
        #expect(shortened.pillText == "Message")
        #expect(shortened.events.first?.cue?.ops.contains { if case .upsert(let object) = $0 { return object.id == "composer-pill" && object.accessibleDescription == "Message Zeus" }; return false } == true)
        #expect(VoiceVisualComposerFixture.covers(shortened.pill, shortened.field) == false)
    }

    @Test func anOutlineThatLeavesTheDisplayIsRefused() throws {
        let offscreen = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 0, y: 40, width: 200, height: 40, cornerRadiusPt: 8)
        #expect(throws: VoiceVisualFailure.outOfRange("stroke")) {
            try VoiceVisualComposerFixture.outline(grounding: offscreen, displayWidth: 800, displayHeight: 600)
        }
        let crowded = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 20, y: 4, width: 200, height: 590, cornerRadiusPt: 8)
        #expect(throws: VoiceVisualFailure.outOfRange("pill")) {
            try VoiceVisualComposerFixture.outline(grounding: crowded, displayWidth: 800, displayHeight: 600)
        }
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
}

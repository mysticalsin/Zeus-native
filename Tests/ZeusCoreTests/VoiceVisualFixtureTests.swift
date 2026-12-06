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
        let deviation = VoiceVisualComposerFixture.edgeDeviationPt(grounding: grounding)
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

    @Test func theComposerOutlineIsClickThroughAndDoesNotSend() throws {
        let grounding = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 7, x: -1200, y: 40, width: 420, height: 52, cornerRadiusPt: 16)
        let outline = try VoiceVisualComposerFixture.outline(grounding: grounding, displayWidth: 1440, displayHeight: 900, originX: -1920, originY: 0, atMs: 1200)
        let center = VoiceVisualComposerClickThrough.resolve(x: grounding.x + grounding.width / 2, y: grounding.y + grounding.height / 2,
                                                              grounding: grounding, displayWidth: 1440, displayHeight: 900)
        #expect(outline.passiveClickThrough)
        #expect(outline.sendsMessage == false)
        #expect(outline.pillText == "Message Zeus")
        #expect(center.outlineShown)
        #expect(center.capturedByOutline == false)
        #expect(center.sendsMessage == false)
        #expect(center.reachesComposer)
        #expect(center.onStroke == false)
        let stroke = VoiceVisualComposerClickThrough.resolve(x: grounding.x - VoiceVisualComposerFixture.offsetPt, y: grounding.y + grounding.height / 2,
                                                              grounding: grounding, displayWidth: 1440, displayHeight: 900)
        #expect(stroke.outlineShown)
        #expect(stroke.onStroke)
        #expect(stroke.capturedByOutline == false)
        #expect(stroke.sendsMessage == false)
        #expect(stroke.reachesComposer == false)
        let pill = VoiceVisualComposerFixture.pillGlobal(outline: outline, displayWidth: 1440, displayHeight: 900, originX: -1920, originY: 0)
        let onPill = VoiceVisualComposerClickThrough.resolve(x: pill.x, y: pill.y, grounding: grounding, displayWidth: 1440, displayHeight: 900)
        #expect(onPill.capturedByOutline == false)
        #expect(onPill.sendsMessage == false)
        #expect(onPill.reachesComposer == false)
        #expect(onPill.onStroke == false)
        let band = VoiceVisualComposerClickThrough.frame(grounding: grounding)
        #expect(band.x == grounding.x - 2)
        #expect(band.y == grounding.y - 2)
        #expect(band.width == grounding.width + 4)
        #expect(band.height == grounding.height + 4)
        #expect(grounding.x > band.x && grounding.y > band.y)
        #expect(grounding.x + grounding.width < band.x + band.width)
        #expect(grounding.y + grounding.height < band.y + band.height)
        let deviation = VoiceVisualComposerFixture.edgeDeviationPt(grounding: grounding)
        #expect(deviation.median == 2)
        #expect(deviation.max == 2)
        let badPoint = VoiceVisualComposerClickThrough.resolve(x: .infinity, y: 10, grounding: grounding, displayWidth: 1440, displayHeight: 900)
        #expect(badPoint.outlineShown)
        #expect(badPoint.capturedByOutline == false)
        #expect(badPoint.sendsMessage == false)
        #expect(badPoint.reachesComposer == false)
        let frame = try #require(outline.events.first?.cue?.ops.compactMap { op -> VoiceVisualObject? in
            if case .upsert(let object) = op, object.id == "composer-frame" { return object }
            return nil
        }.first)
        #expect(frame.accessibleDescription == "Outline of the message composer")
    }

    @Test func aMissingGroundingDrawsNoOutlineAndDoesNotSend() {
        let missing = VoiceVisualComposerClickThrough.resolve(x: 12, y: 18, grounding: nil, displayWidth: 1440, displayHeight: 900)
        #expect(missing.outlineShown == false)
        #expect(missing.capturedByOutline == false)
        #expect(missing.sendsMessage == false)
        #expect(missing.reachesComposer == false)
        #expect(missing.onStroke == false)
        let blind = VoiceVisualComposerClickThrough.resolve(x: 12, y: 18, grounding: nil, displayWidth: 0, displayHeight: 900)
        #expect(blind == missing)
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

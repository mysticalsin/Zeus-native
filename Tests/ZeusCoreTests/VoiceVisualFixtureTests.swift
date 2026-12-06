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
        #expect(outline.pillCoversField == false)
        #expect(outline.reduceMotion == false)
        #expect(outline.stroke == "#E34242")
        #expect(outline.cornerRadiusPt == 18)
        #expect(outline.offsetPt == 2)
        let deviation = VoiceVisualComposerFixture.edgeDeviationPt(outline)
        #expect(deviation.median <= 3)
        #expect(deviation.max <= 6)
        #expect(abs(deviation.median - 2) < 0.001)
        #expect(abs(deviation.max - 2) < 0.001)
        #expect(abs(outline.cornerRadiusPt - grounding.cornerRadiusPt) <= 4)
        #expect(outline.pillV < 40.0 / 900)
        let event = try #require(outline.events.first)
        #expect(event.cue?.atMs == 1200)
        #expect(event.cue?.durationMs == 400)
        #expect(event.cue?.ops.contains { if case .upsert(let object) = $0 { return object.anchor?.targetId == "message-composer" && object.anchor?.captureRevision == 7 }; return false } == true)
        let decoded = try VoiceVisualDecoder.event(from: VoiceVisualEncoder.json(event))
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        scene = try VoiceVisualSceneReducer.apply(decoded, to: scene)
        #expect(scene.objects["composer-pill"]?.text == "Message Zeus")
        #expect(scene.objects["composer-pill"]?.motion?.name == "reveal")
        #expect(scene.objects["composer-pill"]?.motion?.durationMs == 400)
        let frame = try #require(scene.objects["composer-frame"])
        #expect(frame.motion?.name == "reveal")
        #expect(frame.accessibleDescription == VoiceVisualComposerFixture.frameDescription)
        let corners = try #require(frame.points)
        #expect(corners.count == 4)
        #expect(abs(corners[0].u * 1440 - (720 - 2)) < 0.001)
        #expect(abs(corners[0].v * 900 - (40 - 2)) < 0.001)
        let tight = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 10, y: 4, width: 200, height: 40, cornerRadiusPt: 12)
        let moved = try VoiceVisualComposerFixture.outline(grounding: tight, displayWidth: 800, displayHeight: 600)
        #expect(moved.pillV > (4 + 40) / 600)
        #expect(moved.pillCoversField == false)
        let crowded = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 15, y: 40, width: 70, height: 30, cornerRadiusPt: 8)
        let compact = try VoiceVisualComposerFixture.outline(grounding: crowded, displayWidth: 100, displayHeight: 100)
        #expect(compact.pillText == VoiceVisualComposerFixture.compactPillText)
        #expect(compact.pillCoversField == false)
        let blocked = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 4, y: 4, width: 70, height: 30, cornerRadiusPt: 8)
        #expect(throws: VoiceVisualFailure.outOfRange("pill")) {
            try VoiceVisualComposerFixture.outline(grounding: blocked, displayWidth: 80, displayHeight: 40)
        }
    }

    @Test func reducedMotionShowsTheComposerOutlineOutsideTheField() throws {
        let grounding = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 7, x: -1200, y: 40, width: 420, height: 52, cornerRadiusPt: 16)
        let outline = try VoiceVisualComposerFixture.outline(grounding: grounding, displayWidth: 1440, displayHeight: 900, originX: -1920, originY: 0, atMs: 1200, reduceMotion: true)
        #expect(outline.reduceMotion)
        #expect(outline.sendsMessage == false)
        #expect(outline.pillCoversField == false)
        let deviation = VoiceVisualComposerFixture.edgeDeviationPt(outline)
        #expect(deviation.median <= 3)
        #expect(deviation.max <= 6)
        let event = try #require(outline.events.first)
        #expect(event.cue?.durationMs == 0)
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        scene = try VoiceVisualSceneReducer.apply(event, to: scene)
        #expect(scene.objects["composer-frame"]?.motion?.name == "reveal")
        #expect(scene.objects["composer-frame"]?.motion?.durationMs == 0)
        #expect(scene.objects["composer-pill"]?.motion?.durationMs == 0)
        let flush = try VoiceVisualComposerGrounding(targetId: "message-composer", captureRevision: 1, x: 40, y: 0, width: 200, height: 40, cornerRadiusPt: 12)
        #expect(throws: VoiceVisualFailure.outOfRange("outline")) {
            try VoiceVisualComposerFixture.outline(grounding: flush, displayWidth: 800, displayHeight: 600)
        }
    }

    @Test func aSharedEdgeDoesNotCoverTheComposerField() {
        #expect(VoiceVisualComposerFixture.fieldOverlap(pillX: 10, pillY: 0, pillWidth: 40, pillHeight: 20, fieldX: 10, fieldY: 20, fieldWidth: 40, fieldHeight: 30) == false)
        #expect(VoiceVisualComposerFixture.fieldOverlap(pillX: 10, pillY: 0, pillWidth: 40, pillHeight: 20.5, fieldX: 10, fieldY: 20, fieldWidth: 40, fieldHeight: 30))
        #expect(VoiceVisualComposerFixture.fieldOverlap(pillX: .nan, pillY: 0, pillWidth: 40, pillHeight: 20, fieldX: 0, fieldY: 0, fieldWidth: 10, fieldHeight: 10))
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

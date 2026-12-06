import Foundation
import Testing
@testable import ZeusCore

@Suite struct WhiteboardSceneTests {
    private let anchor = VoiceVisualAnchor(kind: .normalized, u: 0.25, v: 0.5)
    private let inkPoints = [VoiceVisualPoint(u: 0.25, v: 0.5), VoiceVisualPoint(u: 0.75, v: 0.25)]

    @Test func freehandStickyAndShapeShareOneSceneWithAnExplainDrawFrame() throws {
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let frame = try VoiceVisualDecoder.event(from: frameCue(seq: 0))
        scene = try VoiceVisualSceneReducer.apply(frame, to: scene)
        let ink = try WhiteboardStrokes.freehand(id: "ink", owner: .assistant, points: inkPoints)
        scene = try VoiceVisualSceneReducer.apply(cue(seq: 1, object: ink), to: scene)
        let note = try WhiteboardStrokes.sticky(id: "note", owner: .user, text: "keep this", anchor: anchor)
        scene = try VoiceVisualSceneReducer.applyUserStroke(note, to: scene)
        let box = try WhiteboardStrokes.shape(id: "box", owner: .assistant, scope: .persistent, shape: .rectangle,
                                               anchor: anchor, size: VoiceVisualSize(width: 0.2, height: 0.1))
        scene = try VoiceVisualSceneReducer.apply(cue(seq: 2, object: box), to: scene)
        #expect(scene.objects["frame"]?.kind == .frame)
        #expect(scene.objects["ink"]?.kind == .freehand)
        #expect(scene.objects["note"]?.owner == .user)
        #expect(scene.objects["box"]?.shape == .rectangle)
        let cleared = try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":3,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"clearScope","scope":"turn"}]}}"#)
        let next = try VoiceVisualSceneReducer.apply(cleared, to: scene)
        #expect(next.objects["frame"] == nil)
        #expect(next.objects["ink"] == nil)
        #expect(next.objects["note"]?.text == "keep this")
        #expect(next.objects["box"]?.scope == .persistent)
    }

    @Test func aUserStrokeSurvivesAnAssistantPatch() throws {
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let ink = try WhiteboardStrokes.freehand(id: "ink", owner: .assistant, points: inkPoints)
        scene = try VoiceVisualSceneReducer.apply(cue(seq: 0, object: ink), to: scene)
        let extended = try WhiteboardStrokes.appending(VoiceVisualPoint(u: 0.5, v: 0.75), to: ink)
        var taken = extended
        taken.owner = .user
        scene = try VoiceVisualSceneReducer.applyUserStroke(taken, to: scene)
        #expect(scene.objects["ink"]?.owner == .user)
        #expect(scene.objects["ink"]?.points?.count == 3)
        #expect(scene.objects["ink"]?.revision == 2)
        let stolen = try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":1,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"patch","id":"ink","expectedRevision":2,"text":"theirs"}]}}"#)
        #expect(throws: VoiceVisualFailure.userEditKept) {
            try VoiceVisualSceneReducer.apply(stolen, to: scene)
        }
        #expect(scene.objects["ink"]?.points?.count == 3)
        #expect(scene.nextSequence == 1)
    }

    @Test func aWireUpsertCannotMintAUserOwnedFreehandStickyOrShape() throws {
        let scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let forged = [
            wireStroke(seq: 0, object: ##"{"id":"ink","revision":1,"owner":"user","scope":"turn","kind":"freehand","points":[{"u":0.25,"v":0.5},{"u":0.75,"v":0.25}],"style":{"stroke":"#E34242","strokeWidthPt":2,"cornerRadiusPt":0}}"##),
            wireStroke(seq: 0, object: #"{"id":"note","revision":1,"owner":"user","scope":"persistent","kind":"sticky","text":"keep this","anchor":{"kind":"normalized","u":0.25,"v":0.5}}"#),
            wireStroke(seq: 0, object: ##"{"id":"box","revision":1,"owner":"user","scope":"turn","kind":"shape","shape":"rectangle","anchor":{"kind":"normalized","u":0.25,"v":0.5},"size":{"width":0.2,"height":0.1},"style":{"stroke":"#E34242","strokeWidthPt":2,"cornerRadiusPt":0}}"##),
        ]
        for json in forged {
            let event = try VoiceVisualDecoder.event(from: json)
            #expect(throws: VoiceVisualFailure.outOfRange("owner")) {
                try VoiceVisualSceneReducer.apply(event, to: scene)
            }
        }
        #expect(scene.objects.isEmpty)

        let drawn = try VoiceVisualSceneReducer.apply(
            try VoiceVisualDecoder.event(from: wireStroke(seq: 0, object: #"{"id":"note","revision":1,"owner":"assistant","scope":"persistent","kind":"sticky","text":"keep this","anchor":{"kind":"normalized","u":0.25,"v":0.5}}"#)),
            to: scene)
        #expect(drawn.objects["note"]?.owner == .assistant)
        #expect(drawn.objects["note"]?.kind == .sticky)
        let escalated = try VoiceVisualDecoder.event(from: wireStroke(seq: 1, object: #"{"id":"note","revision":2,"owner":"user","scope":"persistent","kind":"sticky","text":"theirs","anchor":{"kind":"normalized","u":0.25,"v":0.5}}"#))
        #expect(throws: VoiceVisualFailure.outOfRange("owner")) {
            try VoiceVisualSceneReducer.apply(escalated, to: drawn)
        }
        #expect(drawn.objects["note"]?.owner == .assistant)
        #expect(drawn.objects["note"]?.text == "keep this")

        let ink = try VoiceVisualSceneReducer.apply(
            try VoiceVisualDecoder.event(from: wireStroke(seq: 1, object: ##"{"id":"ink","revision":1,"owner":"assistant","scope":"turn","kind":"freehand","points":[{"u":0.25,"v":0.5},{"u":0.75,"v":0.25}],"style":{"stroke":"#E34242","strokeWidthPt":2,"cornerRadiusPt":0}}"##)),
            to: drawn)
        let shaped = try VoiceVisualSceneReducer.apply(
            try VoiceVisualDecoder.event(from: wireStroke(seq: 2, object: ##"{"id":"box","revision":1,"owner":"assistant","scope":"turn","kind":"shape","shape":"rectangle","anchor":{"kind":"normalized","u":0.25,"v":0.5},"size":{"width":0.2,"height":0.1},"style":{"stroke":"#E34242","strokeWidthPt":2,"cornerRadiusPt":0}}"##)),
            to: ink)
        #expect(shaped.objects["ink"]?.owner == .assistant)
        #expect(shaped.objects["box"]?.owner == .assistant)
        let cleared = try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":3,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"clearScope","scope":"turn"}]}}"#)
        let next = try VoiceVisualSceneReducer.apply(cleared, to: shaped)
        #expect(next.objects["ink"] == nil)
        #expect(next.objects["box"] == nil)
        #expect(next.objects["note"]?.owner == .assistant)

        let local = try WhiteboardStrokes.sticky(id: "mine", owner: .user, scope: .turn, text: "mine", anchor: anchor)
        let kept = try VoiceVisualSceneReducer.applyUserStroke(local, to: next)
        #expect(kept.objects["mine"]?.owner == .user)
        let minted = try VoiceVisualDecoder.event(from: wireStroke(seq: 4, object: #"{"id":"forged","revision":1,"owner":"user","scope":"turn","kind":"sticky","text":"forged","anchor":{"kind":"normalized","u":0.25,"v":0.5}}"#))
        #expect(throws: VoiceVisualFailure.outOfRange("owner")) {
            try VoiceVisualSceneReducer.apply(minted, to: kept)
        }
        #expect(kept.objects["forged"] == nil)
        #expect(kept.objects["mine"]?.text == "mine")
    }

    @Test func malformedWhiteboardStrokesAreRejected() throws {
        #expect(throws: VoiceVisualFailure.missingField("points")) {
            try WhiteboardStrokes.freehand(id: "ink", owner: .assistant, points: [VoiceVisualPoint(u: 0.1, v: 0.1)])
        }
        #expect(throws: VoiceVisualFailure.outOfRange("points")) {
            try WhiteboardStrokes.freehand(id: "ink", owner: .assistant, points: [VoiceVisualPoint(u: 0.2, v: 0.2), VoiceVisualPoint(u: 0.2, v: 0.2)])
        }
        let tooMany = (0..<65).map { VoiceVisualPoint(u: Double($0) / 100, v: 0.1) }
        #expect(throws: VoiceVisualFailure.oversized("points")) {
            try WhiteboardStrokes.freehand(id: "ink", owner: .assistant, points: tooMany)
        }
        #expect(throws: VoiceVisualFailure.executableContent) {
            try WhiteboardStrokes.sticky(id: "note", owner: .user, text: "see https://evil.example", anchor: anchor)
        }
        #expect(throws: VoiceVisualFailure.missingField("size")) {
            try WhiteboardStrokes.shape(id: "box", owner: .assistant, shape: .rectangle, anchor: anchor)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("points")) {
            try WhiteboardStrokes.shape(id: "line", owner: .assistant, shape: .line, points: [VoiceVisualPoint(u: 0.1, v: 0.1), VoiceVisualPoint(u: 0.1, v: 0.1)])
        }
        #expect(throws: VoiceVisualFailure.outOfRange("points")) {
            try WhiteboardStrokes.shape(id: "tri", owner: .assistant, shape: .triangle, points: [
                VoiceVisualPoint(u: 0, v: 0), VoiceVisualPoint(u: 0.5, v: 0.5), VoiceVisualPoint(u: 1, v: 1),
            ])
        }
        let ellipse = try WhiteboardStrokes.shape(id: "dot", owner: .assistant, shape: .ellipse, anchor: anchor,
                                                   size: VoiceVisualSize(width: 0.05, height: 0.04))
        #expect(ellipse.shape == .ellipse)
        #expect(throws: VoiceVisualFailure.unknownKind) {
            try VoiceVisualDecoder.event(from: ##"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":{"id":"ink","revision":1,"owner":"assistant","scope":"turn","kind":"pen","points":[{"u":0.1,"v":0.1},{"u":0.2,"v":0.2}],"style":{"stroke":"#E34242","strokeWidthPt":2,"cornerRadiusPt":0}}}]}}"##)
        }
    }

    @Test func voiceAndDrawStayOnOneSampleClock() throws {
        var bridge = try WhiteboardCueBridge(generationId: "g1")
        try bridge.install(phrases: [("question", 16_000), ("ramp", 8_000)])
        var clamped = try WhiteboardCueBridge(generationId: "clamp")
        #expect(try clamped.scheduleCue(id: "short", atMs: 0, durationMs: 100).durationMs == 300)
        #expect(try clamped.scheduleCue(id: "long", atMs: 0, durationMs: 900).durationMs == 500)
        let first = try bridge.scheduleCue(id: "ink-a", phraseID: "question", durationMs: 400)
        let second = try bridge.scheduleCue(id: "ink-b", phraseID: "ramp", durationMs: 400)
        #expect(first.atMs == 0)
        #expect(first.quality == "phrase")
        #expect(second.atMs == 1000)
        #expect(bridge.handoffs().map(\.mediaTime) == [0, 1])
        #expect(bridge.handoffs().map(\.kind) == ["reveal", "reveal"])
        #expect(bridge.handoffs().map(\.duration) == [0.4, 0.4])
        let recorder = CueRecorder()
        #expect(bridge.deliver(to: recorder) == ["ok", "ok"])
        #expect(recorder.times == [0, 1])
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let inkA = try WhiteboardStrokes.freehand(id: "ink-a", owner: .assistant, points: inkPoints)
        let inkB = try WhiteboardStrokes.freehand(id: "ink-b", owner: .assistant, points: inkPoints)
        scene.objects["ink-a"] = inkA
        scene.objects["ink-b"] = inkB
        scene.objects["frame"] = VoiceVisualObject(id: "frame", revision: 1, owner: .assistant, scope: .turn, kind: .frame,
                                                    anchor: VoiceVisualAnchor(kind: .target, targetId: "message-composer", captureRevision: 1),
                                                    style: WhiteboardStrokes.ink, accessibleDescription: "frame")
        let start = bridge.apply(to: scene)
        #expect(start.objects["ink-a"]?.reveal == 0)
        #expect(start.objects["ink-b"]?.reveal == 0)
        bridge.advance(samples: 1_600)
        let early = bridge.apply(to: scene)
        #expect(early.objects["ink-a"]?.reveal == 0.15625)
        #expect(early.objects["ink-b"]?.reveal == 0)
        #expect(early.objects["frame"]?.reveal == 1)
        bridge.advance(samples: 16_000 - 1_600)
        let atRamp = bridge.apply(to: scene)
        #expect(atRamp.objects["ink-a"]?.reveal == 1)
        #expect(atRamp.objects["ink-b"]?.reveal == 0)
        bridge.pause()
        bridge.advance(samples: 8_000)
        #expect(bridge.apply(to: scene).objects["ink-b"]?.reveal == 0)
        bridge.resume()
        bridge.advance(samples: 3_200)
        let mid = bridge.apply(to: scene)
        #expect(mid.objects["ink-b"]?.reveal == 0.5)
        try bridge.seek(toSamples: 0)
        #expect(bridge.apply(to: scene).objects["ink-a"]?.reveal == 0)
    }

    @Test func reducedMotionAndBargeInKeepPersistentUserMarks() throws {
        var bridge = try WhiteboardCueBridge(generationId: "g1", reducedMotion: true)
        try bridge.install(phrases: [("note", 8_000)])
        _ = try bridge.scheduleCue(id: "ink", phraseID: "note", durationMs: 400, persistence: .turn, motion: .reveal)
        _ = try bridge.scheduleCue(id: "kept", atMs: 0, durationMs: 1_000, persistence: .persistent, motion: .hold)
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        scene.objects["ink"] = try WhiteboardStrokes.freehand(id: "ink", owner: .assistant, points: inkPoints)
        scene.objects["kept"] = try WhiteboardStrokes.shape(id: "kept", owner: .assistant, scope: .persistent, shape: .rectangle,
                                                             anchor: anchor, size: VoiceVisualSize(width: 0.2, height: 0.2))
        scene.objects["mine"] = try WhiteboardStrokes.sticky(id: "mine", owner: .user, scope: .turn, text: "mine", anchor: anchor)
        bridge.advance(samples: 1)
        let shown = bridge.apply(to: scene)
        #expect(shown.objects["ink"]?.reveal == 1)
        let stopped = bridge.bargeIn(shown)
        #expect(stopped.preservedIDs == ["kept"])
        #expect(stopped.scene.objects["ink"] == nil)
        #expect(stopped.scene.objects["mine"]?.text == "mine")
        #expect(stopped.scene.objects["kept"]?.reveal == 1)
        let later = try WhiteboardStrokes.sticky(id: "later", owner: .user, scope: .turn, text: "later", anchor: anchor)
        let drawn = try VoiceVisualSceneReducer.applyUserStroke(later, to: stopped.scene)
        #expect(drawn.cancelled)
        #expect(drawn.objects["later"]?.text == "later")
        bridge.advance(samples: 8_000)
        #expect(bridge.clock.cancelled)
        #expect(bridge.apply(to: stopped.scene).objects["kept"]?.reveal == 1)
    }

    @Test func aLatePulseIsSkippedAndStaticFallbackIsLabeled() throws {
        var bridge = try WhiteboardCueBridge(generationId: "g1")
        _ = try bridge.scheduleCue(id: "pulse", atMs: 0, durationMs: 300, motion: .pulse)
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        scene.objects["pulse"] = try WhiteboardStrokes.freehand(id: "pulse", owner: .assistant, points: inkPoints)
        bridge.advance(samples: 16_000)
        let late = bridge.apply(to: scene)
        #expect(late.objects["pulse"]?.reveal == 0)
        #expect(bridge.poses().first?.obsolete == true)
        _ = try bridge.scheduleCue(id: "waiting", phraseID: "missing")
        #expect(bridge.schedules.last?.quality == "pending")
        bridge.useStaticFallback()
        #expect(bridge.schedules.last?.quality == "staticFallback")
        #expect(bridge.schedules.last?.atMs == 0)
    }

    @Test func aWhiteboardSceneRoundTripsAndABadFileDoesNot() throws {
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let ink = try WhiteboardStrokes.freehand(id: "ink", owner: .assistant, points: inkPoints)
        scene = try VoiceVisualSceneReducer.apply(cue(seq: 0, object: ink, reveal: true), to: scene)
        let note = try WhiteboardStrokes.sticky(id: "note", owner: .user, text: "keep this", anchor: anchor)
        scene = try VoiceVisualSceneReducer.applyUserStroke(note, to: scene)
        var bridge = try WhiteboardCueBridge(generationId: "g1")
        _ = try bridge.scheduleCue(id: "ink", atMs: 0, durationMs: 400)
        bridge.advance(samples: 1_600)
        scene = bridge.apply(to: scene)
        #expect(scene.objects["ink"]?.reveal == 0.15625)
        let data = try WhiteboardSceneStore.encode(scene)
        let loaded = try WhiteboardSceneStore.decode(data)
        #expect(loaded == scene)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("scene.json")
        try WhiteboardSceneStore.save(scene, to: url)
        #expect(try WhiteboardSceneStore.load(from: url) == scene)
        var tampered = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        tampered["v"] = 2
        let badVersion = try JSONSerialization.data(withJSONObject: tampered)
        #expect(throws: VoiceVisualFailure.unknownVersion) {
            try WhiteboardSceneStore.decode(badVersion)
        }
        #expect(throws: VoiceVisualFailure.oversized("snapshot")) {
            try WhiteboardSceneStore.decode(Data(count: WhiteboardSceneStore.maxBytes + 1))
        }
        let link = directory.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
        #expect(throws: VoiceVisualFailure.executableContent) {
            try WhiteboardSceneStore.load(from: link)
        }
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func whiteboardStrokesAdoptOntoTheGlassOverlay() throws {
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: -1920, globalY: 0, width: 1440, height: 900, backingScale: 2)
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let ink = try WhiteboardStrokes.freehand(id: "ink", owner: .assistant, points: inkPoints)
        let note = try WhiteboardStrokes.sticky(id: "note", owner: .user, scope: .persistent, text: "keep this", anchor: anchor)
        let box = try WhiteboardStrokes.shape(id: "box", owner: .assistant, shape: .rectangle, anchor: anchor,
                                               size: VoiceVisualSize(width: 0.25, height: 0.125))
        let tri = try WhiteboardStrokes.shape(id: "tri", owner: .assistant, shape: .triangle, points: [
            VoiceVisualPoint(u: 0.25, v: 0.25), VoiceVisualPoint(u: 0.5, v: 0.25), VoiceVisualPoint(u: 0.25, v: 0.5),
        ])
        let path = VoiceVisualObject(id: "path3", revision: 1, owner: .assistant, scope: .turn, kind: .path,
                                      points: [
                                        VoiceVisualPoint(u: 0.125, v: 0.25), VoiceVisualPoint(u: 0.25, v: 0.5),
                                        VoiceVisualPoint(u: 0.375, v: 0.25),
                                      ], accessibleDescription: "a path")
        let ring = VoiceVisualObject(id: "ring", revision: 1, owner: .assistant, scope: .turn, kind: .ring,
                                      anchor: anchor, accessibleDescription: "a ring")
        let card = VoiceVisualObject(id: "card", revision: 1, owner: .assistant, scope: .turn, kind: .card,
                                      anchor: anchor, text: "ramp jump", accessibleDescription: "a card")
        scene.objects = ["ink": ink, "note": note, "box": box, "tri": tri, "path3": path, "ring": ring, "card": card]
        var session = try #require(WhiteboardOverlaySession.open(on: display))
        let placed = WhiteboardSceneLink.place(scene, on: display)
        #expect(placed.skipped.isEmpty)
        #expect(placed.projection.type == WhiteboardSceneProjection.typeName)
        #expect(placed.projection.space == "overlayLocalTopLeftYDown")
        #expect(placed.projection.objects.map(\.hostKind).sorted() == ["card", "card", "ink", "path", "path", "rectangle", "ring"])
        let adopted = session.adopt(projection: placed.projection)
        #expect(adopted.applied.sorted() == ["box", "card", "ink", "note", "path3", "ring", "tri"])
        #expect(adopted.conflicts.isEmpty)
        let glass = session.projection()
        #expect(glass.objects.first { $0.id == "note" }?.userLocked == true)
        #expect(glass.objects.first { $0.id == "ink" }?.explanationKind == "path")
        let assistantNote = placed.projection.objects.first { $0.id == "note" }!
        var stolen = assistantNote
        stolen.owner = "assistant"
        stolen.userLocked = false
        stolen.text = "theirs"
        let blocked = session.adopt(projection: WhiteboardSceneProjection(
            displayID: display.displayID, width: display.width, height: display.height, backingScale: display.backingScale,
            objects: [stolen]))
        #expect(blocked.conflicts == ["note"])
        #expect(session.marks.first { $0.id == "note" }?.text == "keep this")
        let rebuilt = try WhiteboardSceneLink.merge(session.projection(), into: VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1"))
        #expect(rebuilt.objects["ink"]?.kind == .freehand)
        #expect(rebuilt.objects["ink"]?.points == inkPoints)
        #expect(rebuilt.objects["note"]?.kind == .sticky)
        #expect(rebuilt.objects["note"]?.text == "keep this")
        #expect(rebuilt.objects["note"]?.owner == .user)
        #expect(rebuilt.objects["box"]?.shape == .rectangle)
        #expect(rebuilt.objects["tri"]?.kind == .shape)
        #expect(rebuilt.objects["tri"]?.shape == .triangle)
        #expect(rebuilt.objects["path3"]?.kind == .path)
        #expect(rebuilt.objects["path3"]?.points?.count == 3)
        #expect(rebuilt.objects["ring"]?.kind == .ring)
        #expect(rebuilt.objects["card"]?.kind == .card)
        #expect(rebuilt.objects["card"]?.text == "ramp jump")
        let empty = session.policy(at: WhiteboardPoint(x: -20, y: -20), panelSize: WhiteboardSize(width: 1440, height: 900), tools: WhiteboardToolRegistry())
        #expect(empty.ignoresMouseEvents)
        #expect(empty.boardFillOpacity == 0)
        var bridge = try WhiteboardCueBridge(generationId: "g1")
        _ = try bridge.scheduleCue(id: "ink", atMs: 0, durationMs: 400)
        bridge.advance(samples: 1_600)
        WhiteboardSceneLink.sync(bridge, on: &session)
        let drawn = session.presentedMarks().first { $0.id == "ink" }
        let full = inkPoints
        let shown = try #require(drawn)
        #expect(shown.points.count == 2)
        let endX = full[1].u * display.width
        #expect(shown.points[1].x < endX)
        #expect(shown.points[0].x == full[0].u * display.width)
        var held = try #require(WhiteboardOverlaySession.open(on: display))
        var holdScene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        holdScene.objects = ["ink": ink]
        _ = held.adopt(projection: WhiteboardSceneLink.place(holdScene, on: display).projection)
        var hold = try WhiteboardCueBridge(generationId: "hold")
        _ = try hold.scheduleCue(id: "ink", atMs: 0, durationMs: 400, motion: .hold)
        WhiteboardSceneLink.sync(hold, on: &held)
        let finished = try #require(held.presentedMarks().first { $0.id == "ink" })
        #expect(finished.points.last?.x == full[1].u * display.width)
        var later = try #require(WhiteboardOverlaySession.open(on: display))
        var laterBridge = try WhiteboardCueBridge(generationId: "later")
        _ = try laterBridge.scheduleCue(id: "ink", atMs: 1000, durationMs: 400)
        _ = WhiteboardSceneLink.present(holdScene, bridge: laterBridge, on: &later)
        #expect(later.presentedMarks().contains { $0.id == "ink" } == false)
        laterBridge.advance(samples: 17_600)
        WhiteboardSceneLink.sync(laterBridge, on: &later)
        #expect(later.presentedMarks().contains { $0.id == "ink" })
    }

    @Test func glassHostKeepsCalloutsPassThroughAndHarnessMeasures() throws {
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: -1920, globalY: 0, width: 1440, height: 900, backingScale: 2)
        let panel = WhiteboardSize(width: display.width, height: display.height)
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let specs: [(id: String, kind: VoiceVisualKind, text: String, u: Double, v: Double, z: Int)] = [
            ("label", .label, "lift", 400 / 1440, 400 / 900, 0),
            ("badge", .badge, "go", 1000 / 1440, 500 / 900, 1),
            ("pill", .pill, "now", 220 / 1440, 700 / 900, 2),
        ]
        for spec in specs {
            scene.objects[spec.id] = VoiceVisualObject(
                id: spec.id, revision: 1, owner: .assistant, scope: .turn, kind: spec.kind,
                anchor: VoiceVisualAnchor(kind: .normalized, u: spec.u, v: spec.v), text: spec.text,
                zOrder: spec.z, accessibleDescription: "a \(spec.kind.rawValue)")
        }
        var session = try #require(WhiteboardOverlaySession.open(on: display))
        let placed = WhiteboardSceneLink.place(scene, on: display)
        #expect(placed.projection.objects.map(\.hostKind).sorted() == ["badge", "label", "pill"])
        #expect(session.adopt(projection: placed.projection).applied.sorted() == ["badge", "label", "pill"])
        let displayRect = WhiteboardRect(x: 0, y: 0, width: display.width, height: display.height)
        var occupied: [WhiteboardRect] = []
        for spec in specs {
            let size = WhiteboardMark.textSize(spec.text)
            let expected = WhiteboardLabelPlacement.place(
                anchor: WhiteboardPoint(x: spec.u * display.width, y: spec.v * display.height),
                size: size, display: displayRect, occupied: occupied)
            let shown = try #require(session.presentedMarks(panelSize: panel).first { $0.id == spec.id })
            #expect(shown.kind == WhiteboardMarkKind(rawValue: spec.kind.rawValue))
            #expect(shown.bounds == expected.bounds)
            #expect(shown.text == spec.text)
            occupied.append(expected.bounds)
        }
        let pill = try #require(session.presentedMarks(panelSize: panel).first { $0.id == "pill" })
        let tools = calloutTools()
        #expect(session.hit(panel: WhiteboardPoint(x: pill.bounds.midX, y: pill.bounds.midY),
                            panelSize: panel, tools: tools) == .mark("pill"))

        var editing = try #require(WhiteboardOverlaySession.open(on: display))
        let chip = editing.chipLayout(panelSize: panel, tools: tools)
        let textButton = try #require(chip.buttons.first { $0.id == "tool:text" })
        let press = WhiteboardPoint(x: textButton.frame.midX, y: textButton.frame.midY)
        editing.pointerDown(at: press, panelSize: panel, tools: tools)
        let spot = WhiteboardPoint(x: 640, y: 120)
        editing.pointerDown(at: spot, panelSize: panel, tools: tools)
        editing.pointerUp(at: spot, tools: tools)
        #expect(editing.interaction == .editingText)
        let empty = editing.policy(at: WhiteboardPoint(x: 80, y: 80), panelSize: panel, tools: tools)
        #expect(empty.ignoresMouseEvents)
        #expect(empty.canBecomeKey == false)
        #expect(empty.boardFillOpacity == 0)

        let report = WhiteboardOverlayHarness.run()
        #expect(report.opened)
        #expect(report.boardFillOpacity == 0)
        #expect(report.maxPresentedFillOpacity <= WhiteboardLimits.maxFillOpacity)
        #expect(report.chipAreaFraction > 0)
        #expect(report.chipAreaFraction < 0.25)
        #expect(report.motionCuesHold)
    }

    @Test func aLocalExplainDrawAdoptsOntoTheClearGlass() throws {
        let turn = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises"))
        #expect(turn.speaksWhileDrawing)
        #expect(turn.overlay.marks.contains { if case .ring = $0.shape { return true }; return false })
        #expect(turn.overlay.marks.contains { if case .arrow = $0.shape { return true }; return false })
        #expect(turn.overlay.marks.contains { if case .ink = $0.shape { return true }; return false })
        #expect(turn.overlay.marks.contains { if case .card = $0.shape { return true }; return false })
        var scene = VoiceVisualScene(sessionId: "explain", turnId: "turn", generationId: "local")
        for event in turn.events {
            scene = try VoiceVisualSceneReducer.apply(event, to: scene)
        }
        let note = try WhiteboardStrokes.sticky(id: "keep", owner: .user, scope: .persistent, text: "keep this", anchor: anchor)
        scene = try VoiceVisualSceneReducer.applyUserStroke(note, to: scene)
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 1440, height: 900, backingScale: 2)
        var session = try #require(WhiteboardOverlaySession.open(on: display))
        let placed = WhiteboardSceneLink.place(scene, on: display)
        #expect(placed.skipped.isEmpty)
        let adopted = session.adopt(projection: placed.projection)
        #expect(adopted.conflicts.isEmpty)
        #expect(adopted.applied.sorted() == ["keep", "question-card", "relation-arrow", "relation-ink", "subject-label", "subject-ring"])
        let glass = session.projection()
        #expect(glass.objects.first { $0.id == "subject-ring" }?.hostKind == "ring")
        #expect(glass.objects.first { $0.id == "relation-ink" }?.hostKind == "path")
        #expect(glass.objects.first { $0.id == "relation-arrow" }?.hostKind == "arrow")
        #expect(glass.objects.first { $0.id == "question-card" }?.hostKind == "card")
        #expect(glass.objects.first { $0.id == "keep" }?.userLocked == true)
        #expect(glass.objects.first { $0.id == "keep" }?.text == "keep this")
        let panel = WhiteboardSize(width: display.width, height: display.height)
        let empty = session.policy(at: WhiteboardPoint(x: 1400, y: 40), panelSize: panel, tools: WhiteboardToolRegistry())
        #expect(empty.ignoresMouseEvents)
        #expect(empty.boardFillOpacity == 0)
        let shown = session.presentedMarks(panelSize: panel)
        #expect(shown.contains { $0.id == "subject-ring" })
        #expect(shown.contains { $0.id == "keep" })
    }

    private func calloutTools() -> WhiteboardToolRegistry {
        var tools = WhiteboardToolRegistry()
        WhiteboardHostTools.installReference(into: &tools)
        return tools
    }

    private func wireStroke(seq: Int, object: String) -> String {
        """
        {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":\(seq),"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":\(object)}]}}
        """
    }

    private func frameCue(seq: Int) -> String {
        """
        {"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":\(seq),"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":{"id":"frame","revision":1,"owner":"assistant","scope":"turn","kind":"frame","anchor":{"kind":"target","targetId":"message-composer","captureRevision":1},"style":{"stroke":"#E34242","strokeWidthPt":2,"cornerRadiusPt":8}}}]}}
        """
    }

    private func cue(seq: Int, object: VoiceVisualObject, reveal: Bool = false) throws -> VoiceVisualEvent {
        var ops: [VoiceVisualOp] = [.upsert(object)]
        if reveal { ops.append(.reveal(objectId: object.id, durationMs: 400)) }
        return VoiceVisualEvent(version: 1, sessionId: "s1", turnId: "t1", generationId: "g1", sequence: seq,
                                 type: .visualCue, payload: .cue(VoiceVisualCue(cueId: "c", atMs: 0, durationMs: reveal ? 400 : 10, ops: ops)))
    }
}

private final class CueRecorder: WhiteboardCueScheduling {
    var times: [Double] = []
    func scheduleCue(atMediaTime mediaTime: Double, id: String, duration: Double, persistence: String, kind: String) -> String {
        times.append(mediaTime)
        _ = id
        _ = duration
        _ = persistence
        _ = kind
        return "ok"
    }
}

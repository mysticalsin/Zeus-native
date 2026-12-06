import Foundation
import Testing
@testable import ZeusCore

@Suite struct WhiteboardStrokeTests {
    private let document = """
    {"board":"whiteboard","generationId":"g1","marks":[{"atMs":0,"durationMs":400,"id":"pen-1","points":[{"u":0.12,"v":0.7},{"u":0.46,"v":0.28}],"role":"ink","stroke":"#1C1C1C","strokeWidthPt":2.5},{"atMs":400,"durationMs":200,"id":"note-1","role":"sticky","text":"Lift","u":0.62,"v":0.3}],"sessionId":"s1","turnId":"t1","v":1}
    """

    private let line = [VoiceVisualPoint(u: 0.2, v: 0.7), VoiceVisualPoint(u: 0.8, v: 0.3)]
    private let anchor = VoiceVisualAnchor(kind: .normalized, u: 0.4, v: 0.4)

    @Test func aWhiteboardOfStickyInkProjectsPersistentStrokes() throws {
        let board = try StickyInkSceneWire.decode(document)
        let again = try StickyInkSceneWire.decode(try StickyInkSceneWire.encode(board))
        #expect(again == board)
        let events = try StickyInkSceneWire.events(board)
        #expect(events.count == 2)
        #expect(events.map(\.sequence) == [0, 1])
        #expect(events.allSatisfy { $0.type == .visualCue && $0.cue?.ops.count == 1 })
        #expect(events[0].cue?.atMs == 0)
        #expect(events[1].cue?.atMs == 400)
        let scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let drawn = try StickyInkSceneWire.apply(board, to: scene)
        let ink = try #require(drawn.objects["pen-1"])
        let note = try #require(drawn.objects["note-1"])
        #expect(ink.kind == .freehand)
        #expect(ink.scope == .persistent)
        #expect(ink.owner == .assistant)
        #expect(ink.points?.count == 2)
        #expect(ink.style?.stroke == "#1C1C1C")
        #expect(ink.style?.strokeWidthPt == 2.5)
        #expect(ink.accessibleDescription == "ink pen-1")
        #expect(note.kind == .sticky)
        #expect(note.scope == .persistent)
        #expect(note.text == "Lift")
        #expect(note.anchor?.u == 0.62)
        #expect(note.accessibleDescription == "sticky note-1")
        #expect(drawn.objects.count == 2)
        #expect(scene.objects.isEmpty)
    }

    @Test func stickyInkStaysAfterCancelAndAUrlOrADotIsRefused() throws {
        let board = try StickyInkSceneWire.decode(document)
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        scene.objects["flash"] = VoiceVisualObject(id: "flash", revision: 1, owner: .assistant, scope: .turn, kind: .label,
                                                    anchor: VoiceVisualAnchor(kind: .normalized, u: 0.1, v: 0.1),
                                                    text: "gone", accessibleDescription: "turn label")
        scene.objects["note-1"] = VoiceVisualObject(id: "note-1", revision: 3, owner: .user, scope: .turn, kind: .sticky,
                                                     anchor: anchor, text: "mine", accessibleDescription: "user note")
        #expect(throws: VoiceVisualFailure.userEditKept) {
            try StickyInkSceneWire.apply(board, to: scene)
        }
        #expect(scene.objects["pen-1"] == nil)
        #expect(scene.objects["note-1"]?.owner == .user)
        #expect(scene.objects["note-1"]?.text == "mine")
        scene.objects["note-1"] = nil
        let drawn = try StickyInkSceneWire.apply(board, to: scene)
        let cancel = VoiceVisualEvent(sessionId: "s1", turnId: "t1", generationId: "g1", sequence: drawn.nextSequence, type: .cancellation)
        let stopped = try VoiceVisualSceneReducer.apply(cancel, to: drawn)
        #expect(stopped.cancelled)
        #expect(stopped.objects["flash"] == nil)
        #expect(stopped.objects["pen-1"]?.kind == .freehand)
        #expect(stopped.objects["note-1"]?.kind == .sticky)
        #expect(stopped.objects["note-1"]?.text == "Lift")
        #expect(throws: VoiceVisualFailure.executableContent) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "\"Lift\"", with: "\"see https://example.com/note\""))
        }
        #expect(throws: VoiceVisualFailure.executableContent) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "\"Lift\"", with: "\"<script>alert(1)</script>\""))
        }
        #expect(throws: VoiceVisualFailure.missingField("points")) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "[{\"u\":0.12,\"v\":0.7},{\"u\":0.46,\"v\":0.28}]", with: "[{\"u\":0.2,\"v\":0.2}]"))
        }
        #expect(throws: VoiceVisualFailure.outOfRange("points")) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "[{\"u\":0.12,\"v\":0.7},{\"u\":0.46,\"v\":0.28}]", with: "[{\"u\":0.2,\"v\":0.2},{\"u\":0.2,\"v\":0.2}]"))
        }
        #expect(throws: VoiceVisualFailure.unknownKind) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "\"role\":\"ink\"", with: "\"role\":\"fill\""))
        }
        #expect(throws: VoiceVisualFailure.unknownVersion) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "\"v\":1", with: "\"v\":2"))
        }
        #expect(throws: VoiceVisualFailure.outOfRange("board")) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "\"board\":\"whiteboard\"", with: "\"board\":\"paper\""))
        }
        #expect(throws: VoiceVisualFailure.nonfinite) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "\"strokeWidthPt\":2.5", with: "\"strokeWidthPt\":true"))
        }
        #expect(throws: VoiceVisualFailure.unknownField("owner")) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "\"text\":\"Lift\"", with: "\"text\":\"Lift\",\"owner\":\"user\""))
        }
        #expect(throws: VoiceVisualFailure.unknownField("shader")) {
            try StickyInkSceneWire.decode("{\"board\":\"whiteboard\",\"generationId\":\"g1\",\"marks\":[],\"sessionId\":\"s1\",\"shader\":\"metal\",\"turnId\":\"t1\",\"v\":1}")
        }
        let tooMany = "[" + (0..<65).map { "{\"u\":0.1,\"v\":\(Double($0) / 100)}" }.joined(separator: ",") + "]"
        #expect(throws: VoiceVisualFailure.oversized("points")) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "[{\"u\":0.12,\"v\":0.7},{\"u\":0.46,\"v\":0.28}]", with: tooMany))
        }
        #expect(throws: VoiceVisualFailure.conflictingDuplicate) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "\"id\":\"note-1\"", with: "\"id\":\"pen-1\""))
        }
        #expect(scene.objects["pen-1"] == nil)
        #expect(scene.objects["flash"]?.text == "gone")
        let reversed = StickyInkBoard(sessionId: "s1", turnId: "t1", generationId: "g1", marks: [
            .sticky(id: "note-1", text: "Lift", u: 0.62, v: 0.3, atMs: 400, durationMs: 200),
            .ink(id: "pen-1", points: line, stroke: "#1C1C1C", strokeWidthPt: 2.5, atMs: 0, durationMs: 400),
        ])
        #expect(throws: VoiceVisualFailure.outOfRange("atMs")) {
            try StickyInkSceneWire.events(reversed)
        }
        let empty = StickyInkBoard(sessionId: "s1", turnId: "t1", generationId: "g1", marks: [])
        #expect(try StickyInkSceneWire.events(try StickyInkSceneWire.decode(try StickyInkSceneWire.encode(empty))).isEmpty)
    }

    @Test func freehandStickyAndShapeShareTheSceneAndAUserStrokeBlocksTheAssistant() throws {
        let frame = VoiceVisualObject(id: "frame-a", revision: 1, owner: .assistant, scope: .turn, kind: .frame,
                                       anchor: anchor, accessibleDescription: "frame")
        let ink = try WhiteboardStrokes.freehand(id: "pen", owner: .assistant, points: line)
        let box = try WhiteboardStrokes.shape(id: "box", owner: .assistant, scope: .persistent, shape: .rectangle,
                                               anchor: anchor, size: VoiceVisualSize(width: 0.2, height: 0.15))
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        scene = try apply(frame, to: scene)
        scene = try apply(ink, to: scene)
        scene = try apply(box, to: scene)
        let note = try WhiteboardStrokes.sticky(id: "note", owner: .user, text: "mine", anchor: anchor)
        scene = try VoiceVisualSceneReducer.applyUserStroke(note, to: scene)
        #expect(scene.objects["frame-a"]?.kind == .frame)
        #expect(scene.objects["pen"]?.kind == .freehand)
        #expect(scene.objects["box"]?.kind == .shape)
        #expect(scene.objects["box"]?.shape == .rectangle)
        #expect(scene.objects["note"]?.kind == .sticky)
        #expect(scene.objects["note"]?.owner == .user)
        let longer = try WhiteboardStrokes.appending(VoiceVisualPoint(u: 0.9, v: 0.2), to: ink)
        let userInk = VoiceVisualObject(id: longer.id, revision: longer.revision, owner: .user, scope: longer.scope, kind: .freehand,
                                         style: longer.style, points: longer.points, accessibleDescription: longer.accessibleDescription)
        scene = try VoiceVisualSceneReducer.applyUserStroke(userInk, to: scene)
        #expect(scene.objects["pen"]?.owner == .user)
        #expect(scene.objects["pen"]?.points?.count == 3)
        let patch = VoiceVisualEvent(sessionId: "s1", turnId: "t1", generationId: "g1", sequence: scene.nextSequence, type: .visualCue,
                                      payload: .cue(VoiceVisualCue(cueId: "c", atMs: 0, durationMs: 10, ops: [
                                        .patch(id: "pen", expectedRevision: userInk.revision, text: nil, stroke: "#000000", strokeWidthPt: nil, cornerRadiusPt: nil, opacity: nil),
                                      ])))
        let before = scene
        #expect(throws: VoiceVisualFailure.userEditKept) {
            try VoiceVisualSceneReducer.apply(patch, to: scene)
        }
        #expect(scene == before)
        let cleared = VoiceVisualEvent(sessionId: "s1", turnId: "t1", generationId: "g1", sequence: scene.nextSequence, type: .visualCue,
                                        payload: .cue(VoiceVisualCue(cueId: "clear", atMs: 0, durationMs: 0, ops: [.clearScope(.turn)])))
        let next = try VoiceVisualSceneReducer.apply(cleared, to: scene)
        #expect(next.objects["frame-a"] == nil)
        #expect(next.objects["pen"]?.owner == .user)
        #expect(next.objects["note"]?.text == "mine")
        #expect(next.objects["box"]?.scope == .persistent)
        let revealed = try VoiceVisualSceneReducer.setReveal(0.4, of: "box", in: next)
        #expect(revealed.objects["box"]?.reveal == 0.4)
        #expect(throws: VoiceVisualFailure.userEditKept) {
            try VoiceVisualSceneReducer.setReveal(0.2, of: "pen", in: revealed)
        }
    }

    @Test func aWireUpsertCannotMintAUserOwnedWhiteboardStroke() throws {
        let scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let userInk = try WhiteboardStrokes.freehand(id: "pen", owner: .user, points: line)
        let userNote = try WhiteboardStrokes.sticky(id: "note", owner: .user, text: "mine", anchor: anchor)
        let userBox = try WhiteboardStrokes.shape(id: "box", owner: .user, shape: .ellipse, anchor: anchor,
                                                   size: VoiceVisualSize(width: 0.2, height: 0.2))
        for object in [userInk, userNote, userBox] {
            #expect(throws: VoiceVisualFailure.outOfRange("owner")) {
                try apply(object, to: scene)
            }
        }
        #expect(scene.objects.isEmpty)
        let assistant = try WhiteboardStrokes.freehand(id: "pen", owner: .assistant, points: line)
        let drawn = try apply(assistant, to: scene)
        #expect(drawn.objects["pen"]?.owner == .assistant)
        #expect(drawn.objects["pen"]?.kind == .freehand)
        let escalated = try WhiteboardStrokes.freehand(id: "pen", revision: 2, owner: .user, points: line)
        #expect(throws: VoiceVisualFailure.outOfRange("owner")) {
            try apply(escalated, to: drawn)
        }
        #expect(drawn.objects["pen"]?.owner == .assistant)
    }

    @Test func malformedWhiteboardStrokesAreRejected() throws {
        #expect(throws: VoiceVisualFailure.missingField("points")) {
            try WhiteboardStrokes.freehand(id: "pen", owner: .assistant, points: [VoiceVisualPoint(u: 0.2, v: 0.2)])
        }
        #expect(throws: VoiceVisualFailure.outOfRange("points")) {
            try WhiteboardStrokes.freehand(id: "pen", owner: .assistant, points: [VoiceVisualPoint(u: 0.2, v: 0.2), VoiceVisualPoint(u: 0.2, v: 0.2)])
        }
        let many = (0..<65).map { VoiceVisualPoint(u: 0.01, v: Double($0) / 100) }
        #expect(throws: VoiceVisualFailure.oversized("points")) {
            try WhiteboardStrokes.freehand(id: "pen", owner: .assistant, points: many)
        }
        #expect(throws: VoiceVisualFailure.executableContent) {
            try WhiteboardStrokes.sticky(id: "note", owner: .assistant, text: "see https://example.com/note", anchor: anchor)
        }
        #expect(throws: VoiceVisualFailure.missingField("size")) {
            try WhiteboardStrokes.shape(id: "box", owner: .assistant, shape: .rectangle, anchor: anchor)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("points")) {
            try WhiteboardStrokes.shape(id: "rule", owner: .assistant, shape: .line,
                                         points: [VoiceVisualPoint(u: 0.2, v: 0.2), VoiceVisualPoint(u: 0.2, v: 0.2)])
        }
        #expect(throws: VoiceVisualFailure.outOfRange("points")) {
            try WhiteboardStrokes.shape(id: "tri", owner: .assistant, shape: .triangle, points: [
                VoiceVisualPoint(u: 0, v: 0), VoiceVisualPoint(u: 0.5, v: 0.5), VoiceVisualPoint(u: 1, v: 1),
            ])
        }
        #expect(throws: VoiceVisualFailure.unknownKind) {
            try VoiceVisualDecoder.event(from: #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"upsert","object":{"id":"x","revision":1,"owner":"assistant","scope":"turn","kind":"scribble"}}]}}"#)
        }
        let scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        #expect(scene.objects.isEmpty)
    }

    private func apply(_ object: VoiceVisualObject, to scene: VoiceVisualScene) throws -> VoiceVisualScene {
        let event = VoiceVisualEvent(sessionId: scene.sessionId, turnId: scene.turnId, generationId: scene.generationId,
                                      sequence: scene.nextSequence, type: .visualCue,
                                      payload: .cue(VoiceVisualCue(cueId: object.id, atMs: 0, durationMs: 400, ops: [.upsert(object)])))
        return try VoiceVisualSceneReducer.apply(event, to: scene)
    }
}

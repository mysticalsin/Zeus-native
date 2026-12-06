import Foundation
import Testing
@testable import ZeusCore

@Suite struct StickyInkSceneWireTests {
    private let document = """
    {"board":"whiteboard","generationId":"g1","marks":[{"atMs":0,"durationMs":400,"id":"pen-1","points":[{"u":0.12,"v":0.7},{"u":0.46,"v":0.28}],"role":"ink","stroke":"#1C1C1C","strokeWidthPt":2.5},{"atMs":400,"durationMs":200,"id":"note-1","role":"sticky","text":"Lift","u":0.62,"v":0.3}],"sessionId":"s1","turnId":"t1","v":1}
    """

    @Test func aWhiteboardOfStickyInkProjectsPersistentMarks() throws {
        let board = try StickyInkSceneWire.decode(document)
        let again = try StickyInkSceneWire.decode(try StickyInkSceneWire.encode(board))
        #expect(again == board)
        let events = try StickyInkSceneWire.events(board)
        #expect(events.count == 2)
        #expect(events.map(\.sequence) == [0, 1])
        #expect(events.allSatisfy { $0.type == .visualCue && $0.cue?.ops.count == 1 })
        let scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        let drawn = try StickyInkSceneWire.apply(board, to: scene)
        let ink = try #require(drawn.objects["pen-1"])
        let note = try #require(drawn.objects["note-1"])
        #expect(ink.kind == .path)
        #expect(ink.scope == .persistent)
        #expect(ink.owner == .assistant)
        #expect(ink.points?.count == 2)
        #expect(ink.style?.stroke == "#1C1C1C")
        #expect(ink.style?.strokeWidthPt == 2.5)
        #expect(ink.accessibleDescription == "ink pen-1")
        #expect(note.kind == .card)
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
        scene.objects["note-1"] = VoiceVisualObject(id: "note-1", revision: 3, owner: .user, scope: .turn, kind: .card,
                                                     text: "mine", accessibleDescription: "user note")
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
        #expect(stopped.objects["pen-1"]?.kind == .path)
        #expect(stopped.objects["note-1"]?.text == "Lift")
        let refused = [
            document.replacingOccurrences(of: "\"Lift\"", with: "\"see https://example.com/note\""),
            document.replacingOccurrences(of: "\"Lift\"", with: "\"<script>alert(1)</script>\""),
            document.replacingOccurrences(of: "[{\"u\":0.12,\"v\":0.7},{\"u\":0.46,\"v\":0.28}]", with: "[{\"u\":0.2,\"v\":0.2}]"),
            document.replacingOccurrences(of: "[{\"u\":0.12,\"v\":0.7},{\"u\":0.46,\"v\":0.28}]", with: "[{\"u\":0.2,\"v\":0.2},{\"u\":0.2,\"v\":0.2}]"),
            document.replacingOccurrences(of: "\"role\":\"ink\"", with: "\"role\":\"fill\""),
            document.replacingOccurrences(of: "\"v\":1", with: "\"v\":2"),
            document.replacingOccurrences(of: "\"board\":\"whiteboard\"", with: "\"board\":\"paper\""),
            document.replacingOccurrences(of: "\"strokeWidthPt\":2.5", with: "\"strokeWidthPt\":true"),
            document.replacingOccurrences(of: "\"text\":\"Lift\"", with: "\"text\":\"Lift\",\"owner\":\"user\""),
            "{\"board\":\"whiteboard\",\"generationId\":\"g1\",\"marks\":[],\"sessionId\":\"s1\",\"shader\":\"metal\",\"turnId\":\"t1\",\"v\":1}",
        ]
        for json in refused {
            #expect(throws: (any Error).self) { try StickyInkSceneWire.decode(json) }
        }
        #expect(throws: VoiceVisualFailure.executableContent) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "\"Lift\"", with: "\"see https://example.com/note\""))
        }
        #expect(throws: VoiceVisualFailure.outOfRange("points")) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "[{\"u\":0.12,\"v\":0.7},{\"u\":0.46,\"v\":0.28}]", with: "[{\"u\":0.2,\"v\":0.2},{\"u\":0.2,\"v\":0.2}]"))
        }
        #expect(throws: VoiceVisualFailure.unknownKind) {
            try StickyInkSceneWire.decode(document.replacingOccurrences(of: "\"role\":\"ink\"", with: "\"role\":\"fill\""))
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
        let duplicated = document.replacingOccurrences(of: "\"id\":\"note-1\"", with: "\"id\":\"pen-1\"")
        #expect(throws: VoiceVisualFailure.conflictingDuplicate) {
            try StickyInkSceneWire.decode(duplicated)
        }
        #expect(scene.objects["pen-1"] == nil)
        #expect(scene.objects["flash"]?.text == "gone")
        let reversed = StickyInkBoard(sessionId: "s1", turnId: "t1", generationId: "g1", marks: [
            .sticky(id: "note-1", text: "Lift", u: 0.62, v: 0.3, atMs: 400, durationMs: 200),
            .ink(id: "pen-1", points: [VoiceVisualPoint(u: 0.12, v: 0.7), VoiceVisualPoint(u: 0.46, v: 0.28)], stroke: "#1C1C1C", strokeWidthPt: 2.5, atMs: 0, durationMs: 400),
        ])
        #expect(throws: VoiceVisualFailure.outOfRange("atMs")) {
            try StickyInkSceneWire.events(reversed)
        }
        let empty = StickyInkBoard(sessionId: "s1", turnId: "t1", generationId: "g1", marks: [])
        #expect(try StickyInkSceneWire.events(try StickyInkSceneWire.decode(try StickyInkSceneWire.encode(empty))).isEmpty)
    }
}

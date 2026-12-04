import Foundation
import Testing
@testable import ZeusCore

@Suite("HeyClicky Wave 3: 7 capture shapes, dashed rings, and v3 proposals")
struct PointingWave3Tests {
    private let session = UUID(), turn = UUID(), scene = UUID(), capture = UUID()

    private func context() -> PointingContext {
        PointingContext(
            captureID: capture,
            imageSize: .init(width: 1440, height: 900),
            candidates: [
                .init(id: "t0", role: "AXButton", label: "Share", imageRect: .init(x: 400, y: 120, width: 80, height: 32)),
                .init(id: "t1", role: "AXMenuBarItem", label: "File", imageRect: .init(x: 64, y: 8, width: 42, height: 22)),
            ]
        )
    }

    @Test func allSevenCaptureShapesAndDashedRingResolveAndValidate() throws {
        let dashedStyle = ExplanationStyle(fill: .clear, stroke: .orange, lineWidth: 2.5, opacity: 1, dashed: true, material: .matte)
        let ops: [ExplanationOperation] = [
            .create(ExplanationObject(id: "ring", space: .capture, captureID: capture,
                                      geometry: .init(kind: .ring, radius: 20), style: dashedStyle,
                                      accessibleDescription: "File step ring", targetID: "t1")),
            .create(ExplanationObject(id: "label", space: .capture, captureID: capture,
                                      geometry: .init(kind: .label), text: "Share",
                                      accessibleDescription: "Share label", targetID: "t0")),
            .create(ExplanationObject(id: "badge", space: .capture, captureID: capture,
                                      geometry: .init(kind: .badge, radius: 10), text: "1",
                                      accessibleDescription: "Step 1 badge", targetID: "t1")),
            .create(ExplanationObject(id: "arrow", space: .capture, captureID: capture,
                                      geometry: .init(kind: .arrow, points: [.init(x: 0, y: 0), .init(x: 10, y: 10)]),
                                      accessibleDescription: "Arrow to Share", targetID: "t0")),
            .create(ExplanationObject(id: "underline", space: .capture, captureID: capture,
                                      geometry: .init(kind: .underline, points: [.init(x: 0, y: 0), .init(x: 10, y: 0)]),
                                      accessibleDescription: "Underline Share", targetID: "t0")),
            .create(ExplanationObject(id: "highlight", space: .capture, captureID: capture,
                                      geometry: .init(kind: .highlight, size: .init(x: 10, y: 10)),
                                      accessibleDescription: "Highlight Share", targetID: "t0")),
            .create(ExplanationObject(id: "card", space: .capture, captureID: capture,
                                      geometry: .init(kind: .card, size: .init(x: 200, y: 72)), text: "Export as PDF",
                                      accessibleDescription: "Export card", targetID: "t0")),
        ]
        let event = ExplanationEvent(
            version: 3, sessionID: session, turnID: turn, sceneID: scene, sequence: 0,
            baseRevision: 0, revision: 1, beatID: "b0",
            speech: .init(chunkID: "b0-s", text: "Click File, then Share."),
            cues: [.init(id: "c0", operations: ops)],
            isFinal: true
        )
        let resolution = PointingSceneResolver.resolve(event, context: context())
        #expect(resolution.droppedObjects == 0)
        #expect(resolution.event.cues[0].operations.count == 7)
        try ExplanationSceneReducer.validate(resolution.event)

        if case .create(let ring) = resolution.event.cues[0].operations[0] {
            #expect(ring.style.dashed == true)
            #expect(ring.targetID == nil)
        } else {
            Issue.record("expected dashed ring")
        }
        if case .create(let underline) = resolution.event.cues[0].operations[4] {
            #expect(underline.geometry.points?.count == 2)
            #expect(underline.geometry.points?[0].x == 400)
            #expect(underline.geometry.points?[1].x == 480)
        } else {
            Issue.record("expected underline")
        }
        if case .create(let card) = resolution.event.cues[0].operations[6] {
            #expect(card.text == "Export as PDF")
            #expect(card.transform.position.x >= 494)
        } else {
            Issue.record("expected card")
        }
    }

    @Test func v3WireDecodesClosedProposalsAndRejectsThemInV1() throws {
        let json = """
        {"version":3,"sessionID":"\(session)","turnID":"\(turn)","sceneID":"\(scene)","sequence":0,\
        "baseRevision":0,"revision":1,"beatID":"b0",\
        "speech":{"chunkID":"b0-s","text":"I can copy that command."},\
        "cues":[],\
        "proposals":[{"id":"p1","kind":"action","tool":"clipboardWrite","arguments":{"text":"lp -o pdf"},"summary":"Copy PDF command"}],\
        "isFinal":true}
        """
        let decoded = try ExplanationWire.decode(Data(json.utf8), profile: .v3(candidateIDs: ["t0", "t1"]))
        #expect(decoded.proposals?.count == 1)
        #expect(decoded.proposals?[0].tool == "clipboardWrite")

        let v1JSON = json.replacingOccurrences(of: "\"version\":3", with: "\"version\":1")
        #expect(throws: ExplanationFailure.self) {
            try ExplanationWire.decode(Data(v1JSON.utf8), profile: .v1)
        }
    }
}

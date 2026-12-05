import Foundation
import Testing
@testable import ZeusCore

@Suite struct VisualPrimitiveRendererTests {
    @Test func galleryRendersPathsArrowsCardsChartsHighlightsCalloutsAndPrimitives() throws {
        let event = VisualKindGallery.event()
        #expect(try ExplanationWire.decode(try ExplanationWire.encode(event)) == event)
        let frame = VisualPrimitiveRenderer.render(try VisualKindGallery.scene())
        #expect(frame.mark("dot")?.kind == .point)
        #expect(frame.mark("spot")?.kind == .ring)
        #expect(frame.mark("frame")?.kind == .frame)
        #expect(frame.mark("hi")?.kind == .highlight)
        #expect(frame.mark("stroke")?.kind == .path)
        #expect(frame.mark("stroke")?.points.count == 3)
        #expect(frame.mark("pointer")?.kind == .arrow)
        #expect(frame.mark("rule")?.kind == .underline)
        #expect(frame.mark("card-a")?.text == "From")
        #expect(frame.mark("card-b")?.text == "To")
        let link = try #require(frame.mark("link"))
        #expect(link.kind == .connector && link.points.count == 2 && link.flatFallback == false)
        #expect(frame.mark("pill")?.kind == .pill && frame.mark("pill")?.text == "note")
        let chart = try #require(frame.mark("bars"))
        #expect(chart.chartValues == [2, 5])
        #expect(chart.text == "Example data, not measured")
        #expect(chart.chartRejected == nil)
        #expect(frame.mark("ball")?.text == "sphere")
        #expect(frame.mark("tube")?.text == "cylinder")
        #expect(frame.mark("block")?.text == "box")
        #expect(frame.mark("nozzle")?.text == "cone")
        #expect(frame.mark("nozzle")?.flatFallback == false)
        #expect(frame.mark("back-cone")?.flatFallback == true)
        #expect(frame.mark("back-cone")?.points.isEmpty == true)
        let note = try #require(frame.mark("block-note"))
        #expect(note.kind == .callout && note.text == "box" && note.flatFallback == false)
        #expect(frame.marks.contains { $0.accessibleDescription.contains("Example") })
    }

    @Test func aNonFiniteChartIsRefusedAndDrawsNoInventedBars() throws {
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 320, height: 240))
        scene.objects["bad"] = ExplanationObject(
            id: "bad",
            geometry: .init(kind: .chart, size: .init(x: 120, y: 80, z: 0), values: [.nan, 1], labels: ["x", "y"]),
            accessibleDescription: "Refused chart.")
        let frame = VisualPrimitiveRenderer.render(scene)
        let chart = try #require(frame.mark("bad"))
        #expect(chart.chartValues == nil)
        #expect(chart.points.isEmpty)
        #expect(chart.chartRejected?.isEmpty == false)
        let event = ExplanationEvent(
            sessionID: scene.sessionID, turnID: VisualKindGallery.turnID, sceneID: scene.sceneID,
            sequence: 0, baseRevision: 0, revision: 1, beatID: "bad-chart",
            speech: .init(chunkID: "bad-chart-speech", text: "A chart cannot invent a bar for a value that is not finite."),
            cues: [.init(id: "bad", operations: [.create(scene.objects["bad"]!)])], isFinal: true)
        var failure: ExplanationFailure?
        do { _ = try ExplanationSceneReducer.validate(event) }
        catch let error as ExplanationFailure { failure = error }
        guard case .invalid = failure else {
            Issue.record("expected the chart to be rejected")
            return
        }
    }

    @Test func aMissingConnectorAnchorFallsBackWithoutAPoint() {
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID)
        scene.objects["link"] = ExplanationObject(
            id: "link", geometry: .init(kind: .connector, fromID: "gone", toID: "also-gone"),
            accessibleDescription: "Connector with no endpoints.")
        let mark = VisualPrimitiveRenderer.render(scene).mark("link")
        #expect(mark?.flatFallback == true)
        #expect(mark?.points.isEmpty == true)
        #expect(mark?.chartRejected == "Missing anchor")
    }

    @Test func theCapabilityMatrixMatchesTheProtocolKinds() {
        #expect(Set(ExplanationGeometry.Kind.allCases.map(\.rawValue)) == Set(VisualCapabilityMatrix.geometryKindsOnMain))
        #expect(!VisualCapabilityMatrix.geometryKindsOnMain.contains("pill"))
        #expect(!VisualCapabilityMatrix.geometryKindsOnMain.contains("plane"))
        #expect(!VisualCapabilityMatrix.geometryKindsOnMain.contains("callout"))
        let ids = VisualCapabilityMatrix.rows.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(VisualCapabilityMatrix.rows.allSatisfy { $0.evidence == "proposed" })
        #expect(VisualCapabilityMatrix.rows.allSatisfy { ["tested", "unsupported", "notStarted"].contains($0.status) })
        #expect(VisualCapabilityMatrix.rows.contains { $0.id == "spec-F22" && $0.status == "tested" })
        #expect(VisualCapabilityMatrix.rows.contains { $0.id == "spec-F19" && $0.status == "unsupported" })
        #expect(VisualCapabilityMatrix.rows.contains { $0.id == "spec-F23" && $0.status == "notStarted" })
        #expect(VisualCapabilityMatrix.protocolMergeNotes.joined(separator: " ").contains("947"))
        #expect(VisualCapabilityMatrix.protocolMergeNotes.joined(separator: " ").contains("No geometry kind was added"))
        #expect(PlaybackClockStub.note.contains("not run") || PlaybackClockStub.note.contains("not an") || PlaybackClockStub.note.contains("Live provider"))
    }
}

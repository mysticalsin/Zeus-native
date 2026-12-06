import Foundation
import Testing
@testable import ZeusCore

@Suite struct LiveMarkSpeechTests {
    private func scene() -> ExplanationScene {
        var scene = ExplanationScene(sessionID: UUID(uuidString: "10000000-0000-4000-8000-0000000000c1")!,
                                     sceneID: UUID(uuidString: "20000000-0000-4000-8000-0000000000c1")!,
                                     canvasSize: .init(width: 800, height: 600))
        scene.objects["zzz-card"] = ExplanationObject(
            id: "zzz-card",
            geometry: .init(kind: .card, size: .init(x: 220, y: 64, z: 0)),
            transform: .init(position: .init(x: 40, y: 20, z: 0)),
            text: "Ramp jump\nThe car follows a ballistic arc.",
            accessibleDescription: "Ramp jump. The car follows a ballistic arc.",
            reveal: 0.4)
        scene.objects["force"] = ExplanationObject(
            id: "force",
            geometry: .init(kind: .chart, size: .init(x: 180, y: 100, z: 0), values: [2, 5], labels: ["alpha", "beta"],
                            axis: ExplanationChartAxis(scale: .linear, units: "N", includeZero: true, source: .example)),
            transform: .init(position: .init(x: 40, y: 180, z: 0)),
            accessibleDescription: "Example chart.")
        scene.objects["zzz-label"] = ExplanationObject(
            id: "zzz-label",
            geometry: .init(kind: .label),
            transform: .init(position: .init(x: 40, y: 300, z: 0)),
            text: "Export as PDF",
            accessibleDescription: "A label on the screen")
        scene.objects["aaa-ring"] = ExplanationObject(
            id: "aaa-ring",
            geometry: .init(kind: .ring, radius: 18),
            transform: .init(position: .init(x: 80, y: 420, z: 0)),
            accessibleDescription: "Ring on the control.")
        scene.objects["link"] = ExplanationObject(
            id: "link",
            geometry: .init(kind: .connector, fromID: "missing", toID: "also-missing"),
            transform: .init(position: .init(x: 40, y: 520, z: 0)),
            accessibleDescription: "Connector.")
        scene.objects["mmm-hidden"] = ExplanationObject(
            id: "mmm-hidden", geometry: .init(kind: .point, radius: 4),
            accessibleDescription: "Hidden point.", reveal: 0)
        scene.objects["mmm-clear"] = ExplanationObject(
            id: "mmm-clear", geometry: .init(kind: .point, radius: 4),
            style: .init(opacity: 0), accessibleDescription: "Invisible point.")
        scene.objects["mmm-group"] = ExplanationObject(
            id: "mmm-group", geometry: .init(kind: .group),
            accessibleDescription: "Group container.")
        return scene
    }

    @Test func theSpokenSentenceFollowsDrawnMarksInReadingOrder() {
        let spoken = LiveMarkSpeech.sentence(scene: scene(), reduceMotion: false)
        #expect(spoken == "Ramp jump. Example chart. Example data, not measured. Units N. A label on the screen. Export as PDF. Ring on the control. Connector. Missing anchor.")
        #expect(!spoken.contains("ballistic"))
        #expect(!spoken.contains("Hidden point"))
        #expect(!spoken.contains("Invisible point"))
        #expect(!spoken.contains("Group container"))
        let card = spoken.range(of: "Ramp jump")
        let ring = spoken.range(of: "Ring on the control")
        #expect(card != nil && ring != nil && card!.lowerBound < ring!.lowerBound)
    }

    @Test func reduceMotionSpeaksTheCardBodyThatAPartialRevealHides() {
        let spoken = LiveMarkSpeech.sentence(scene: scene(), reduceMotion: true)
        #expect(spoken.hasPrefix("Ramp jump. The car follows a ballistic arc."))
        #expect(spoken.contains("Units N."))
        #expect(!spoken.contains("Hidden point"))
    }

    @Test func anEmptySceneSaysNothing() {
        let scene = ExplanationScene(sessionID: UUID(), sceneID: UUID())
        #expect(LiveMarkSpeech.sentence(scene: scene) == "")
    }
}

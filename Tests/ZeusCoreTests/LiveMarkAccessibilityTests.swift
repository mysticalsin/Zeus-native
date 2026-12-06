import Foundation
import Testing
@testable import ZeusCore

@Suite struct LiveMarkAccessibilityTests {
    @Test func liveMarksNameTheRoadsterLabelsWithoutAdvancing() throws {
        #expect(LiveMarkAccessibility.performsUserAction == false)
        var player = RoadsterPlayer()
        player.clock.seek(to: 0.5)
        let opening = LiveMarkAccessibility.announcement(try player.frame().marks)
        #expect(opening.contains("Ground line."))
        #expect(opening.contains("illustrative car"))
        #expect(!opening.contains("hypothetical hover"))
        #expect(!opening.contains("Upward reaction force"))
        #expect(!opening.lowercased().contains("walkthrough"))
        #expect(!opening.contains("Pause, skip"))
        #expect(!opening.contains("advanced"))

        player.clock.seek(to: 30)
        let done = LiveMarkAccessibility.announcement(try player.frame().marks)
        #expect(done.contains("ramp jump"))
        #expect(done.contains("hypothetical hover"))
        #expect(done.contains("Upward reaction force."))
        #expect(done.contains("Ballistic arc after the car leaves the ramp."))
        #expect(done.components(separatedBy: "Downward airflow.").count - 1 == 1)
        #expect(!done.lowercased().contains("walkthrough"))
        #expect(!done.contains("Pause, skip"))
        #expect(!done.contains("receipt"))
        #expect(LiveMarkAccessibility.performsUserAction == false)
    }

    @Test func aHiddenMarkAndAnEmptyDrawingSayNothing() throws {
        let blank = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 320, height: 240))
        #expect(LiveMarkAccessibility.announcement(scene: blank, reduceMotion: true) == "")

        var scene = blank
        scene.objects["hidden"] = ExplanationObject(
            id: "hidden",
            geometry: .init(kind: .label),
            text: "later",
            accessibleDescription: "Hidden until its word.",
            reveal: 0)
        scene.objects["shown"] = ExplanationObject(
            id: "shown",
            geometry: .init(kind: .label),
            text: "now",
            accessibleDescription: "Visible label.")
        let spoken = LiveMarkAccessibility.announcement(scene: scene)
        #expect(spoken.contains("Visible label."))
        #expect(!spoken.contains("Hidden until its word."))
        #expect(!spoken.contains("Shown at once."))

        let direct = LiveMarkAccessibility.announcement([
            VisualDrawMark(id: "gone", kind: .callout, accessibleDescription: "Still hidden.", reveal: 0),
            VisualDrawMark(id: "here", kind: .callout, accessibleDescription: "On screen."),
        ])
        #expect(direct == "On screen.")
    }

    @Test func guidanceNamesTheGestureAndDoesNotPerformIt() {
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 400, height: 300))
        scene.objects["go"] = ExplanationObject(
            id: "go",
            geometry: .init(kind: .badge, radius: 16),
            text: "click",
            accessibleDescription: "Share button.")
        let spoken = LiveMarkAccessibility.announcement(scene: scene)
        #expect(spoken.contains("Share button."))
        #expect(spoken.contains("Guidance only. The click is not performed."))
        #expect(!spoken.contains("completed"))
        #expect(!spoken.contains("receipt"))
        #expect(!spoken.contains("advanced"))
        #expect(LiveMarkAccessibility.performsUserAction == false)

        let claimed = LiveMarkAccessibility.announcement([
            VisualDrawMark(id: "save", kind: .ring, accessibleDescription: "Press Save.", performsAction: true),
        ])
        #expect(claimed.contains("Press Save."))
        #expect(claimed.contains("The action was not performed."))
    }

    @Test func reducedMotionSaysShownAtOnceOnce() throws {
        var reduced = RoadsterPlayer(reduceMotion: true)
        reduced.clock.seek(to: RoadsterFixture.phraseStart("ramp") + 0.05)
        let spoken = LiveMarkAccessibility.announcement(try reduced.frame().marks, reduceMotion: true)
        #expect(spoken.hasPrefix("Shown at once. "))
        #expect(spoken.components(separatedBy: "Shown at once.").count - 1 == 1)
        #expect(spoken.contains("Slope for the ramp jump."))
        #expect(!spoken.contains("hypothetical hover"))
    }

    @Test func aRefusedChartDoesNotInventValues() {
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 320, height: 240))
        scene.objects["bad"] = ExplanationObject(
            id: "bad",
            geometry: .init(kind: .chart, size: .init(x: 120, y: 80, z: 0),
                            values: [.nan, 4242], labels: ["x", "y"]),
            accessibleDescription: "Refused chart.")
        let refused = LiveMarkAccessibility.announcement(scene: scene)
        #expect(refused.contains("Refused chart."))
        #expect(refused.contains("Chart refused."))
        #expect(refused.contains("A value is not a finite number."))
        #expect(!refused.contains("4242"))

        scene.objects["bars"] = ExplanationObject(
            id: "bars",
            geometry: .init(kind: .chart, size: .init(x: 200, y: 120, z: 0),
                            values: [2, 5], labels: ["alpha", "beta"],
                            axis: .init(scale: .linear, units: "meters", source: .example)),
            accessibleDescription: "Supplied series.")
        scene.objects["bad"] = nil
        let chart = LiveMarkAccessibility.announcement(scene: scene)
        #expect(chart.contains("Supplied series."))
        #expect(chart.contains("Example data, not measured."))
        #expect(chart.contains("Units meters."))
        #expect(!chart.contains("4242"))
    }

    @Test func aMissingPhotoSaysItIsUnavailable() {
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 320, height: 240))
        scene.objects["shot"] = ExplanationObject(
            id: "shot",
            geometry: .init(kind: .image, size: .init(x: 80, y: 60, z: 0)),
            accessibleDescription: "Licensed photo.",
            assetID: "missing")
        let assets = [
            "missing": VisualAssetRecord(id: "missing", kind: .licensed, pixelWidth: 80, pixelHeight: 60,
                                         attribution: "Studio credit.", bytesPresent: false),
        ]
        let spoken = LiveMarkAccessibility.announcement(scene: scene, assets: assets)
        #expect(spoken.contains("Licensed photo."))
        #expect(spoken.contains("Image unavailable."))
        #expect(spoken.contains("Studio credit."))
        #expect(!spoken.contains("Drawn flat."))
    }

    @Test func repeatedDescriptionsAreSpokenOnce() {
        let spoken = LiveMarkAccessibility.announcement([
            VisualDrawMark(id: "a", kind: .arrow, accessibleDescription: "Downward airflow."),
            VisualDrawMark(id: "b", kind: .arrow, accessibleDescription: "Downward airflow."),
            VisualDrawMark(id: "c", kind: .primitive, accessibleDescription: "Downward airflow."),
        ])
        #expect(spoken == "Downward airflow.")
    }

    @Test func screenPinsKeepTheirLabelsAndARingOrInkIsNamed() {
        let pins = LiveMarkAccessibility.screenMarks(pins: ["Mark 1, Save", "Mark 2, Close"])
        #expect(pins.label == "Mark 1, Save, Mark 2, Close")
        #expect(pins.announcement == "Mark 1, Save. Mark 2, Close")

        let ring = LiveMarkAccessibility.screenMarks(pins: [], pointerRing: true, reduceMotion: true)
        #expect(ring.label == "Pointing ring")
        #expect(ring.announcement == "Shown at once. Pointing ring")

        let ink = LiveMarkAccessibility.screenMarks(pins: ["Mark 1, Save"], inkStroke: true)
        #expect(ink.label == "Mark 1, Save, Ink on the screen")
        #expect(ink.announcement == "Mark 1, Save. Ink on the screen")

        let blank = LiveMarkAccessibility.screenMarks(pins: ["  "], reduceMotion: true)
        #expect(blank.label == "")
        #expect(blank.announcement == "")
    }
}

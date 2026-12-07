import Foundation
import Testing
@testable import ZeusCore

@Suite struct VisualMarkLabelTests {
    private func scene() -> ExplanationScene {
        ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                         canvasSize: .init(width: 640, height: 480))
    }

    @Test func anUpwardArrowSaysUpAndAHiddenMarkStaysOutOfTheSummary() throws {
        #expect(VisualMarkLabel.performsUserAction == false)
        var player = RoadsterPlayer()
        player.clock.seek(to: 0.5)
        let opening = VisualMarkLabel.summary(scene: try player.admittedScene())
        #expect(opening.contains("Flat ground"))
        #expect(opening.contains("illustrative car"))
        #expect(!opening.contains("Upward reaction force"))
        #expect(!opening.contains("hypothetical hover"))
        #expect(!opening.lowercased().contains("walkthrough"))
        #expect(!opening.contains("advanced"))
        #expect(!opening.contains("receipt"))

        player.clock.seek(to: 30)
        let doneScene = try player.admittedScene()
        let done = VisualMarkLabel.summary(scene: doneScene)
        #expect(done.contains("Arrow."))
        #expect(done.contains("Upward reaction force."))
        #expect(done.contains("Up."))
        #expect(!done.contains("920"))
        #expect(!done.contains("350"))
        #expect(done.components(separatedBy: "Downward airflow.").count - 1 == 1)
        #expect(!done.lowercased().contains("walkthrough"))
        #expect(!done.contains("Pause, skip"))
        #expect(VisualMarkLabel.performsUserAction == false)

        var hiddenScene = scene()
        hiddenScene.objects["later"] = ExplanationObject(
            id: "later", geometry: .init(kind: .label), text: "later",
            accessibleDescription: "Still hidden.", reveal: 0)
        hiddenScene.objects["now"] = ExplanationObject(
            id: "now", geometry: .init(kind: .label), text: "now",
            accessibleDescription: "Visible label.")
        let mixed = VisualMarkLabel.summary(scene: hiddenScene)
        #expect(mixed.contains("Visible label."))
        #expect(!mixed.contains("Still hidden."))
        #expect(VisualMarkLabel.catalog(scene: hiddenScene)["later"]?.label == "Hidden. Still hidden.")
    }

    @Test func aRefusedChartDoesNotSpeakTheRejectedNumber() {
        var chartScene = scene()
        chartScene.objects["bad"] = ExplanationObject(
            id: "bad",
            geometry: .init(kind: .chart, size: .init(x: 120, y: 80, z: 0),
                            values: [.nan, 4242], labels: ["x", "y"]),
            accessibleDescription: "Refused chart.")
        let spoken = VisualMarkLabel.summary(scene: chartScene)
        #expect(spoken.contains("Refused chart."))
        #expect(spoken.contains("Chart."))
        #expect(!spoken.contains("4242"))
        #expect(!spoken.lowercased().contains("nan"))
        let row = VisualMarkLabel.catalog(scene: chartScene)["bad"]
        #expect(row?.value.contains("4242") == false)
        #expect(row?.spoken.contains("4242") == false)
        #expect(row?.hint.contains("performed") != true)
    }

    @Test func anAcceptedChartSpeaksEachBarOnce() {
        var chartScene = scene()
        chartScene.objects["bars"] = ExplanationObject(
            id: "bars",
            geometry: .init(kind: .chart, size: .init(x: 200, y: 120, z: 0),
                            values: [2, 5], labels: ["alpha", "beta"],
                            axis: .init(scale: .linear, units: "meters", source: .example)),
            accessibleDescription: "Supplied series.")
        let row = VisualMarkLabel.catalog(scene: chartScene)["bars"]
        #expect(row?.label.contains("Chart.") == true)
        #expect(row?.label.contains("Supplied series.") == true)
        #expect(row?.value.contains("alpha, 2 meters.") == true)
        #expect(row?.value.contains("beta, 5 meters.") == true)
        #expect(row?.value.contains("Example data, not measured.") == true)
        #expect(row?.value.components(separatedBy: "Example data, not measured.").count == 2)
        #expect(row?.spoken.contains("4242") == false)

        chartScene.objects["when"] = ExplanationObject(
            id: "when",
            geometry: .init(kind: .timeline, size: .init(x: 200, y: 80, z: 0),
                            values: [1, 3], labels: ["start", "end"]),
            accessibleDescription: "Two moments.")
        let timeline = VisualMarkLabel.catalog(scene: chartScene)["when"]
        #expect(timeline?.label.contains("Timeline.") == true)
        #expect(timeline?.value.contains("start, 1.") == true)
        #expect(timeline?.value.contains("Axis does not start at zero") == false)
    }

    @Test func visualMarkGuidanceNamesTheGestureAndDoesNotPerformIt() {
        var badgeScene = scene()
        badgeScene.objects["go"] = ExplanationObject(
            id: "go",
            geometry: .init(kind: .badge, radius: 16),
            text: "click",
            accessibleDescription: "Share button.")
        let row = VisualMarkLabel.catalog(scene: badgeScene)["go"]
        #expect(row?.label.contains("Badge.") == true)
        #expect(row?.label.contains("Share button.") == true)
        #expect(row?.hint == "Guidance only. The click is not performed.")
        #expect(row?.spoken.contains("completed") == false)
        #expect(row?.spoken.contains("receipt") == false)
        #expect(row?.spoken.contains("advanced") == false)
        #expect(VisualMarkLabel.performsUserAction == false)

        let claimed = VisualMarkLabel.words(VisualDrawMark(
            id: "save", kind: .ring, accessibleDescription: "Press Save.", performsAction: true))
        #expect(claimed.label.contains("Press Save.") == true)
        #expect(claimed.hint.contains("The action was not performed.") == true)

        let flat = VisualMarkLabel.words(VisualDrawMark(
            id: "back", kind: .primitive, text: "cone", accessibleDescription: "Rear cone.", flatFallback: true))
        #expect(flat.label.contains("Cone."))
        #expect(flat.hint == "Drawn flat.")

        var linkScene = scene()
        linkScene.objects["link"] = ExplanationObject(
            id: "link", geometry: .init(kind: .connector, fromID: "gone", toID: "also-gone"),
            accessibleDescription: "Connector with no endpoints.")
        let link = VisualMarkLabel.catalog(scene: linkScene)["link"]
        #expect(link?.value.contains("Missing anchor.") == true)
        #expect(link?.hint.contains("Drawn flat") == false)
        #expect(link?.spoken.contains("gone") == false)
    }

    @Test func reducedMotionPrefixesOnceAndAnEmptySceneStaysQuiet() throws {
        let empty = VisualMarkLabel.summary(scene: scene(), reduceMotion: true)
        #expect(empty == "")
        var reduced = RoadsterPlayer(reduceMotion: true)
        reduced.clock.seek(to: RoadsterFixture.phraseStart("ramp") + 0.05)
        let spoken = VisualMarkLabel.summary(scene: try reduced.admittedScene(), reduceMotion: true)
        #expect(spoken.hasPrefix("Shown at once. "))
        #expect(spoken.components(separatedBy: "Shown at once.").count - 1 == 1)
        #expect(spoken.contains("Slope for the ramp jump."))
    }

    @Test func aPhotoFailureIsSpokenOnlyWhenTheAssetIsKnown() {
        var photoScene = scene()
        photoScene.objects["shot"] = ExplanationObject(
            id: "shot",
            geometry: .init(kind: .image, size: .init(x: 80, y: 60, z: 0)),
            accessibleDescription: "Licensed photo.",
            assetID: "missing")
        let unknown = VisualMarkLabel.summary(scene: photoScene)
        #expect(unknown.contains("Licensed photo."))
        #expect(!unknown.contains("Image unavailable"))
        #expect(!unknown.contains("Drawn flat."))

        let assets = [
            "missing": VisualAssetRecord(id: "missing", kind: .licensed, pixelWidth: 80, pixelHeight: 60,
                                         attribution: "Studio credit.", bytesPresent: false),
        ]
        let known = VisualMarkLabel.summary(scene: photoScene, assets: assets)
        #expect(known.contains("Licensed photo."))
        #expect(known.contains("Image unavailable."))
        #expect(known.contains("Studio credit."))
        #expect(!known.contains("Drawn flat."))
    }

    @Test func aScaledArrowSaysLargerWithoutCoordinates() {
        var arrowScene = scene()
        arrowScene.objects["thrust"] = ExplanationObject(
            id: "thrust",
            geometry: .init(kind: .arrow, points: [.init(x: 0, y: 40, z: 0), .init(x: 0, y: 0, z: 0)]),
            transform: .init(position: .init(x: 80, y: 90, z: 0), scale: .init(x: 1.75, y: 1.75, z: 1)),
            accessibleDescription: "Upward reaction force.")
        let row = VisualMarkLabel.catalog(scene: arrowScene)["thrust"]
        #expect(row?.value.contains("Up.") == true)
        #expect(row?.value.contains("Larger.") == true)
        #expect(row?.spoken.contains("1.75") == false)
        #expect(row?.spoken.contains("40") == false)
        #expect(row?.spoken.contains("80") == false)
        #expect(row?.spoken.contains("90") == false)

        let quiet = VisualMarkLabel.catalog(scene: arrowScene)["missing"]
        #expect(quiet == nil)
        let hidden = VisualMarkLabel.concealed("Still hidden.")
        #expect(hidden.label == "Hidden. Still hidden.")
        #expect(hidden.spoken.contains("on screen") == false)
    }

    @Test func repeatedWordingIsSpokenOnce() {
        var doubled = scene()
        doubled.objects["a"] = ExplanationObject(
            id: "a",
            geometry: .init(kind: .arrow, points: [.init(x: 0, y: 0, z: 0), .init(x: 0, y: 30, z: 0)]),
            accessibleDescription: "Downward airflow.")
        doubled.objects["b"] = ExplanationObject(
            id: "b",
            geometry: .init(kind: .arrow, points: [.init(x: 20, y: 0, z: 0), .init(x: 20, y: 30, z: 0)]),
            accessibleDescription: "Downward airflow.")
        let spoken = VisualMarkLabel.summary(scene: doubled)
        #expect(spoken.components(separatedBy: "Downward airflow.").count - 1 == 1)
        #expect(spoken.contains("Down."))
    }
}

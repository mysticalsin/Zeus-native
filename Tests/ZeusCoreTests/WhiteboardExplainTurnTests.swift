import Foundation
import Testing
@testable import ZeusCore

@Suite("WhiteboardExplainProtocol and streaming parser")
struct WhiteboardExplainTurnTests {
    @Test func shouldUseVisualExplainMatchesConceptQueriesAndExcludesActions() {
        #expect(WhiteboardExplainProtocol.shouldUseVisualExplain("explain how things can fly"))
        #expect(WhiteboardExplainProtocol.shouldUseVisualExplain("Explain how airplanes fly"))
        #expect(WhiteboardExplainProtocol.shouldUseVisualExplain("how do airplanes fly"))
        #expect(WhiteboardExplainProtocol.shouldUseVisualExplain("how does photosynthesis work"))
        #expect(WhiteboardExplainProtocol.shouldUseVisualExplain("draw how a jet engine works"))
        #expect(WhiteboardExplainProtocol.shouldUseVisualExplain("diagram TCP three way handshake"))
        #expect(WhiteboardExplainProtocol.shouldUseVisualExplain("what is a mutex"))

        #expect(!WhiteboardExplainProtocol.shouldUseVisualExplain("what is the time"))
        #expect(!WhiteboardExplainProtocol.shouldUseVisualExplain("what is the weather in Paris"))
        #expect(!WhiteboardExplainProtocol.shouldUseVisualExplain("how can I open Safari"))
        #expect(!WhiteboardExplainProtocol.shouldUseVisualExplain("open Safari"))
        #expect(!WhiteboardExplainProtocol.shouldUseVisualExplain("point at the password"))
        #expect(!WhiteboardExplainProtocol.shouldUseVisualExplain("draw on screen is on"))
        #expect(!WhiteboardExplainProtocol.shouldUseVisualExplain("what is on my screen"))
        #expect(!WhiteboardExplainProtocol.shouldUseVisualExplain("explain this error"))
        #expect(!WhiteboardExplainProtocol.shouldUseVisualExplain("walk me through exporting a PDF"))
        #expect(!WhiteboardExplainProtocol.shouldUseVisualExplain("show me how to change the wifi"))
        #expect(WhiteboardExplainProtocol.isLiveScreenOrWalkthroughAsk("explain this chart on my screen"))
        #expect(WhiteboardExplainProtocol.isLiveScreenOrWalkthroughAsk("guide me through creating a rule"))
        #expect(!WhiteboardExplainProtocol.isLiveScreenOrWalkthroughAsk("explain how airplanes fly"))
    }

    @Test func streamParserEmitsNDJSONBeatsIncrementally() throws {
        var parser = WhiteboardExplainStreamParser(fallbackTitle: "Flight")
        let line1 = #"{"title":"How Airplanes Fly","say":"A curved wing is called an airfoil.","marks":[{"id":"wing","kind":"path","points":[[0.2,0.55],[0.45,0.44],[0.7,0.54],[0.2,0.55]],"color":"orange","fillOpacity":0.2},{"id":"lbl-wing","kind":"label","x":0.42,"y":0.62,"text":"Airfoil Wing","color":"white"}]}"# + "\n"
        let line2 = #"{"say":"Faster airflow over the top creates lower pressure and Lift.","marks":[{"id":"lift","kind":"arrow","points":[[0.46,0.46],[0.46,0.22]],"color":"green","lineWidth":4.5,"pulse":true},{"id":"lbl-lift","kind":"badge","x":0.48,"y":0.2,"text":"LIFT","color":"green"}]}"# + "\n"

        let first = parser.feed(String(line1.prefix(40)))
        #expect(first.isEmpty)
        let afterLine1 = parser.feed(String(line1.dropFirst(40)))
        #expect(afterLine1.count == 1)
        #expect(parser.title == "How Airplanes Fly")
        #expect(afterLine1[0].marks.count == 2)

        let afterLine2 = parser.feed(line2)
        #expect(afterLine2.count == 1)
        #expect(afterLine2[0].marks.first?.kind == .arrow)
        #expect(afterLine2[0].marks.first?.pulse == true)

        let finished = parser.finish()
        let plan = try #require(finished)
        #expect(plan.title == "How Airplanes Fly")
        #expect(plan.beats.count == 2)
        #expect(plan.spokenText.contains("airfoil"))
        #expect(plan.spokenText.contains("Lift"))
    }

    @Test func streamParserRecoversMonolithicJSONWrappedInCodeFences() throws {
        let fenced = """
        ```json
        {
          "title": "Four Forces of Flight",
          "beats": [
            {
              "say": "Lift counters Weight while Thrust counters Drag.",
              "marks": [
                {"id": "lift", "kind": "arrow", "points": [[0.5, 0.5], [0.5, 0.2]], "color": "emerald"},
                {"id": "bad-arrow", "kind": "arrow", "points": [[0.5, 0.5]], "color": "red"},
                {"id": "card", "kind": "card", "x": 0.65, "y": 0.7, "w": 0.25, "h": 0.1, "text": "Lift > Weight = Climb"}
              ]
            }
          ]
        }
        ```
        """
        let plan = try #require(WhiteboardExplainProtocol.parse(fenced))
        #expect(plan.title == "Four Forces of Flight")
        #expect(plan.beats.count == 1)
        // Malformed single-point arrow is dropped while valid marks survive.
        #expect(plan.beats[0].marks.count == 2)
        #expect(plan.beats[0].marks[0].id == "lift")
        #expect(plan.beats[0].marks[1].kind == .card)
    }

    @Test func buildMarksClampsCoordinatesNormalizesColorsAndKeepsTurnScope() {
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 1440, height: 900, backingScale: 2)
        let beat = WhiteboardExplainProtocol.Beat(
            title: "Flight",
            say: "Airflow bends over the wing.",
            marks: [
                WhiteboardExplainProtocol.MarkSpec(
                    id: "Airflow Top!",
                    kind: .arrow,
                    points: [[-0.5, 1.8], [0.5, 0.4]],
                    color: "emerald",
                    dashed: true,
                    roughness: 0.6,
                    lineWidth: 10,
                    revealMs: 500,
                    pulse: true
                ),
                WhiteboardExplainProtocol.MarkSpec(
                    id: "lbl",
                    kind: .badge,
                    x: 0.5,
                    y: 0.25,
                    text: "Lift",
                    color: "unknown-color"
                ),
            ]
        )
        let projected = WhiteboardExplainProtocol.buildMarks(for: beat, beatIndex: 0, display: display)
        #expect(projected.count == 2)
        let arrow = projected[0].mark
        #expect(arrow.owner == .assistant)
        #expect(arrow.scope == .turn)
        #expect(arrow.style.stroke == "green")
        #expect(arrow.style.lineWidth == 6.0)
        #expect(arrow.points[0].x >= 0.06 * 1440 - 0.1)
        #expect(arrow.points[0].y <= 0.94 * 900 + 0.1)
        #expect(arrow.style.isValid)

        let badge = projected[1].mark
        #expect(badge.style.stroke == "blue")
        #expect(badge.style.isValid)
    }

    @Test func whiteboardSceneLinkProjectsConnectorsWithPoints() throws {
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 1000, height: 800, backingScale: 2)
        var scene = VoiceVisualScene(sessionId: "s", turnId: "t", generationId: "g")
        scene.objects["link1"] = VoiceVisualObject(
            id: "link1",
            revision: 1,
            owner: .assistant,
            scope: .turn,
            kind: .connector,
            points: [VoiceVisualPoint(u: 0.2, v: 0.3), VoiceVisualPoint(u: 0.7, v: 0.6)],
            accessibleDescription: "Connects wing to lift"
        )
        let placed = WhiteboardSceneLink.place(scene, on: display)
        #expect(placed.skipped.isEmpty)
        #expect(placed.projection.objects.count == 1)
        #expect(placed.projection.objects[0].id == "link1")
    }

    @Test func followUpDetectionAndContinuingPromptLayerOnActiveDrawing() {
        #expect(WhiteboardExplainProtocol.shouldContinueVisualExplain("now add drag", hasActiveDrawing: true))
        #expect(WhiteboardExplainProtocol.shouldContinueVisualExplain("what about turbulence", hasActiveDrawing: true))
        #expect(WhiteboardExplainProtocol.shouldContinueVisualExplain("zoom in on the trailing edge", hasActiveDrawing: true))
        #expect(!WhiteboardExplainProtocol.shouldContinueVisualExplain("now add drag", hasActiveDrawing: false))
        #expect(!WhiteboardExplainProtocol.shouldContinueVisualExplain("add a reminder to buy milk", hasActiveDrawing: true))
        #expect(!WhiteboardExplainProtocol.shouldContinueVisualExplain("what about tomorrow's weather", hasActiveDrawing: true))
        #expect(!WhiteboardExplainProtocol.shouldContinueVisualExplain("add a note about lunch", hasActiveDrawing: true))
        #expect(!WhiteboardExplainProtocol.shouldContinueVisualExplain("what is the time", hasActiveDrawing: true))

        // Non-ASCII mark IDs strip down to valid ASCII and huge revealMs clamps without trapping.
        let trickyLine = #"{"say":"Check flow.","marks":[{"id":"aérodynamique-1","kind":"arrow","points":[[0.2,0.5],[0.8,0.5]],"revealMs":1e20}]}"#
        let parsedBeat = WhiteboardExplainProtocol.parseBeatLine(trickyLine)
        #expect(parsedBeat != nil)
        if let parsedBeat {
            let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 1200, height: 800, backingScale: 2)
            let built = WhiteboardExplainProtocol.buildMarks(for: parsedBeat, beatIndex: 0, display: display)
            #expect(built.count == 1)
            #expect(built[0].mark.id == "arodynamique-1")
            #expect(built[0].revealMs == 1400)
        }

        let prompt = WhiteboardExplainProtocol.systemPrompt(
            for: "now add drag",
            continuingTitle: "How Wings Create Lift",
            existingMarks: ["wing (path)", "lift (arrow)"]
        )
        #expect(prompt.contains("FOLLOW-UP MODE"))
        #expect(prompt.contains("How Wings Create Lift"))
        #expect(prompt.contains("wing (path)"))
        #expect(prompt.contains("Excalidraw-style"))
    }
}

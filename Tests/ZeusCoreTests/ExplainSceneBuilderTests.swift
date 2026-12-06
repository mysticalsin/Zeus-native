import Foundation
import Testing
@testable import ZeusCore

@Suite struct ExplainSceneBuilderTests {
    @Test func anArbitraryRequestBuildsTheSamePrimitivesAsTheRoadsterFixture() throws {
        let roadster = try #require(ExplainSceneBuilder.plan(for: "How could a Tesla Roadster appear to fly?"))
        let lever = try #require(ExplainSceneBuilder.plan(for: "Explain how a lever lifts a load"))
        let contrast = try #require(ExplainSceneBuilder.plan(for: "Explain lift versus weight"))
        #expect(ExplainSceneBuilder.plan(for: "explain") == nil)
        #expect(ExplainSceneBuilder.plan(for: "open Safari") == nil)
        #expect(ExplainSceneBuilder.plan(for: "point at the password") == nil)
        #expect(ExplainSceneBuilder.plan(for: "How can I open Safari") == nil)

        #expect(roadster.subject == "tesla roadster")
        #expect(roadster.asked == "fly")
        #expect(lever.subject.contains("lever"))
        #expect(!lever.subject.contains("roadster"))
        #expect(roadster.events != RoadsterFixture.buildEvents)
        #expect(roadster.events != lever.events)
        let short = try #require(ExplainSceneBuilder.plan(for: "What is a lever"))
        #expect(pathCount(lever) > pathCount(short))
        #expect(pathCount(short) >= 2)
        for plan in [roadster, lever, contrast] {
            let placed = try placedScene(plan)
            let subjectCard = try #require(rect(placed, "subject-card"))
            let body = try #require(rect(placed, "subject-body"))
            #expect(subjectCard.overlaps(body) == false)
            if let closing = rect(placed, "closing-card") {
                #expect(subjectCard.overlaps(closing) == false)
                #expect(closing.y > body.maxY)
            }
        }

        for plan in [roadster, lever, contrast] {
            let speech = plan.events.map(\.speech.text).joined(separator: " ")
            #expect(speech.contains("illustration") || speech.contains("not a measurement") || speech.contains("does not prove"))
            #expect(!speech.lowercased().contains("horsepower"))
            #expect(!speech.lowercased().contains("it flies"))
            for event in plan.events {
                #expect(try ExplanationWire.decode(try ExplanationWire.encode(event)) == event)
            }
            var scene = ExplanationScene(sessionID: plan.sessionID, sceneID: plan.sceneID, canvasSize: plan.canvas)
            for event in plan.events {
                scene = try ExplanationSceneReducer.applying(event, to: scene, activeTurn: event.turnID)
            }
            let kinds = Set(scene.objects.values.map { $0.geometry.kind })
            #expect(kinds.isSuperset(of: [.highlight, .path, .arrow, .card]))
        }

        var player = ExplainScenePlayer(plan: lever)
        player.clock.seek(to: 100)
        let frame = try player.frame()
        #expect(frame.mark("mechanism-path")?.kind == .path)
        #expect(frame.mark("direction-arrow")?.kind == .arrow)
        #expect(frame.mark("subject-highlight")?.kind == .highlight)
        #expect(frame.mark("subject-card")?.text?.contains("lever") == true)
        #expect(frame.mark("subject-card")?.text?.contains("ramp jump") == false)
        #expect(frame.mark("direction-label")?.text == "load")

        let scene = try player.admittedScene()
        let follow = try #require(ExplainSceneBuilder.followUp("make the arrow larger", on: scene, baseRevision: scene.revision))
        let after = try ExplanationSceneReducer.applying(follow, to: scene, activeTurn: follow.turnID)
        #expect(after.objects["direction-arrow"]?.transform.scale.x == ExplainSceneBuilder.arrowScale)
        #expect(after.objects["mechanism-path"] == scene.objects["mechanism-path"])
        #expect(after.objects["subject-card"] == scene.objects["subject-card"])
        #expect(ExplainSceneBuilder.followUp("open the door", on: scene, baseRevision: scene.revision) == nil)

        var goldenPlayer = ExplainScenePlayer(plan: RoadsterFixture.plan)
        goldenPlayer.clock.seek(to: 100)
        #expect(try goldenPlayer.frame().mark("ramp-card")?.text == "ramp jump")
        #expect(try goldenPlayer.frame().mark("hover-card")?.text == "hypothetical hover")
        #expect(contrast.events.contains { $0.speech.text.contains("lift") && $0.speech.text.contains("weight") })

        let goldenScene = try goldenPlayer.admittedScene()
        let named = try #require(ExplainSceneBuilder.followUp("make the upward arrow larger", on: goldenScene,
                                                              baseRevision: goldenScene.revision))
        let patched = try ExplanationSceneReducer.applying(named, to: goldenScene, activeTurn: named.turnID)
        #expect(patched.objects["thrust"]?.transform.scale.x == ExplainSceneBuilder.arrowScale)
        #expect(patched.objects["air-1"]?.transform.scale == goldenScene.objects["air-1"]?.transform.scale)
        #expect(patched.objects["ramp"] == goldenScene.objects["ramp"])
        #expect(ExplainSceneBuilder.followUp("make the arrow larger", on: goldenScene, baseRevision: goldenScene.revision) == nil)
        #expect(ExplainSceneBuilder.followUp("make the downward arrow larger", on: goldenScene, baseRevision: goldenScene.revision) == nil)

        let seed = try #require(ExplainSceneBuilder.plan(for: "Explain how a seed becomes a tree"))
        let tide = try #require(ExplainSceneBuilder.plan(for: "What is a tide"))
        let seedSteps = stepTexts(seed)
        let tideSteps = stepTexts(tide)
        #expect(seedSteps == ["seed", "becomes", "tree"])
        #expect(tideSteps == ["tide"])
        #expect(pathCount(seed) == 3)
        #expect(pathCount(tide) == 2)
        let seedSpeech = seed.events.map(\.speech.text).joined(separator: " ")
        #expect(seedSpeech.contains("seed"))
        #expect(seedSpeech.contains("tree"))
        #expect(!seedSpeech.contains("roadster"))
        #expect(!seedSpeech.contains("ramp jump"))
        #expect(!tide.events.map(\.speech.text).joined(separator: " ").contains("seed"))
        var seedPlayer = ExplainScenePlayer(plan: seed)
        seedPlayer.clock.seek(to: 100)
        let seedScene = try seedPlayer.admittedScene()
        #expect(seedScene.objects["step-1"]?.text == "seed")
        #expect(seedScene.objects["step-3"]?.text == "tree")
        let pathStart = 2.0
        seedPlayer.clock.seek(to: pathStart + 0.05)
        #expect(try seedPlayer.admittedScene().objects["mechanism-path"] != nil)
        #expect(try seedPlayer.admittedScene().objects["step-1"] == nil)
        seedPlayer.clock.seek(to: pathStart + 0.25)
        #expect(try seedPlayer.admittedScene().objects["step-1"]?.text == "seed")
        #expect(try seedPlayer.admittedScene().objects["step-2"] == nil)
        seedPlayer.clock.seek(to: pathStart + 0.7)
        #expect(try seedPlayer.admittedScene().objects["step-2"]?.text == "becomes")
        #expect(try seedPlayer.admittedScene().objects["step-3"] == nil)
        let stepCues = try seedPlayer.schedule().filter { $0.cueID.hasPrefix("step-") }
        #expect(stepCues.allSatisfy { $0.alignment == .word })
        seedPlayer.clock.seek(to: 100)
        let hidden = try #require(ExplainSceneBuilder.followUp("hide the sketch card", on: seedScene, baseRevision: seedScene.revision))
        let afterHide = try ExplanationSceneReducer.applying(hidden, to: seedScene, activeTurn: hidden.turnID)
        #expect(afterHide.objects["closing-card"]?.style.opacity == 0)
        #expect(afterHide.objects["step-1"] == seedScene.objects["step-1"])
        let colored = try #require(ExplainSceneBuilder.followUp("make the subject card green", on: seedScene, baseRevision: seedScene.revision))
        let afterColor = try ExplanationSceneReducer.applying(colored, to: seedScene, activeTurn: colored.turnID)
        #expect(afterColor.objects["subject-card"]?.style.fill == .green)
        #expect(afterColor.objects["step-2"]?.style.fill == .blue)
    }

    @Test func aCommandOrABareExplainReturnsNoPlan() {
        #expect(ExplainSceneBuilder.plan(for: "explain") == nil)
        #expect(ExplainSceneBuilder.plan(for: "open Safari") == nil)
        #expect(ExplainSceneBuilder.plan(for: "How can I open Safari") == nil)
        #expect(ExplainSceneBuilder.plan(for: "point at the password") == nil)
    }

    @Test func subjectCardNamesTheRequest() throws {
        let lever = try #require(ExplainSceneBuilder.plan(for: "Explain how a lever lifts a load"))
        var player = ExplainScenePlayer(plan: lever)
        player.clock.seek(to: 100)
        let card = try #require(try player.frame().mark("subject-card"))
        #expect(card.text?.contains("lever") == true)
        #expect(card.text?.contains("ramp jump") == false)
        #expect(card.accessibleDescription.isEmpty == false)
    }

    private func stepTexts(_ plan: ExplainScenePlan) -> [String] {
        var texts: [String] = []
        for event in plan.events {
            for cue in event.cues {
                for operation in cue.operations {
                    if case .create(let object) = operation, object.id.hasPrefix("step-") {
                        texts.append(object.text ?? "")
                    }
                }
            }
        }
        return texts
    }

    private func pathCount(_ plan: ExplainScenePlan) -> Int {
        for event in plan.events {
            for cue in event.cues {
                for operation in cue.operations {
                    if case .create(let object) = operation, object.id == "mechanism-path" {
                        return object.geometry.points?.count ?? 0
                    }
                }
            }
        }
        return 0
    }

    private func placedScene(_ plan: ExplainScenePlan) throws -> ExplanationScene {
        var scene = ExplanationScene(sessionID: plan.sessionID, sceneID: plan.sceneID, canvasSize: plan.canvas)
        for event in plan.events {
            scene = try ExplanationSceneReducer.applying(event, to: scene, activeTurn: event.turnID)
        }
        return scene
    }

    private func rect(_ scene: ExplanationScene, _ id: String) -> VisualRect? {
        guard let object = scene.objects[id], let size = object.geometry.size else { return nil }
        return VisualRect(x: object.transform.position.x, y: object.transform.position.y, width: size.x, height: size.y)
    }
}
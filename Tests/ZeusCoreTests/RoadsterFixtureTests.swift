import Foundation
import Testing
@testable import ZeusCore

@Suite struct RoadsterFixtureTests {
    @Test func roadsterBeatsStayInSpeechOrderOnTheFixtureClock() throws {
        let speech = RoadsterFixture.buildEvents.map(\.speech.text).joined(separator: " ")
        for denied in ["horsepower", "mph", "0-60", "it flies", "can fly", "the car hovers", "verified hover", "roadster hovers"] {
            #expect(!speech.lowercased().contains(denied))
        }
        for required in ["illustrative", "ramp jump", "hypothetical hover", "ballistic", "reaction", "not a measured Roadster"] {
            #expect(speech.contains(required))
        }
        var scene = ExplanationScene(sessionID: RoadsterFixture.sessionID, sceneID: RoadsterFixture.sceneID,
                                     canvasSize: .init(width: RoadsterFixture.canvasWidth, height: RoadsterFixture.canvasHeight))
        for event in RoadsterFixture.buildEvents {
            scene = try ExplanationSceneReducer.applying(event, to: scene, activeTurn: event.turnID)
        }
        #expect(scene.objects["ramp-card"]?.text == "ramp jump")
        #expect(scene.objects["hover-card"]?.text == "hypothetical hover")
        #expect(scene.model?.parts["roadster"]?.recipe == .carShell)
        #expect(scene.model?.parts["ground"]?.kind == .box)
        #expect(scene.model?.callouts["car-label"]?.text == "illustrative car")
        for chunk in RoadsterFixture.audioChunks() {
            try ExplanationSceneReducer.validate(chunk)
        }

        var player = RoadsterPlayer()
        player.clock.seek(to: 0.5)
        let opening = try player.frame()
        let car = try #require(opening.mark("car"))
        let highlight = try #require(opening.mark("launch"))
        let pill = try #require(opening.mark("sketch-pill"))
        #expect(car.points[0] == RoadsterFixture.carStart)
        #expect(highlight.kind == .highlight)
        #expect(highlight.lineWidth == 2)
        #expect(abs((highlight.points.map(\.x).min() ?? 0) - 110) < 0.001)
        #expect(abs((highlight.points.map(\.y).min() ?? 0) - 462) < 0.001)
        #expect(car.points.allSatisfy { corner in
            corner.x >= highlight.points.map(\.x).min()! && corner.x <= highlight.points.map(\.x).max()!
                && corner.y >= highlight.points.map(\.y).min()! && corner.y <= highlight.points.map(\.y).max()!
        })
        #expect(pill.kind == .pill && pill.text == "sketch")
        #expect((pill.points.last?.x ?? 0) <= car.points.map(\.x).min()!)
        #expect(opening.mark("roadster.lower-body")?.flatFallback == false)
        #expect(opening.mark("ground")?.text == "box")
        #expect(opening.mark("car-label")?.kind == .callout)
        #expect(opening.mark("car-label")?.text == "illustrative car")
        #expect(opening.mark("ramp") == nil)
        #expect(opening.mark("hover-card") == nil)
        #expect(opening.mark("thrust") == nil)
        #expect(opening.mark("ground-line")?.accessibleDescription == "Ground line.")

        let rampFull = VisualPathMath.length([.init(x: 280, y: 520, z: 0), .init(x: 460, y: 360, z: 0)])
        player.clock.seek(to: RoadsterFixture.phraseStart("ramp") + 0.25)
        let partial = try #require(try player.frame().mark("ramp"))
        #expect(abs(VisualPathMath.length(partial.points) - rampFull * 0.5) < 0.001)
        var reduced = RoadsterPlayer(reduceMotion: true)
        reduced.clock.seek(to: RoadsterFixture.phraseStart("ramp") + 0.05)
        #expect(abs(VisualPathMath.length(try #require(try reduced.frame().mark("ramp")).points) - rampFull) < 0.001)
        #expect(try reduced.frame().mark("hover-card") == nil)
        reduced.clock.seek(to: RoadsterFixture.phraseStart("hover") + 0.05)
        #expect(try reduced.frame().mark("hover-card")?.text == "hypothetical hover")
        #expect(try reduced.frame().mark("thrust") == nil)

        player.clock.seek(to: RoadsterFixture.phraseStart("jump") + RoadsterFixture.climbsMark.start + RoadsterFixture.moveDuration / 2)
        let climbing = try #require(try player.frame().mark("car"))
        #expect(abs(climbing.points[0].x - 210) < 0.001)
        #expect(abs(climbing.points[0].y - 444) < 0.001)

        player.clock.seek(to: RoadsterFixture.phraseStart("jump") + RoadsterFixture.labelMark.start)
        let labeled = try player.frame()
        #expect(labeled.mark("ramp-card")?.text == "ramp jump")
        #expect(labeled.mark("hover-card") == nil)
        #expect(labeled.mark("car")?.points[0] == RoadsterFixture.carLands)

        player.clock.seek(to: RoadsterFixture.phraseStart("hover") + 0.2)
        let hover = try #require(try player.frame().mark("hover-card"))
        #expect(hover.text == "hypothetical hover")
        let hoverScene = try player.admittedScene()
        let hoverScale = try #require(hoverScene.objects["hover-card"]?.transform.scale.x)
        #expect(hoverScale > 0.92 && hoverScale < 1)
        player.clock.seek(to: RoadsterFixture.phraseStart("air") + 0.7)
        let air = try player.frame()
        for id in ["air-1", "air-2", "air-3"] {
            let arrow = try #require(air.mark(id))
            #expect(arrow.kind == .arrow)
            #expect((arrow.points.last?.y ?? 0) > (arrow.points.first?.y ?? 0))
        }
        #expect(air.mark("thrust") == nil)

        let schedule = try player.schedule()
        let upward = try #require(schedule.first { $0.cueID == "thrust-up" })
        #expect(upward.alignment == .word)
        #expect(abs(upward.onset - (RoadsterFixture.phraseStart("thrust") + RoadsterFixture.upwardMark.start)) < 0.000001)
        var expected: [String: Double] = [:]
        var cursor = 0.0
        for phrase in RoadsterFixture.phrases {
            if phrase.beatID == "jump" {
                expected["jump-climbs"] = cursor + RoadsterFixture.climbsMark.start
                expected["jump-leaves"] = cursor + RoadsterFixture.leavesMark.start
                expected["jump-arc"] = cursor + RoadsterFixture.arcMark.start
                expected["jump-lands"] = cursor + RoadsterFixture.landsMark.start
                expected["jump-label"] = cursor + RoadsterFixture.labelMark.start
            }
            if phrase.beatID == "thrust" {
                expected["thrust-up"] = cursor + RoadsterFixture.upwardMark.start
            }
            if phrase.beatID == "ramp" { expected["ramp-draw"] = cursor }
            cursor += phrase.duration
        }
        var maxError = 0.0
        for (id, onset) in expected {
            let scheduled = try #require(schedule.first { $0.cueID == id }).onset
            maxError = max(maxError, abs(scheduled - onset))
        }
        #expect(maxError == 0)
        #expect(schedule.contains { $0.alignment == .phrase })
        player.clock.seek(to: upward.onset - 0.01)
        #expect(try player.frame().mark("thrust") == nil)
        player.clock.seek(to: upward.onset + RoadsterFixture.revealDuration)
        let thrust = try #require(try player.frame().mark("thrust"))
        #expect(thrust.kind == .arrow)
        #expect(thrust.clickThrough)
        #expect(thrust.performsAction == false)
        #expect(thrust.arrowhead.first == thrust.points.last)
        #expect((thrust.points.last?.y ?? 0) < (thrust.points.first?.y ?? 1))
        #expect(try player.frame().mark("thrust-label")?.text == "reaction force")
        #expect(try player.admittedScene().objects["thrust-label"]?.style.opacity == 1)
        player.clock.seek(to: upward.onset + 0.2)
        let fading = try #require(try player.admittedScene().objects["thrust-label"]?.style.opacity)
        #expect(abs(fading - 0.5) < 0.001)
        #expect(try player.frame().mark("thrust")?.labelPoint != nil)
        player.clock.seek(to: upward.onset - 0.01)
        #expect(try player.frame().mark("thrust-label") == nil)
        player.clock.seek(to: upward.onset + RoadsterFixture.revealDuration)
        let done = try player.frame()
        #expect(done.mark("ramp-card")?.accessibleDescription.contains("ramp jump") == true)
        #expect(done.mark("hover-card")?.accessibleDescription.contains("hypothetical hover") == true)
        #expect(RoadsterFixture.alignmentReport.fixedAudio == "phrase chunks with fixture word marks")
        #expect(RoadsterFixture.alignmentReport.liveProvider == "not run")

        var cut = RoadsterPlayer()
        cut.clock.seek(to: RoadsterFixture.phraseStart("air") + 0.2)
        cut.interrupt()
        cut.clock.seek(to: 100)
        #expect(try cut.frame().mark("ramp") != nil)
        #expect(try cut.frame().mark("hover-card") != nil)
        #expect(try cut.frame().mark("thrust") == nil)
        #expect(try cut.frame().mark("thrust-label") == nil)
    }

    @Test func aWordMarkPastItsPhraseStaysOnThePhraseBoundary() throws {
        let session = UUID(uuidString: "10000000-0000-4000-8000-0000000000d4")!
        let turn = UUID(uuidString: "30000000-0000-4000-8000-0000000000d4")!
        let scene = UUID(uuidString: "20000000-0000-4000-8000-0000000000d4")!
        func event(_ sequence: Int, _ beat: String, _ anchor: ExplanationAnchor, final: Bool = false) -> ExplanationEvent {
            ExplanationEvent(sessionID: session, turnID: turn, sceneID: scene, sequence: sequence,
                             baseRevision: sequence, revision: sequence + 1, beatID: beat,
                             speech: .init(chunkID: "\(beat)-speech", text: "one two"),
                             cues: [.init(id: "\(beat)-cue", anchor: anchor, operations: [])],
                             isFinal: final)
        }
        let phrases = [PhraseSpan(beatID: "first", duration: 1), PhraseSpan(beatID: "second", duration: 1)]
        let spilled = try ExplainCueScheduler.schedule(
            events: [event(0, "first", .word(0)), event(1, "second", .start, final: true)],
            phrases: phrases,
            alignment: ["first-speech": [ExplanationAlignmentMark(wordIndex: 0, start: 1.4, end: 1.6)]],
            staticFallback: false)
        let late = try #require(spilled.first { $0.cueID == "first-cue" })
        let next = try #require(spilled.first { $0.cueID == "second-cue" })
        #expect(late.onset == 1)
        #expect(late.alignment == .phrase)
        #expect(next.onset == 1)
        #expect(late.onset <= next.onset)
        #expect(TTSPlayheadAlignment.providerCalled == false)
        #expect(RoadsterFixture.alignmentReport.liveProvider == "not run")

        let held = try ExplainCueScheduler.schedule(
            events: [event(0, "first", .word(0), final: true)],
            phrases: [PhraseSpan(beatID: "first", duration: 1)],
            alignment: ["first-speech": [ExplanationAlignmentMark(wordIndex: 0, start: 0.25, end: 0.4)]],
            staticFallback: false)
        #expect(held[0].alignment == .word)
        #expect(abs(held[0].onset - 0.25) < 0.000001)

        let bad = try ExplainCueScheduler.schedule(
            events: [
                event(0, "first", .word(0)),
                event(1, "second", .word(1), final: true),
            ],
            phrases: phrases,
            alignment: ["first-speech": [
                ExplanationAlignmentMark(wordIndex: 0, start: .nan, end: 0.2),
                ExplanationAlignmentMark(wordIndex: 0, start: -0.2, end: 0.1),
                ExplanationAlignmentMark(wordIndex: 0, start: 0.2, end: 0.3),
                ExplanationAlignmentMark(wordIndex: 0, start: 0.5, end: 0.6),
            ]],
            staticFallback: false)
        #expect(bad[0].alignment == .phrase)
        #expect(bad[0].onset == 0)
        #expect(bad[1].alignment == .phrase)
        #expect(bad[1].onset == 1)
    }

    @Test func theUpwardArrowWaitsForItsWordAndALargerPatchKeepsTheRamp() throws {
        var player = RoadsterPlayer()
        player.clock.seek(to: 100)
        let before = try player.admittedScene()
        let beforeLength = VisualPathMath.length(try #require(VisualPrimitiveRenderer.render(before).mark("thrust")).points)
        let reserved = try ExplanationSceneReducer.restoring(before, atRevision: before.revision + 1)
        let follow = RoadsterFixture.followUp(baseRevision: reserved.revision)
        let decoded = try ExplanationWire.decode(try ExplanationWire.encode(follow))
        #expect(decoded == follow)
        let after = try ExplanationSceneReducer.applying(follow, to: reserved, activeTurn: follow.turnID)
        var beforeObjects = before.objects
        var afterObjects = after.objects
        let beforeThrust = beforeObjects.removeValue(forKey: "thrust")
        let afterThrust = afterObjects.removeValue(forKey: "thrust")
        #expect(beforeObjects == afterObjects)
        #expect(before.model == after.model)
        #expect(beforeThrust?.geometry == afterThrust?.geometry)
        #expect(beforeThrust?.text == afterThrust?.text)
        #expect(afterThrust?.transform.scale.x == RoadsterFixture.thrustScale)
        let afterLength = VisualPathMath.length(try #require(VisualPrimitiveRenderer.render(after).mark("thrust")).points)
        #expect(abs(afterLength / beforeLength - RoadsterFixture.thrustScale) < 0.001)
        #expect(after.objects["ramp"]?.geometry == before.objects["ramp"]?.geometry)
        #expect(after.objects["hover-card"]?.text == "hypothetical hover")
        var stale = follow
        stale.baseRevision = 0
        stale.revision = 1
        var failure: ExplanationFailure?
        do { _ = try ExplanationSceneReducer.applying(stale, to: reserved, activeTurn: stale.turnID) }
        catch let error as ExplanationFailure { failure = error }
        #expect(failure == .revisionConflict)
        var hiddenStyle = beforeThrust?.style ?? .init()
        hiddenStyle.opacity = 0
        let hidden = try ExplanationSceneReducer.applyingOperations([
            .update(id: "thrust", patch: .init(style: hiddenStyle)),
        ], to: before, resultingRevision: before.revision + 1)
        #expect(hidden.objects["thrust"]?.style.opacity == 0)
        #expect(VisualPrimitiveRenderer.render(hidden).mark("thrust") == nil)
        #expect(hidden.objects["ramp"] == before.objects["ramp"])
        var late = RoadsterFixture.followUp(baseRevision: before.revision)
        late.revision = before.revision + 1
        var blocked: ExplanationFailure?
        do { _ = try ExplanationSceneReducer.applying(late, to: hidden, activeTurn: late.turnID) }
        catch let error as ExplanationFailure { blocked = error }
        #expect(blocked == .revisionConflict)
        #expect(hidden.objects["thrust"]?.style.opacity == 0)
    }

    @Test func pauseSeekAndBufferingDoNotAdvanceTheFixtureClock() throws {
        var clock = FixturePlaybackClock()
        clock.seek(to: 1)
        clock.pause()
        clock.seek(to: 20)
        clock.advance(by: 5)
        #expect(clock.sample.presentationTime == 1)
        #expect(clock.sample.paused)
        clock.resume()
        clock.setBuffering(true)
        clock.advance(by: 4)
        clock.seek(to: 9)
        #expect(clock.sample.presentationTime == 1)
        clock.setBuffering(false)
        clock.setRate(2)
        clock.advance(by: 1.5)
        #expect(clock.sample.presentationTime == 4)
        clock.setRate(.nan)
        #expect(clock.sample.rate == 2)

        var player = RoadsterPlayer(clock: clock)
        player.clock.seek(to: 1)
        let early = try player.frame().admitted.map(\.cueID)
        player.clock.pause()
        player.clock.seek(to: 100)
        #expect(try player.frame().admitted.map(\.cueID) == early)
        #expect(try player.frame().mark("thrust") == nil)
        player.clock.resume()
        player.clock.seek(to: 16)
        #expect(try player.frame().mark("hover-card") != nil)
        player.clock.seek(to: 0.4)
        #expect(try player.frame().mark("hover-card") == nil)
        #expect(try player.frame().mark("car") != nil)
        #expect(PlaybackClockStub.source == "stub-pending-voice-clock")
    }

    @Test func staticFallbackLabelsEveryCueAndShowsTheFinalDiagram() throws {
        var player = RoadsterPlayer(staticFallback: true)
        let cueCount = RoadsterFixture.buildEvents.reduce(0) { $0 + $1.cues.count }
        let atZero = try player.frame()
        #expect(atZero.admitted.count == cueCount)
        #expect(atZero.admitted.allSatisfy { $0.alignment == .staticFallback && $0.onset == 0 })
        player.clock.seek(to: 30)
        let done = try player.frame()
        #expect(done.mark("ramp-card")?.text == "ramp jump")
        #expect(done.mark("hover-card")?.text == "hypothetical hover")
        #expect(done.mark("thrust")?.kind == .arrow)
        #expect(done.admitted.allSatisfy { $0.alignment == .staticFallback })
    }

    @Test func theBuildEventsRoundTripAndRejectABrokenPath() throws {
        for event in RoadsterFixture.buildEvents {
            let decoded = try ExplanationWire.decode(try ExplanationWire.encode(event))
            #expect(decoded == event)
        }
        let broken = ExplanationEvent(
            sessionID: RoadsterFixture.sessionID, turnID: RoadsterFixture.buildTurnID, sceneID: RoadsterFixture.sceneID,
            sequence: 0, baseRevision: 0, revision: 1, beatID: "broken",
            speech: .init(chunkID: "broken-speech", text: "A path needs two points."),
            cues: [.init(id: "bad-path", operations: [
                .create(ExplanationObject(id: "bad", geometry: .init(kind: .path, points: [.init(x: 1, y: 1, z: 0)]),
                                         accessibleDescription: "Too short.")),
            ])], isFinal: true)
        var failure: ExplanationFailure?
        do { _ = try ExplanationWire.decode(try ExplanationWire.encode(broken)) }
        catch let error as ExplanationFailure { failure = error }
        catch { Issue.record("unexpected \(error)") }
        guard case .invalid(let reason) = failure else {
            Issue.record("expected an invalid path")
            return
        }
        #expect(reason.contains("path"))
    }
}

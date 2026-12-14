import Foundation
import Testing
@testable import ZeusCore

@Suite("Visualize Studio portable core: router, expr, streaming IR, director physics, springs, callouts")
struct VisualizeStudioTests {

    // MARK: - 2-Engine Topic Router

    @Test func routerClassifiesPhysicalAndConceptualTopicsDeterministically() {
        let engineATopics = [
            "how is a Tesla car able to fly",
            "explain how a Tesla Roadster can hover with cold-gas thrusters",
            "how does a high-bypass turbofan jet engine work",
            "explain how a nuclear fusion reactor works",
            "how does a step-up electrical transformer work",
            "how does a pin-tumbler door lock work",
            "how does a Venturi perfume atomizer work",
            "how does a lithium-ion battery work",
            "how does a four-stroke car engine work",
            "explain how a black hole accretion disk works",
            "how does a human heart valve work",
            "how does a mechanical watch escapement work",
            "how does an airfoil wing create aerodynamic lift",
            "how does a refrigerator heat pump work",
            "how does a grand piano hammer mechanism work",
        ]
        for topic in engineATopics {
            let decision = VisualizeRouter.route(topic)
            #expect(decision.engine == .engineA, "Expected Engine A for '\(topic)', got \(decision)")
            #expect(decision.confidence >= 0.58)
            #expect(!decision.matchedSignals.isEmpty)
        }

        let engineCTopics = [
            "how does an LRU cache work in O(1)",
            "explain transformer self-attention",
            "how does a TCP three-way handshake work",
            "how does Raft consensus elect a leader",
            "how does a Bloom filter work",
            "how does a B-tree database index work",
            "how does a mutex lock prevent race conditions",
            "how does a matching engine order book work",
            "how does a bridge rectifier RC circuit work",
            "explain gradient descent backpropagation",
            "how does a token bucket rate limiter work",
            "how does consistent hashing distribute keys",
            "how does quicksort partition an array",
            "how does a finite state machine work",
            "explain MVCC database isolation",
        ]
        for topic in engineCTopics {
            let decision = VisualizeRouter.route(topic)
            #expect(decision.engine == .engineC, "Expected Engine C for '\(topic)', got \(decision)")
            #expect(decision.confidence >= 0.55)
            #expect(!decision.matchedSignals.isEmpty)
        }
    }

    @Test func routerHonorsOverridesAndWhiteboardVsVisualizeLeads() {
        #expect(VisualizeRouter.route("lru cache", override: "A").engine == .engineA)
        #expect(VisualizeRouter.route("jet engine", override: "C").engine == .engineC)
        #expect(VisualizeRouter.route("jet engine", override: "2d").engine == .engineC)
        #expect(VisualizeRouter.route("lru cache", override: "3d").engine == .engineA)

        #expect(VisualizeRouter.prefersDesktopWhiteboard("sketch how wings fly"))
        #expect(VisualizeRouter.prefersDesktopWhiteboard("whiteboard TCP handshake"))
        #expect(VisualizeRouter.prefersDesktopWhiteboard("draw on my screen how lift works"))
        #expect(!VisualizeRouter.prefersDesktopWhiteboard("how is a Tesla car able to fly"))
        // Mid-sentence nouns must not hijack Visualize Studio prompts
        #expect(!VisualizeRouter.prefersDesktopWhiteboard("visualize how a whiteboard marker works"))
        #expect(!VisualizeRouter.prefersDesktopWhiteboard("explain how a sketch artist draws perspective"))

        #expect(VisualizeRouter.isExplicitVisualizeAsk("visualize how a Tesla car can fly"))
        #expect(VisualizeRouter.isExplicitVisualizeAsk("animate how a turbofan works"))
        #expect(VisualizeRouter.isExplicitVisualizeAsk("3d explain how a differential works"))
        #expect(!VisualizeRouter.isExplicitVisualizeAsk("what is the time"))
        #expect(VisualizeRouter.isMechanismHowIsAsk("how is a Tesla car able to fly"))
        #expect(VisualizeRouter.isMechanismHowIsAsk("how are microchips made"))
        #expect(!VisualizeRouter.isMechanismHowIsAsk("how is the weather today"))
        #expect(!VisualizeRouter.isMechanismHowIsAsk("how are you doing"))
        #expect(!VisualizeRouter.isMechanismHowIsAsk("how is Tesla stock doing"))
        #expect(!VisualizeRouter.isMechanismHowIsAsk("how is the car doing"))
        #expect(!VisualizeRouter.isMechanismHowIsAsk("how are my servers"))
        #expect(!VisualizeRouter.isMechanismHowIsAsk("how is the database looking"))
        // Non-flight Tesla Roadster mention must not match the flying-car builtin
        #expect(VisualizeBuiltinScenes.matchBuiltin(for: "what is the price of a Tesla Roadster") == nil)
    }

    // MARK: - Safe Expression Engine & 1,000-Seed Fuzz Suite

    @Test func exprEvaluatesPrecedenceStringsFunctionsAndSafetyGuards() {
        let ctx = VisualizeExpr.Context(
            numbers: ["valve": 85, "fan": 90, "gap": 10, "t": 1.5, "thrust": 22.1],
            strings: ["variant": "thruster"]
        )

        #expect(abs(VisualizeExpr("2 + 3 * 4").evaluate(in: ctx) - 14.0) < 1e-9)
        #expect(abs(VisualizeExpr("(2 + 3) * 4").evaluate(in: ctx) - 20.0) < 1e-9)
        #expect(abs(VisualizeExpr("2 ^ 3 ^ 2").evaluate(in: ctx) - 512.0) < 1e-9)
        // Standard math precedence: unary minus is lower than exponentiation, exponent allows unary minus
        #expect(abs(VisualizeExpr("-2 ^ 2").evaluate(in: ctx) + 4.0) < 1e-9)
        #expect(abs(VisualizeExpr("(-2) ^ 2").evaluate(in: ctx) - 4.0) < 1e-9)
        #expect(abs(VisualizeExpr("2 ^ -3").evaluate(in: ctx) - 0.125) < 1e-9)
        #expect(abs(VisualizeExpr("variant == 'thruster' ? 26.0 * (valve / 100) : 0").evaluate(in: ctx) - 22.1) < 1e-9)
        #expect(abs(VisualizeExpr("if(variant == 'suction', 10, sim.thrust)").evaluate(in: ctx) - 22.1) < 1e-9)
        // String vs number equality must NEVER coerce non-numeric strings to 0
        #expect(VisualizeExpr("0 == 'thruster'").evaluate(in: ctx) == 0)
        #expect(VisualizeExpr("unknownIdent == 'fighter'").evaluate(in: ctx) == 0)
        #expect(VisualizeExpr("0 != 'thruster'").evaluate(in: ctx) == 1)
        #expect(abs(VisualizeExpr("clamp(150, 0, 100)").evaluate(in: ctx) - 100.0) < 1e-9)
        #expect(abs(VisualizeExpr("lerp(10, 20, 0.25)").evaluate(in: ctx) - 12.5) < 1e-9)
        #expect(abs(VisualizeExpr("bump(0.5)").evaluate(in: ctx) - 1.0) < 1e-9)

        // Division by zero, negative sqrt, huge exponents, and invalid syntax always yield finite 0
        #expect(VisualizeExpr("10 / 0").evaluate(in: ctx) == 0)
        #expect(VisualizeExpr("10 % 0").evaluate(in: ctx) == 0)
        #expect(VisualizeExpr("sqrt(-9)").evaluate(in: ctx) == 0)
        #expect(VisualizeExpr("exp(999999)").evaluate(in: ctx).isFinite)
        #expect(VisualizeExpr("(((((").isValid == false)
        #expect(VisualizeExpr("(((((").evaluate(in: ctx) == 0)
    }

    @Test func exprSurvives1000SeedSplitMix64FuzzWithFiniteResults() {
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func nextUInt64() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        let fragments = [
            "t", "valve", "0", "1", "-3.5", "1e5", "variant", "'thruster'",
            "+", "-", "*", "/", "%", "^", "<", ">=", "==", "!=", "&&", "||", "?", ":",
            "(", ")", ",", "sin(", "cos(", "sqrt(", "exp(", "clamp(", "min(", "max(", "if(", "bump(",
        ]
        let ctx = VisualizeExpr.Context(numbers: ["t": 2.3, "valve": 77], strings: ["variant": "thruster"])

        for _ in 0..<1000 {
            let len = Int(nextUInt64() % 28) + 1
            var src = ""
            for _ in 0..<len {
                let idx = Int(nextUInt64() % UInt64(fragments.count))
                src.append(fragments[idx])
                if (nextUInt64() & 1) == 0 { src.append(" ") }
            }
            let expr = VisualizeExpr(src)
            let out = expr.evaluate(in: ctx)
            #expect(out.isFinite, "Non-finite result for fuzzed expr: \(src)")
        }
    }

    // MARK: - Incremental Streaming NDJSON Parser

    @Test func streamParserStreamsChunksEnforcesBoundsAndRecoversMonolithicJSON() throws {
        // Deliberately omit trailing newline on the final step line to test flushPending()
        let ndjson = """
        ```ndjson
        {"op":"header","engine":"A","title":"Test Thruster","subtitle":"Cold-gas nozzle","controls":[{"id":"pwr","label":"Power","min":0,"max":100,"step":0.0001,"defaultValue":80}],"telemetry":[{"id":"kn","label":"Thrust","expr":"pwr * 0.25","unit":"kN","decimals":1}]}
        {"op":"part","id":"base","kind":"baseMount","pos":[0,0,0],"size":[4,0.1,3],"tone":"clayMid"}
        {"op":"part","id":"base","kind":"boxPlate","pos":[0,1,0]}
        {"op":"part","id":"plume","kind":"jetPlume","pos":[0,1,0],"radius":0.2,"length":1.5,"tone":"teal"}
        {"op":"rig","sim":[{"name":"k","expr":"pwr / 100"}],"bindings":[{"target":"plume","property":"intensity","expr":"k"}]}
        {"op":"step","id":"s1","label":"01 Fire","narration":"Cold nitrogen fires downward.","focus":["plume"],"accent":["plume"],"callouts":[{"target":"plume","label":"Jet Core"},{"target":"base","label":"Deck"},{"target":"extra","label":"Should Drop"}]}
        {"op":"step","id":"s1","label":"02 Sustain","narration":"Duplicate id becomes unique."}
        """

        var parser = VisualizeStreamParser()
        var events: [VisualizeStreamEvent] = []
        var idx = ndjson.startIndex
        while idx < ndjson.endIndex {
            let end = ndjson.index(idx, offsetBy: 19, limitedBy: ndjson.endIndex) ?? ndjson.endIndex
            events.append(contentsOf: parser.feed(String(ndjson[idx..<end])))
            idx = end
        }
        // Brace-depth scanner emits complete JSON objects immediately upon '}' without waiting for '\n'
        let flushed = parser.flushPending()
        #expect(flushed.isEmpty)
        events.append(contentsOf: flushed)

        let finishedScene = parser.finish()
        let scene = try #require(finishedScene)
        #expect(scene.header.engine == .engineA)
        #expect(scene.header.title == "Test Thruster")
        // Slider step must be clamped to >= span / 200 to protect macOS NSSlider
        #expect((scene.header.controls.first?.step ?? 0) >= 0.5)
        // Duplicate "base" part ID deduplicated; duplicate "s1" step ID uniquified
        #expect(scene.parts.count == 2)
        #expect(scene.steps.count == 2)
        #expect(scene.steps[0].id != scene.steps[1].id)
        #expect(scene.steps[0].callouts.count == 2)
        #expect(events.count == 6)

        // Pretty-printed multi-line JSON objects with step-1 emitted BEFORE parts stream cleanly
        let pretty = """
        Here is the live scene:
        ```json
        [
          {
            "op": "header",
            "engine": "C",
            "title": "Wave Interference",
            "controls": [
              {"id": "freq", "label": "Frequency", "min": 1, "max": 5, "step": 1, "defaultValue": 2}
            ]
          },
          {
            "op": "step",
            "id": "s1",
            "label": "01 Superposition",
            "narration": "Two waves combine live as you slide the frequency control."
          },
          {
            "op": "element",
            "id": "wave",
            "kind": "plot",
            "label": "Wave Curve",
            "x": 80, "y": 110, "width": 520, "height": 240,
            "expr": "sin(x * freq)",
            "xMin": 0, "xMax": 6.2831853, "yMin": -1.5, "yMax": 1.5
          },
          {
            "op": "element",
            "id": "attn",
            "kind": "matrix",
            "label": "Weights",
            "x": 640, "y": 110, "width": 260, "height": 240,
            "rows": 2, "cols": 2,
            "values": [0.9, 0.1, 0.3, 0.7]
          }
        ]
        ```
        """
        var prettyParser = VisualizeStreamParser()
        let prettyEvents = prettyParser.feed(pretty)
        #expect(prettyEvents.count == 4)
        if case .step(let firstStep) = prettyEvents[1] {
            #expect(firstStep.narration.contains("Two waves combine"))
        } else {
            Issue.record("Expected step 1 to stream immediately after header")
        }
        let finishedPretty = prettyParser.finish()
        let prettyScene = try #require(finishedPretty)
        var plotDirector = VisualizeDirectorState(scene: prettyScene)
        let frameF2 = plotDirector.evaluate(at: 0)
        let plotF2 = try #require(frameF2.elementStates.first(where: { $0.id == "wave" }))
        #expect(plotF2.plotPoints.count == 48)
        plotDirector.setControl("freq", value: 4, byUser: true)
        let frameF4 = plotDirector.evaluate(at: 0)
        let plotF4 = try #require(frameF4.elementStates.first(where: { $0.id == "wave" }))
        #expect(plotF2.plotPoints != plotF4.plotPoints)

        // Engine mismatch (Engine A header with only Engine C elements) must not pass finish() as renderable
        var mismatched = VisualizeStreamParser()
        _ = mismatched.feed(#"{"op":"header","engine":"A","title":"Bad"}"# + "\n")
        _ = mismatched.feed(#"{"op":"element","id":"e1","kind":"stageNode","label":"Node"}"# + "\n")
        let mismatchedScene = mismatched.finish()
        #expect(mismatchedScene == nil)

        // Monolithic JSON fallback
        let encoded = try JSONEncoder().encode(scene)
        let rawJSON = try #require(String(data: encoded, encoding: .utf8))
        var mono = VisualizeStreamParser()
        _ = mono.feed(rawJSON)
        let recoveredScene = mono.finish()
        let recovered = try #require(recoveredScene)
        #expect(recovered.header.title == "Test Thruster")
        #expect(recovered.parts.count == 2)
    }

    // MARK: - Flagship Scenes & Director Physics Invariants

    @Test func teslaRoadsterFlightPhysicsAndVariantPreservation() throws {
        let matched = try #require(VisualizeBuiltinScenes.matchBuiltin(for: "how is a Tesla car able to fly"))
        #expect(matched.header.engine == .engineA)
        #expect(matched.steps.count == 5)
        #expect(matched.parts.contains(where: { $0.kind == .carBody }))
        #expect(matched.parts.contains(where: { $0.kind == .forgedWheel }))
        #expect(matched.parts.contains(where: { $0.kind == .cutawayCylinder }))
        #expect(matched.parts.contains(where: { $0.kind == .jetPlume }))
        #expect(matched.parts.contains(where: { $0.kind == .mistCone }))

        var director = VisualizeDirectorState(scene: matched)

        // Default step 0 has valve = 85% -> 22.1 kN > 17.65 kN -> positive lift & hover > 0
        let hoverFrame = director.evaluate(at: 0.5)
        let liftHover = try #require(hoverFrame.simValues["activeForce"])
        let marginHover = try #require(hoverFrame.simValues["netMargin"])
        let heightHover = try #require(hoverFrame.simValues["hoverMeters"])
        #expect(abs(liftHover - 22.1) < 0.05)
        #expect(marginHover > 4.0)
        #expect(heightHover > 0.5)
        #expect(hoverFrame.partStates["thrusterRL"]?.visible == true)
        #expect(hoverFrame.partStates["suctionPlenum"]?.visible == false)

        // Dial valve down to 50% -> 13.0 kN < 17.65 kN -> stays on track (hoverMeters == 0)
        director.setControl("valve", value: 50, byUser: true)
        let groundedFrame = director.evaluate(at: 0.5)
        #expect(abs((groundedFrame.simValues["activeForce"] ?? 0) - 13.0) < 0.05)
        #expect((groundedFrame.simValues["hoverMeters"] ?? 1) == 0.0)

        // User selects variant ("suction") -> must persist across step transitions
        director.selectVariant("suction", byUser: true)
        director.selectStep(0, byUser: false)
        #expect(director.activeVariant == "suction")
        director.setControl("fan", value: 100, byUser: true)
        director.setControl("gap", value: 4, byUser: true)
        let maxSuction = director.evaluate(at: 0.5)
        // Clamped sealFactor <= 1.0 guarantees suction never exceeds narrated 23.5 kN max
        #expect((maxSuction.simValues["activeForce"] ?? 99) <= 23.501)
        #expect((maxSuction.simValues["activeForce"] ?? 0) > 17.65)
        #expect(maxSuction.partStates["suctionPlenum"]?.visible == true)
        #expect(maxSuction.partStates["thrusterRL"]?.visible == false)

        // Symmetric variant lock: clicking back to default ("thruster") also resists Step 4's suction suggestion
        director.selectVariant("thruster", byUser: true)
        director.selectStep(3, byUser: false)
        #expect(director.activeVariant == "thruster")

        // Widening skirt gap to 32 mm bleeds suction below 17.65 kN
        director.selectVariant("suction", byUser: true)
        director.setControl("gap", value: 32, byUser: true)
        let leakySuction = director.evaluate(at: 0.5)
        #expect((leakySuction.simValues["activeForce"] ?? 99) < 17.65)

        // Pause freezes totalElapsed completely
        director.isPlaying = false
        let tBefore = director.totalElapsed
        let outcome = director.advance(dt: 0.1)
        #expect(outcome == .none)
        #expect(director.totalElapsed == tBefore)
    }

    @Test func turbofanLruCacheAndReduceMotionContract() throws {
        let turbofan = try #require(VisualizeBuiltinScenes.matchBuiltin(for: "how does a jet engine turbofan work"))
        var tfDirector = VisualizeDirectorState(scene: turbofan, reducedMotion: false)
        let liveFrame = tfDirector.evaluate(at: 1.0)
        // bladeRing local hub axis is Y (rotated into world X by parent rotation.z = pi/2)
        #expect((liveFrame.partStates["fan"]?.spinVelocity.y ?? 0) > 5.0)
        #expect((liveFrame.partStates["fan"]?.spinVelocity.x ?? 1) == 0.0)

        tfDirector.reducedMotion = true
        let stillFrame = tfDirector.evaluate(at: 5.0)
        #expect(stillFrame.time == 0.0)
        #expect((stillFrame.partStates["fan"]?.spinVelocity.y ?? 1) == 0.0)

        let lru = try #require(VisualizeBuiltinScenes.matchBuiltin(for: "explain how an LRU cache works"))
        #expect(lru.header.engine == .engineC)
        var lruDirector = VisualizeDirectorState(scene: lru)
        lruDirector.selectStep(2, byUser: true)
        let evictFrame = lruDirector.evaluate(at: 0.5)
        let track = try #require(evictFrame.elementStates.first(where: { $0.id == "recency" }))
        #expect(track.evictedLabel == "D")
        #expect(track.promotedIndex == 0)
        #expect(evictFrame.callouts.count <= 1)

        // Step 4 keeps ptrArc aligned with slot 0
        lruDirector.selectStep(3, byUser: true)
        let step4 = lruDirector.evaluate(at: 0.5)
        let arc = try #require(step4.elementStates.first(where: { $0.id == "ptrArc" }))
        #expect(arc.from == "hashmap:0" && arc.to == "recency:0")
    }

    // MARK: - Analytical Springs & 2D Callout Solver

    @Test func analyticalSpringConvergesAcrossDampingRegimes() {
        for zeta in [0.45, 1.0, 1.4] {
            var s = VisualizeMotionMath.SpringState(value: 0, velocity: 0)
            for _ in 0..<240 {
                s = VisualizeMotionMath.stepSpring(s, target: 1.0, dt: 1.0 / 120.0, stiffness: 220, dampingRatio: zeta)
                #expect(s.value.isFinite && s.velocity.isFinite)
            }
            #expect(abs(s.value - 1.0) < 0.01, "Spring failed to settle for zeta=\(zeta): \(s.value)")
        }
        #expect(abs(VisualizeMotionMath.liftArcOffset(progress: 0.0, peakHeight: 34)) < 1e-9)
        #expect(abs(VisualizeMotionMath.liftArcOffset(progress: 0.5, peakHeight: 34) + 34.0) < 1e-9)
        #expect(abs(VisualizeMotionMath.liftArcOffset(progress: 1.0, peakHeight: 34)) < 1e-9)
    }

    @Test func calloutSolverSeparatesOverlappingBadgesAndRespectsEngineCaps() {
        let inputs = [
            VisualizeCalloutSolver.Input(id: "a", label: "COPV Tank 10,000 psi", anchor: VisualizePoint2D(x: 480, y: 300), accent: .cobalt),
            VisualizeCalloutSolver.Input(id: "b", label: "Cold-Gas Thruster", anchor: VisualizePoint2D(x: 482, y: 302), accent: .teal),
            VisualizeCalloutSolver.Input(id: "c", label: "Should Be Capped", anchor: VisualizePoint2D(x: 485, y: 304), accent: .orange),
        ]

        let placedA = VisualizeCalloutSolver.resolve(inputs, viewportWidth: 960, viewportHeight: 640, engine: .engineA)
        #expect(placedA.count == 2)
        #expect(!placedA[0].box.intersects(placedA[1].box, padding: 2))
        for p in placedA {
            #expect(p.box.minX >= 20 && p.box.maxX <= 940)
            #expect(p.box.minY >= 64 && p.box.maxY <= 504)
        }

        let placedC = VisualizeCalloutSolver.resolve(inputs, viewportWidth: 960, viewportHeight: 640, engine: .engineC)
        #expect(placedC.count == 1)
    }
}

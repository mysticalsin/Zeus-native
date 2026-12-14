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

    // MARK: - Context-Adaptive Routing, Engineering Details & Follow-Up Refinement

    @Test func naturalExplainScreenConceptAndFollowUpRoutingContracts() {
        let shouldTrigger = [
            "explain how a Tesla car can fly",
            "can you explain how transformers work",
            "Could you please explain how a turbofan jet engine works?",
            "please teach me how a lithium-ion battery works",
            "break down Raft consensus",
            "help me understand how an LRU cache works",
            "show me how a pin-tumbler lock works",
            "compare TCP and UDP",
            "visualize how CRISPR edits DNA",
            "build an interactive model of gravitational lensing",
            "how does a nuclear fusion reactor work",
            "what is a Bloom filter",
        ]
        for ask in shouldTrigger {
            #expect(VisualizeRouter.shouldTriggerVisualize(ask), "Expected Visualize trigger for '\(ask)'")
        }

        let shouldNotTrigger = [
            "what is the time",
            "what is the weather in Paris",
            "how can I open Safari",
            "open Safari",
            "point at the password",
            "explain this error",
            "can you explain this bug",
            "walk me through exporting a PDF",
            "show me how to change the wifi",
            "sketch how wings fly",
            "whiteboard TCP handshake",
            "draw on my screen how lift works",
            "explain",
            "explain how",
            "how can you help me",
            "what is on my screen",
            "how is proactive set",
            "how is any llm set",
            "how do I compile this code",
            "how can I run this code",
            "how do I share what's on my screen",
            "how do you say hello in Japanese",
            "how do you spell bureaucracy",
            "how would you reply to this email",
            "what are good dinner ideas",
            "what is a synonym for concise",
        ]
        for ask in shouldNotTrigger {
            #expect(!VisualizeRouter.shouldTriggerVisualize(ask), "Expected NO Visualize trigger for '\(ask)'")
        }

        // Screen-grounded conceptual explanations route to Visualize Studio when allowed
        #expect(VisualizeRouter.isScreenConceptExplainAsk("explain this architecture on my screen"))
        #expect(VisualizeRouter.isScreenConceptExplainAsk("can you explain this code"))
        #expect(VisualizeRouter.isScreenConceptExplainAsk("visualize what's on my screen"))
        #expect(VisualizeRouter.isScreenConceptExplainAsk("how does this algorithm work"))
        #expect(VisualizeRouter.shouldTriggerVisualize("explain this diagram on my screen", allowScreenConceptExplain: true))
        #expect(!VisualizeRouter.shouldTriggerVisualize("explain this diagram on my screen", allowScreenConceptExplain: false))
        #expect(!VisualizeRouter.isScreenConceptExplainAsk("explain this error"))
        #expect(!VisualizeRouter.isScreenConceptExplainAsk("what is on my screen"))
        #expect(!VisualizeRouter.isScreenConceptExplainAsk("walk me through exporting a PDF"))
        #expect(!VisualizeRouter.isScreenConceptExplainAsk("how do I compile this code"))
        #expect(!VisualizeRouter.isScreenConceptExplainAsk("how can I run this code"))

        // Active scene follow-up refinements (including engineering words with former substring hazards)
        #expect(VisualizeRouter.shouldRefineActiveScene("now show what happens when it stalls", hasActiveScene: true))
        #expect(VisualizeRouter.shouldRefineActiveScene("zoom into the turbine", hasActiveScene: true))
        #expect(VisualizeRouter.shouldRefineActiveScene("add a slider for cabin pressure", hasActiveScene: true))
        #expect(VisualizeRouter.shouldRefineActiveScene("adapt this to Python", hasActiveScene: true))
        #expect(VisualizeRouter.shouldRefineActiveScene("explain step 3 deeper", hasActiveScene: true))
        #expect(VisualizeRouter.shouldRefineActiveScene("focus on the candidate state", hasActiveScene: true))
        #expect(VisualizeRouter.shouldRefineActiveScene("show what happens over time", hasActiveScene: true))
        #expect(VisualizeRouter.shouldRefineActiveScene("zoom into the battery pack", hasActiveScene: true))
        #expect(VisualizeRouter.shouldRefineActiveScene("add a slider for cylinder volume", hasActiveScene: true))
        #expect(VisualizeRouter.shouldRefineActiveScene("focus on the open differential", hasActiveScene: true))
        #expect(!VisualizeRouter.shouldRefineActiveScene("now show what happens when it stalls", hasActiveScene: false))
        #expect(!VisualizeRouter.shouldRefineActiveScene("stop", hasActiveScene: true))
        #expect(!VisualizeRouter.shouldRefineActiveScene("close", hasActiveScene: true))
        #expect(!VisualizeRouter.shouldRefineActiveScene("what about tomorrow's weather", hasActiveScene: true))
        #expect(!VisualizeRouter.shouldRefineActiveScene("add a reminder to call Alex", hasActiveScene: true))
        #expect(!VisualizeRouter.shouldRefineActiveScene("add error handling to my Swift code", hasActiveScene: true))
        #expect(!VisualizeRouter.shouldRefineActiveScene("change my nginx config", hasActiveScene: true))
        #expect(!VisualizeRouter.shouldRefineActiveScene("make it more polite", hasActiveScene: true))

        // Refinement keeps the active engine unless switched explicitly
        #expect(VisualizeRouter.refinementEngineOverride(for: "add a slider for pressure", activeEngine: .engineA) == "A")
        #expect(VisualizeRouter.refinementEngineOverride(for: "show failure mode", activeEngine: .engineC) == "C")
        #expect(VisualizeRouter.refinementEngineOverride(for: "switch this to 2D", activeEngine: .engineA) == "C")
        #expect(VisualizeRouter.refinementEngineOverride(for: "show a 3D cutaway", activeEngine: .engineC) == "A")
    }

    @Test func contextAwarePromptDetailDecodingAndBuiltinBypassContracts() throws {
        // 1. Part & element engineering detail decoding via detail / description / role aliases
        let ndjson = """
        {"op":"header","engine":"A","title":"Optics Bench","subtitle":"Laser cavity"}
        {"op":"part","id":"mirror","kind":"boxPlate","label":"Output Coupler","detail":"Partially silvered mirror transmitting 2% coherent beam.","pos":[1,0,0]}
        {"op":"part","id":"gain","kind":"cutawayCylinder","label":"Gain Medium","description":"Excited crystal amplifying stimulated photons.","pos":[0,0,0]}
        {"op":"part","id":"beam","kind":"rayBeam","label":"Laser Beam","role":"Coherent monochromatic optical output.","pos":[0,0,0]}
        {"op":"step","id":"s1","label":"01 Lasing","narration":"Photons bounce between mirrors inside the gain cavity."}
        """
        var parser = VisualizeStreamParser()
        _ = parser.feed(ndjson)
        let parsedScene = parser.finish()
        let scene = try #require(parsedScene)
        #expect(scene.parts.first(where: { $0.id == "mirror" })?.detail?.contains("Partially silvered") == true)
        #expect(scene.parts.first(where: { $0.id == "gain" })?.detail?.contains("Excited crystal") == true)
        #expect(scene.parts.first(where: { $0.id == "beam" })?.detail?.contains("Coherent") == true)

        let summary = scene.contextSummary(stepIndex: 0)
        #expect(summary.contains("Optics Bench"))
        #expect(summary.contains("mirror (Output Coupler)"))
        #expect(summary.contains("01 Lasing"))

        // 2. Flagship builtins expose rich detail notes for 3D & 2D inspection
        let tesla = VisualizeBuiltinScenes.teslaRoadsterFlight()
        #expect(tesla.parts.first(where: { $0.id == "copvLeft" })?.detail?.isEmpty == false)
        let lru = VisualizeBuiltinScenes.lruCache()
        let lruDirector = VisualizeDirectorState(scene: lru)
        let lruFrame = lruDirector.evaluate(at: 0)
        #expect(lruFrame.elementStates.first(where: { $0.id == "hashmap" })?.detail?.isEmpty == false)

        // 3. VisualizeContext filters Zeus itself, ignores unreferenced ambient Finder, builds badge labels, and injects [LIVE CONTEXT]
        let zeusOnly = VisualizeContext(appName: "Zeus")
        #expect(zeusOnly.cleanExternalAppName == nil)
        #expect(zeusOnly.isEmpty)

        let ambientFinder = VisualizeContext(appName: "Finder", windowContext: "Finder. Local time: Mon", screenReferenced: false)
        #expect(ambientFinder.isEmpty)
        #expect(ambientFinder.badgeLabel == nil)

        let richCtx = VisualizeContext(
            appName: "Xcode",
            windowContext: "Xcode. Local time: Monday",
            activeTabTitle: "Swift Concurrency Proposal",
            activeTabURL: "https://swift.org/evolution",
            activeTabSelection: "actor ArtworkStore",
            recentExchanges: [
                VisualizeContext.ExchangeSnippet(user: "We are optimizing ArtworkStore", assistant: "It caches decoded images in memory.")
            ],
            activeSceneSummary: summary,
            hasScreenshot: true,
            screenReferenced: true
        )
        #expect(richCtx.requiresLiveContextGeneration)
        #expect(richCtx.badgeLabel == "Refined live")

        let screenCtx = VisualizeContext(appName: "Google Chrome", hasScreenshot: true, screenReferenced: true)
        #expect(screenCtx.badgeLabel == "Adapted to Google Chrome screen")

        let route = VisualizeRouter.route("explain how an LRU cache works in Swift")
        let prompt = VisualizePrompt.userPrompt(topic: "explain how an LRU cache works in Swift", route: route, context: richCtx)
        #expect(prompt.contains("[LIVE CONTEXT]"))
        #expect(prompt.contains("Active workspace app: Xcode"))
        #expect(prompt.contains("Swift Concurrency Proposal"))
        #expect(prompt.contains("actor ArtworkStore"))
        #expect(prompt.contains("Live screenshot attached"))
        #expect(prompt.contains("FOLLOW-UP REFINEMENT OF ACTIVE VISUALIZATION:"))
        #expect(prompt.contains("Optics Bench"))

        // 4. Contextualized or customized signature topics bypass static builtins for live LLM generation
        #expect(VisualizeBuiltinScenes.matchBuiltin(for: "explain how an LRU cache works", hasContext: false) != nil)
        #expect(VisualizeBuiltinScenes.matchBuiltin(for: "explain how an LRU cache works", hasContext: true) == nil)
        #expect(VisualizeBuiltinScenes.matchBuiltin(for: "explain how an LRU cache works in Swift") == nil)
        #expect(VisualizeBuiltinScenes.matchBuiltin(for: "explain how a Tesla car flies on Mars") == nil)
        #expect(VisualizeBuiltinScenes.matchBuiltin(for: "compare high-bypass turbofan vs fighter jet engine") == nil)
        // Offline fallback still provides the flagship model when no provider is configured
        let offline = VisualizeBuiltinScenes.fallbackScene(
            for: "explain how an LRU cache works in Swift",
            route: VisualizeRouter.route("explain how an LRU cache works in Swift")
        )
        #expect(offline.header.title == "LRU Cache in O(1)")
    }
}

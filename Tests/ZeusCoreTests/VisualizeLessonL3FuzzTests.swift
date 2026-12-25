import Foundation
import Testing
@testable import ZeusCore

@Suite("Visualize Live Lessons L3: 500-seed SplitMix64 state-machine, timing, metrics, and compiler fuzz")
struct VisualizeLessonL3FuzzTests {

    private struct SplitMix64 {
        private var state: UInt64

        init(seed: UInt64) {
            self.state = seed
        }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func nextInt(in range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound + 1)
            return range.lowerBound + Int(next() % span)
        }

        mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
            let unit = Double(next() >> 11) / Double(UInt64(1) << 53)
            return range.lowerBound + unit * (range.upperBound - range.lowerBound)
        }
    }

    @Test func splitMix64Fuzz500SeedsLessonPlanPreservesStateMachineInvariants() {
        for seed in UInt64(1)...500 {
            var rng = SplitMix64(seed: seed ^ 0xA5A5_5A5A_1234_5678)
            var plan = VisualizeLessonPlan()
            var isTerminal = false
            var isPaused = false
            var lastIssuedToken = 0
            var activeToken: Int? = nil

            for _ in 0..<45 {
                let choice = rng.nextInt(in: 0...10)
                let input: VisualizeLessonInput
                switch choice {
                case 0:
                    let intros: [String?] = [nil, "", "   ", "Let's look at how a turbine works."]
                    input = .start(introText: intros[rng.nextInt(in: 0...3)])
                case 1:
                    input = .stageReady
                case 2:
                    input = .stageFailed
                case 3:
                    let counts = [-2, 0, 1, 2, 3, Int.max / 2]
                    input = .beatsAppended(count: counts[rng.nextInt(in: 0...5)])
                case 4:
                    input = .beatStreamEnded
                case 5:
                    let token = activeToken ?? rng.nextInt(in: 0...12)
                    input = .beatSpeechFinished(token: token)
                case 6:
                    input = .beatSpeechFinished(token: rng.nextInt(in: -1...20))
                case 7:
                    input = .userPaused
                case 8:
                    input = .userResumed
                case 9:
                    input = .userSelectedBeat(rng.nextInt(in: -1...8))
                default:
                    input = .lessonClosed
                }

                let commands = plan.handle(input)

                // Once closed, no further commands are ever emitted.
                if isTerminal {
                    #expect(commands.isEmpty, "seed \(seed): closed plan emitted \(commands)")
                    continue
                }

                if case .userResumed = input {
                    isPaused = false
                }

                // Whenever speak(beat, token) is emitted, seekBeat(beat) must precede it in the same command batch.
                for (index, cmd) in commands.enumerated() {
                    switch cmd {
                    case .speakIntro(_, let token):
                        #expect(token > lastIssuedToken, "seed \(seed): non-monotonic intro token")
                        lastIssuedToken = token
                        activeToken = token
                        isPaused = false
                    case .speak(let beat, let token):
                        #expect(token > lastIssuedToken, "seed \(seed): non-monotonic beat token")
                        let priorSeeks = commands[..<index].contains(.seekBeat(beat))
                        #expect(priorSeeks, "seed \(seed): speak(\(beat)) emitted without prior seekBeat(\(beat))")
                        #expect(!isPaused, "seed \(seed): speak emitted while paused")
                        lastIssuedToken = token
                        activeToken = token
                    case .pauseStage:
                        isPaused = true
                        activeToken = nil
                    case .stopSpeech:
                        activeToken = nil
                    case .finished:
                        activeToken = nil
                    default:
                        break
                    }
                }

                if case .lessonClosed = input {
                    isTerminal = true
                }
            }
        }
    }

    @Test func splitMix64Fuzz500SeedsTimingMetricsAndCompilerStayFiniteAndValid() throws {
        let vocab = ["piston", "crankshaft", "rotor", "stator", "brushes", "batteries", "switches", "flywheel", "valve", "gear"]
        let faces = VisualizeLessonAttachFace.allCases
        let axes = VisualizeLessonAxis.allCases

        for seed in UInt64(1)...500 {
            var rng = SplitMix64(seed: seed ^ 0x517C_C1B7_2722_0A95)

            // 1. Fuzz VisualizeLessonTiming with valid + adversarial durations.
            let wordCount = rng.nextInt(in: 1...14)
            let narration = (0..<wordCount).map { _ in vocab[rng.nextInt(in: 0...(vocab.count - 1))] }.joined(separator: " ")
            let callouts = [
                VisualizeCalloutSpec(target: "part_\(vocab[rng.nextInt(in: 0...(vocab.count - 1))])", label: vocab[rng.nextInt(in: 0...(vocab.count - 1))]),
                VisualizeCalloutSpec(target: "anchor.\(vocab[rng.nextInt(in: 0...(vocab.count - 1))])", label: "Label \(seed)"),
            ]
            let durations: [Double?] = [nil, rng.nextDouble(in: 0.5...20.0), 0.0, -4.0, .infinity, .nan]
            let offsets = VisualizeLessonTiming.labelRevealOffsets(
                narration: narration,
                labels: callouts,
                speechDuration: durations[rng.nextInt(in: 0...(durations.count - 1))]
            )
            #expect(offsets.count == callouts.count)
            #expect(offsets.allSatisfy { $0.isFinite && $0 >= 0 })

            // 2. Fuzz VisualizeLessonCompiler + VisualizeLessonLayoutSolver + VisualizeStreamParser round-trip.
            let axis = axes[rng.nextInt(in: 0...(axes.count - 1))]
            let face = faces[rng.nextInt(in: 0...(faces.count - 1))]
            let kit: VisualizeLessonKit.SubAssembly
            switch rng.nextInt(in: 0...3) {
            case 0:
                kit = VisualizeLessonKit.shaftWithBearings(
                    idPrefix: "k\(seed)",
                    axis: axis,
                    length: rng.nextDouble(in: 1.4...4.6),
                    shaftRadius: rng.nextDouble(in: 0.08...0.24)
                )
            case 1:
                kit = VisualizeLessonKit.meshedGearPair(
                    idPrefix: "k\(seed)",
                    axis: axis,
                    driverRadius: rng.nextDouble(in: 0.4...1.1),
                    drivenRadius: rng.nextDouble(in: 0.25...0.7),
                    driverTeeth: rng.nextInt(in: 10...30),
                    drivenTeeth: rng.nextInt(in: 10...24)
                )
            case 2:
                kit = VisualizeLessonKit.singleCylinderCrankAssembly(
                    idPrefix: "k\(seed)",
                    boreRadius: rng.nextDouble(in: 0.55...1.05),
                    stroke: rng.nextDouble(in: 0.35...0.75)
                )
            default:
                kit = VisualizeLessonKit.statorRotorCore(
                    idPrefix: "k\(seed)",
                    outerRadius: rng.nextDouble(in: 1.1...1.8),
                    length: rng.nextDouble(in: 3.0...5.0)
                )
            }
            let hostID = try #require(kit.parts.first?.id)
            let mountID = "mount\(seed)"
            let mountPart = VisualizePartSpec(
                id: mountID,
                kind: .baseMount,
                label: "Mount",
                position: VisualizeVec3(x: rng.nextDouble(in: -20...20), y: rng.nextDouble(in: -20...20), z: rng.nextDouble(in: -20...20)),
                size: VisualizeVec3(x: rng.nextDouble(in: 0.4...1.5), y: rng.nextDouble(in: 0.2...0.8), z: rng.nextDouble(in: 0.4...1.5)),
                tone: .clayDark,
                finish: .brushed
            )

            let spec = VisualizeLessonSpec(
                slug: "fuzz_\(seed)",
                title: "Fuzz lesson \(seed)",
                topic: "fuzz \(seed)",
                beats: [
                    VisualizeLessonBeatSpec(id: "", label: "01 Core", narration: "Core mechanism runs smoothly."),
                    VisualizeLessonBeatSpec(id: "s2", label: "02 Mount", narration: "Attached mount seats against the core."),
                ],
                ops: [
                    .addKit(kit, beat: 0),
                    .addPart(mountPart, beat: 1),
                    .attach(VisualizeLessonAttachment(partID: mountID, hostID: hostID, face: face, clearance: rng.nextDouble(in: -0.05...0.2))),
                ]
            )

            let compiled = VisualizeLessonCompiler.compile(spec)
            #expect(compiled.report.framingFit.isFinite && compiled.report.framingFit >= 1.1, "seed \(seed): framingFit=\(compiled.report.framingFit)")
            #expect(compiled.report.floatingParts.isEmpty, "seed \(seed): floating=\(compiled.report.floatingParts)")
            #expect(compiled.report.escapingParts.isEmpty, "seed \(seed): escaping=\(compiled.report.escapingParts)")
            #expect(compiled.report.glassEnclosures.isEmpty, "seed \(seed): glass=\(compiled.report.glassEnclosures)")
            #expect(!compiled.report.motionParts.isEmpty, "seed \(seed): no motion")

            var parser = VisualizeStreamParser()
            _ = parser.feed(compiled.ndjson)
            let finished = parser.finish()
            let parsed = try #require(finished)
            #expect(parser.skippedObjectCount == 0, "seed \(seed): skipped=\(parser.skippedObjectCount)")
            #expect(parsed.parts.count == compiled.scene.parts.count)
            #expect(parsed.steps.count == 2)
        }
    }
}

import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// What one bench case measured. Counts come from the real executor and agent running against
/// `SyntheticDesktop`. Times are on the synthetic fake clock: waits the code requests (fixed sleeps) are exact,
/// and the capture, Accessibility, transcript and model delays are SIMULATED stand-ins, listed in `simulated`.
struct DesktopBenchCaseResult: Codable, Equatable {
    var name: String
    var steps: Int
    var screenshots: Int
    var capturesPerStep: Double
    var jpegEncodes: Int
    var jpegDecodes: Int
    var jpegDecodesPerStep: Double
    var fixedSleepMs: Int
    var fixedSleepMsPerStep: Double
    var reviews: Int
    var modelCalls: Int
    var bytesUploaded: Int
    var pointerMoves: Int
    var focusChanges: Int
    var hidPosts: Int
    var stageMs: [String: Int]
    var rounds: Int
    /// M1: key-up to the first action, from the trace (nil when the case posted nothing).
    var m1KeyUpToFirstActionMs: Int?
    /// M2: share of steps with no screenshot and no model call, and whether the turn sent zero network bytes.
    var m2StepsWithoutScreenshotOrModelShare: Double
    var m2ZeroNetworkBytes: Bool
    /// M3: pointer moves and focus changes (also listed above for the table).
    var m3PointerMoves: Int
    var m3FocusChanges: Int
    /// M4: steps whose "done" was backed by a checked predicate. Zero today, nothing checks one.
    var m4PredicateBackedSteps: Int
    /// M5: model round trips for the task.
    var m5ModelRoundTrips: Int
    var logLine: String
}

struct DesktopBenchReport: Codable {
    var label: String
    var simulated: SyntheticDesktop.SimulatedDelays
    var cases: [DesktopBenchCaseResult]
}

enum DesktopBenchCase: String, CaseIterable {
    case localPhrasebook = "local_phrasebook"
    case axLabel = "ax_label"
    /// The same pointing turn, after an earlier turn already walked the tree: the snapshot comes from the world model.
    case axLabelWarm = "ax_label_warm"
    case reviewedClick = "reviewed_click"
    case typedText = "typed_text"
    case modelThreeStep = "model_three_step"
    case stopMidRun = "stop_mid_run"
}

/// Drives the real executor and agent against `SyntheticDesktop` for a fixed suite of cases.
@MainActor
enum DesktopBench {
    static let simulatedLabel = "Capture, Accessibility, transcript and model delays are SIMULATED on a fake clock. "
        + "Counts, fixed sleeps and review counts are real: they come from the shipped executor and agent code."

    static func run(_ benchCase: DesktopBenchCase) async throws -> DesktopBenchCaseResult {
        let desk = SyntheticDesktop()
        let executor = DesktopCopilotExecutor.shared
        let agent = DesktopCopilotAgent.shared
        let review = DesktopActionReviewController.shared
        let latency = VoiceLatency.shared
        let suiteName = NSTemporaryDirectory() + "zeus.desktop-bench.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = DesktopCopilotSettings(defaults: defaults)
        settings.enabled = true
        let priorSettings = agent.settings
        let priorHost = executor.host
        agent.settings = settings

        var reviews = 0
        var finishedLine = ""
        executor.resetSession()
        agent.resetConversation()
        executor.host = desk
        executor.accessibilityTrustedOverride = { true }
        executor.screenPermissionOverride = { true }
        executor.physicalPointerEnabledOverride = { true }
        executor.counters = DesktopRunCounters()
        review.approvalOverride = { _ in
            reviews += 1
            return true
        }
        defer {
            agent.stop()
            agent.resetConversation()
            agent.settings = priorSettings
            executor.host = priorHost
            executor.accessibilityTrustedOverride = nil
            executor.screenPermissionOverride = nil
            executor.physicalPointerEnabledOverride = nil
            review.approvalOverride = nil
            latency.elapsedMsOverride = nil
            latency.emitOverride = nil
            DesktopOverlayMarksController.shared.clear()
            defaults.removePersistentDomain(forName: suiteName)
        }

        if benchCase == .axLabelWarm {
            // The earlier turn that left the world model warm. It runs before the measured turn starts.
            _ = await executor.pointLocally("point to the Save button")
        }

        let clockStartMs = desk.clockMs
        latency.elapsedMsOverride = { Int(desk.clockMs - clockStartMs) }
        latency.emitOverride = { finishedLine = $0 }
        latency.begin()
        desk.advanceClock(byMs: desk.delays.transcriptMs)
        latency.mark(.transcriptFinal)

        let savedControl = DesktopControlMap.build(
            snapshot: DesktopControlSnapshot(windowID: desk.windowID, controls: desk.controls),
            bounds: desk.displayBounds
        ).first { $0.name == "Save" }
        let save = try #require(savedControl)

        switch benchCase {
        case .localPhrasebook:
            _ = await agent.tryLocalOrPoint("scroll down", fromVoice: false)

        case .axLabel, .axLabelWarm:
            // Today there is no local "click <label>" route: every click is reviewed and model-driven.
            // The nearest local AX route is pointing, which is what this case measures.
            _ = await agent.tryLocalOrPoint("point to the Save button", fromVoice: true)

        case .reviewedClick:
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            _ = try await executor.execute(steps: [DesktopActionStep(action: .click, x: Double(save.x), y: Double(save.y))], localOnly: false)

        case .typedText:
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            _ = try await executor.execute(steps: [DesktopActionStep(action: .type, text: "synthetic note text")], localOnly: false)

        case .modelThreeStep:
            desk.modelReplies = Self.threeScrollsThenDone
            _ = await agent.run("scroll the synthetic note", fromVoice: false)

        case .stopMidRun:
            desk.modelReplies = Self.threeScrollsThenDone
            desk.onPost = { _ in
                desk.onPost = nil
                agent.stop()
            }
            _ = await agent.run("scroll the synthetic note", fromVoice: false)
        }

        latency.finish()
        let trace = try #require(latency.last)
        let counters = executor.counters
        let stepCount = max(counters.steps, 1)
        var stageMs: [String: Int] = [:]
        for stage in [VoiceStage.transcriptFinal] + VoiceStage.desktopStages {
            if let value = trace.ms(stage) { stageMs[stage.rawValue] = value }
        }
        return DesktopBenchCaseResult(
            name: benchCase.rawValue,
            steps: counters.steps,
            screenshots: counters.screenshots,
            capturesPerStep: Double(counters.screenshots) / Double(stepCount),
            jpegEncodes: counters.jpegEncodes,
            jpegDecodes: counters.jpegDecodes,
            jpegDecodesPerStep: Double(counters.jpegDecodes) / Double(stepCount),
            fixedSleepMs: desk.fixedSleepMs,
            fixedSleepMsPerStep: Double(desk.fixedSleepMs) / Double(stepCount),
            reviews: reviews,
            modelCalls: counters.modelCalls,
            bytesUploaded: counters.bytesUploaded,
            pointerMoves: counters.pointerMoves,
            focusChanges: counters.focusChanges,
            hidPosts: counters.hidPosts,
            stageMs: stageMs,
            rounds: trace.roundCount,
            m1KeyUpToFirstActionMs: trace.ms(.inputPosted),
            m2StepsWithoutScreenshotOrModelShare: counters.steplessShare,
            m2ZeroNetworkBytes: counters.zeroNetworkBytes,
            m3PointerMoves: counters.pointerMoves,
            m3FocusChanges: counters.focusChanges,
            m4PredicateBackedSteps: counters.predicateBackedSteps,
            m5ModelRoundTrips: counters.modelCalls,
            logLine: finishedLine
        )
    }

    /// Three reviewed-free scroll steps, then a final empty-step reply. Each string completes the JSON the
    /// scripted model started (`{"answer":"",` then a newline).
    static let threeScrollsThenDone = [
        "\"steps\":[{\"action\":\"scroll\",\"dy\":300}]}",
        "\"steps\":[{\"action\":\"scroll\",\"dy\":300}]}",
        "\"steps\":[{\"action\":\"scroll\",\"dy\":300}]}",
        "\"steps\":[]}",
    ]

    static func runAll() async throws -> DesktopBenchReport {
        var results: [DesktopBenchCaseResult] = []
        for benchCase in DesktopBenchCase.allCases { results.append(try await run(benchCase)) }
        return DesktopBenchReport(label: simulatedLabel, simulated: SyntheticDesktop.SimulatedDelays(), cases: results)
    }

    static func markdown(_ report: DesktopBenchReport) -> String {
        var lines = [
            "# Desktop bench (synthetic)", "",
            report.label, "",
            "| case | steps | captures/step | decodes/step | fixed sleep ms | reviews | model calls | bytes up | pointer moves | HID posts | first action ms (simulated clock) | steps free of screenshot and model |",
            "|---|---|---|---|---|---|---|---|---|---|---|---|",
        ]
        for result in report.cases {
            let first = result.m1KeyUpToFirstActionMs.map(String.init) ?? "-"
            lines.append("| \(result.name) | \(result.steps) | \(fixed(result.capturesPerStep)) | \(fixed(result.jpegDecodesPerStep)) | \(result.fixedSleepMs) | \(result.reviews) | \(result.modelCalls) | \(result.bytesUploaded) | \(result.pointerMoves) | \(result.hidPosts) | \(first) | \(fixed(result.m2StepsWithoutScreenshotOrModelShare)) |")
        }
        lines += ["", "Simulated delays (ms): transcript \(report.simulated.transcriptMs), capture \(report.simulated.captureMs), AX snapshot \(report.simulated.accessibilitySnapshotMs), model first line \(report.simulated.modelFirstLineMs), model rest of reply \(report.simulated.modelRestOfReplyMs).",
                  "M4 (done backed by a predicate): 0 steps in every case. Nothing checks a predicate today."]
        return lines.joined(separator: "\n") + "\n"
    }

    private static func fixed(_ value: Double) -> String { String(format: "%.2f", value) }

    /// Writes `desktop-bench.json` and `desktop-bench.md` to `ZEUS_DESKTOP_BENCH_OUT`, else the temp directory.
    static func write(_ report: DesktopBenchReport) throws -> URL {
        let directory = ProcessInfo.processInfo.environment["ZEUS_DESKTOP_BENCH_OUT"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(report).write(to: directory.appendingPathComponent("desktop-bench.json"))
        try markdown(report).write(to: directory.appendingPathComponent("desktop-bench.md"), atomically: true, encoding: .utf8)
        return directory
    }
}

/// Nested in the Desktop Copilot suite on purpose: both drive the shared executor and agent singletons, and a
/// serialized parent keeps its children from running beside each other.
extension DesktopCopilotAppTests {
@MainActor
@Suite("Desktop bench", .serialized)
struct DesktopBenchAppTests {
    // MARK: Baselines. The regression floor: today's measured counts. A lane that makes one worse fails here.

    @Test func baseline_localPhrasebook_takesNoScreenshotNoModelAndNoSleep() async throws {
        let result = try await DesktopBench.run(.localPhrasebook)
        #expect(result.steps == 1)
        #expect(result.screenshots == 0)
        #expect(result.modelCalls == 0)
        #expect(result.fixedSleepMs == 0)
        #expect(result.hidPosts == 1)
        #expect(result.m2StepsWithoutScreenshotOrModelShare == 1)
        #expect(result.m2ZeroNetworkBytes)
        #expect(result.stageMs["route_decided"] != nil)
        #expect(result.stageMs["input_posted"] != nil)
    }

    @Test func baseline_axLabel_pointsFromOneAccessibilityReadWithNoFrame() async throws {
        let result = try await DesktopBench.run(.axLabel)
        #expect(result.screenshots == 0)
        #expect(result.modelCalls == 0)
        #expect(result.hidPosts == 0)
        #expect(result.stageMs["ax_snapshot"] != nil)
        #expect(result.stageMs["route_decided"] != nil)
    }

    @Test func baseline_axLabelWarm_pointsWithNoFrameAndNoWalk() async throws {
        let result = try await DesktopBench.run(.axLabelWarm)
        #expect(result.screenshots == 0)
        #expect(result.modelCalls == 0)
        #expect(result.hidPosts == 0)
        #expect(result.stageMs["ax_snapshot"] != nil)
    }

    @Test func baseline_reviewedClick_takesThreeCapturesDecodesThemAndSleeps140ms() async throws {
        let result = try await DesktopBench.run(.reviewedClick)
        #expect(result.steps == 1)
        #expect(result.screenshots == 3, "observe, patch recheck after review, verify")
        #expect(result.capturesPerStep == 3)
        #expect(result.jpegDecodes == 3)
        #expect(result.jpegEncodes == 3)
        #expect(result.fixedSleepMs == 140, "85 ms after review plus 55 ms AXPress settle")
        #expect(result.reviews == 1)
        #expect(result.pointerMoves == 0, "a button at its centre is pressed through Accessibility")
        #expect(result.m4PredicateBackedSteps == 0)
        for stage in ["review_shown", "review_answered", "input_posted", "settle_done", "verify_done", "frame_ready"] {
            #expect(result.stageMs[stage] != nil, "missing \(stage)")
        }
    }

    @Test func baseline_typedText_isReviewedAndTakesThreeCaptures() async throws {
        let result = try await DesktopBench.run(.typedText)
        #expect(result.screenshots == 3)
        #expect(result.fixedSleepMs == 152, "85 review, 12 between text chunks, 55 settle")
        #expect(result.reviews == 1)
        #expect(result.hidPosts == 1)
    }

    @Test func baseline_modelThreeStep_bufferedReplyCostsFourModelCallsAndOneCapturePerStepPlusFirst() async throws {
        let result = try await DesktopBench.run(.modelThreeStep)
        #expect(result.steps == 3)
        #expect(result.modelCalls == 4, "three actions and one closing reply")
        #expect(result.m5ModelRoundTrips == 4)
        #expect(result.screenshots == 4, "round 0 capture, then one verify capture per step; later rounds reuse it")
        #expect(result.fixedSleepMs == 165)
        #expect(result.rounds == 4)
        #expect(result.m2StepsWithoutScreenshotOrModelShare == 0)
        #expect(!result.m2ZeroNetworkBytes)
        #expect(result.stageMs["model_first_line"] != nil)
        #expect(result.stageMs["model_reply"] != nil)
        #expect(result.logLine.contains("rounds=4"))
        #expect(result.logLine.contains("r1_input_posted="))
    }

    @Test func baseline_stopMidRun_postsNothingAfterTheStop() async throws {
        let result = try await DesktopBench.run(.stopMidRun)
        #expect(result.hidPosts == 1, "only the event that triggered the stop")
        #expect(result.stageMs["stop_ack"] != nil)
        #expect(result.modelCalls == 1, "no round starts after the stop")
    }

    @Test func baseline_logLinesCarryCountsAndMillisecondsOnly() async throws {
        let report = try await DesktopBench.runAll()
        for result in report.cases {
            #expect(!result.logLine.isEmpty, "\(result.name) wrote no line")
            #expect(!result.logLine.contains("Save"), "a control name reached the log")
            #expect(!result.logLine.contains("synthetic"), "transcript or note text reached the log")
        }
    }

    // MARK: Targets. Expected to fail today. A lane that meets one removes its known-issue wrapper.

    /// R2: the Accessibility read after the first walk costs the cached level, not another walk.
    @Test func target_axSnapshot_dropsToCachedLevelOnceTheWorldModelIsWarm() async throws {
        let cold = try await DesktopBench.run(.axLabel)
        let warm = try await DesktopBench.run(.axLabelWarm)
        func axMs(_ result: DesktopBenchCaseResult) throws -> Double {
            let snapshot = try #require(result.stageMs["ax_snapshot"])
            let transcript = try #require(result.stageMs[VoiceStage.transcriptFinal.rawValue])
            return Double(snapshot - transcript)
        }
        #expect(try axMs(cold) >= DesktopLatencyBudget.axCold.p50Ms, "a cold walk is the simulated 40 ms")
        #expect(DesktopLatencyBudget.axCached.isMet(by: try axMs(warm)), "a warm read is within the cached target of \(DesktopLatencyBudget.axCached.p50Ms) ms")
    }

    @Test func target_reviewedClick_oneCapturePerStep() async throws {
        let result = try await DesktopBench.run(.reviewedClick)
        withKnownIssue("Observe, patch recheck and verify each capture: three per step until L1 (frame stream)") {
            #expect(result.capturesPerStep <= Double(DesktopLatencyBudget.capturesPerStep))
        }
    }

    @Test func target_reviewedClick_noJPEGDecodeOnTheActionPath() async throws {
        let result = try await DesktopBench.run(.reviewedClick)
        withKnownIssue("Every capture decodes its JPEG back to a CGImage until L1") {
            #expect(result.jpegDecodesPerStep <= Double(DesktopLatencyBudget.jpegDecodesPerStep))
        }
    }

    @Test func target_reviewedClick_noFixedSleeps() async throws {
        let result = try await DesktopBench.run(.reviewedClick)
        withKnownIssue("85 ms and 55 ms fixed sleeps until L1 (settle by quiet) and L3 (event input)") {
            #expect(result.fixedSleepMsPerStep <= Double(DesktopLatencyBudget.fixedSleepMsPerStep))
        }
    }

    @Test func target_reviewedClick_doneIsBackedByAPredicate() async throws {
        let result = try await DesktopBench.run(.reviewedClick)
        withKnownIssue("Verification compares frames; no step is backed by a checked predicate until R4") {
            #expect(result.m4PredicateBackedSteps >= result.steps)
        }
    }

    @Test func target_modelRun_mostStepsNeedNoScreenshotOrModelCall() async throws {
        let result = try await DesktopBench.run(.modelThreeStep)
        withKnownIssue("A model run takes a frame and a model call for every step until R1 and R4") {
            #expect(result.m2StepsWithoutScreenshotOrModelShare >= 0.7)
        }
    }

    // MARK: Report

    @Test func benchWritesJSONAndMarkdownReport() async throws {
        let report = try await DesktopBench.runAll()
        #expect(report.cases.map(\.name) == DesktopBenchCase.allCases.map(\.rawValue))
        let directory = try DesktopBench.write(report)
        let json = try Data(contentsOf: directory.appendingPathComponent("desktop-bench.json"))
        let decoded = try JSONDecoder().decode(DesktopBenchReport.self, from: json)
        #expect(decoded.cases == report.cases)
        let table = try String(contentsOf: directory.appendingPathComponent("desktop-bench.md"), encoding: .utf8)
        #expect(table.contains("SIMULATED"))
        #expect(table.contains("reviewed_click"))
        #expect(!table.contains("\u{2014}"))
    }
}
}

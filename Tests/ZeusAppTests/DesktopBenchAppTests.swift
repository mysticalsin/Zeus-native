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
    /// Frame reads from the host, observation included.
    var screenshots: Int
    var capturesPerStep: Double
    /// The reads made inside a step (the post-review recheck, verification, a screenshot copy), and per step.
    var actionPathFrameReads: Int
    var actionPathFramesPerStep: Double
    var jpegEncodes: Int
    var jpegDecodes: Int
    var jpegDecodesPerStep: Double
    var fixedSleepMs: Int
    var fixedSleepMsPerStep: Double
    /// Input posted to verification done, from the trace: settle plus verify, in simulated milliseconds.
    var verifyMs: Int?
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
    /// Stop requested to stop acknowledged (kill flag set), from the trace. Nil when the case did not stop.
    var stopAckMs: Int?
    var logLine: String
    /// The frame-stream lifecycle events the run sent, in order.
    var streamNotes: [String]
}

struct DesktopBenchReport: Codable {
    var label: String
    var simulated: SyntheticDesktop.SimulatedDelays
    var cases: [DesktopBenchCaseResult]
}

enum DesktopBenchCase: String, CaseIterable {
    case localPhrasebook = "local_phrasebook"
    case axPoint = "ax_point"
    /// The same pointing turn, after an earlier turn already walked the tree: the snapshot comes from the world model.
    case axPointWarm = "ax_point_warm"
    case reviewedClick = "reviewed_click"
    case typedText = "typed_text"
    case rawClick = "raw_click"
    case rawClickWithHover = "raw_click_hover"
    case modelThreeStep = "model_three_step"
    case stopMidRun = "stop_mid_run"
}

/// Drives the real executor and agent against `SyntheticDesktop` for a fixed suite of cases.
@MainActor
enum DesktopBench {
    /// The model turn between the first look and the first input in the hand-driven cases: longer than the early
    /// settle exit's 500 ms floor of watched stream time, as a real one is.
    static let modelTurnBeforeTheFirstStepMs = 600

    static let simulatedLabel = "Capture, Accessibility, transcript and model delays are SIMULATED on a fake clock. "
        + "Counts, fixed sleeps and review counts are real: they come from the shipped executor and agent code."

    /// `meanwhile` runs once the measured turn has begun: whatever else the process does in the middle of it.
    static func run(_ benchCase: DesktopBenchCase,
                    meanwhile: (@MainActor () async -> Void)? = nil) async throws -> DesktopBenchCaseResult {
        try await VoiceLatency.$isolated.withValue(VoiceLatency()) {
            try await measure(benchCase, meanwhile: meanwhile)
        }
    }

    private static func measure(_ benchCase: DesktopBenchCase,
                                meanwhile: (@MainActor () async -> Void)?) async throws -> DesktopBenchCaseResult {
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
        executor.testingInstallHost(desk)
        executor.accessibilityTrustedOverride = { true }
        executor.screenPermissionOverride = { true }
        executor.physicalPointerEnabledOverride = { true }
        executor.counters = DesktopRunCounters()
        review.testingDeclinesWithoutOverride = true
        review.approvalOverride = { _ in
            reviews += 1
            return true
        }
        defer {
            agent.stop()
            agent.resetConversation()
            agent.settings = priorSettings
            executor.testingInstallHost(priorHost)
            executor.accessibilityTrustedOverride = nil
            executor.screenPermissionOverride = nil
            executor.physicalPointerEnabledOverride = nil
            review.approvalOverride = nil
            review.testingDeclinesWithoutOverride = false
            latency.elapsedMsOverride = nil
            latency.emitOverride = nil
            DesktopOverlayMarksController.shared.clear()
            defaults.removePersistentDomain(forName: suiteName)
        }

        if benchCase == .axPointWarm {
            // The earlier turn that left the world model warm. It runs before the measured turn starts.
            _ = await executor.pointLocally("point to the Save button")
        }

        let clockStartMs = desk.clockMs
        latency.elapsedMsOverride = { Int(desk.clockMs - clockStartMs) }
        latency.emitOverride = { finishedLine = $0 }
        latency.begin()
        desk.advanceClock(byMs: desk.delays.transcriptMs)
        latency.mark(.transcriptFinal)
        await meanwhile?()

        let savedControl = DesktopControlMap.build(
            snapshot: DesktopControlSnapshot(windowID: desk.windowID, controls: desk.controls),
            bounds: desk.displayBounds
        ).first { $0.name == "Save" }
        let save = try #require(savedControl)

        switch benchCase {
        case .localPhrasebook:
            _ = await agent.tryLocalOrPoint("scroll down", fromVoice: false)

        case .axPoint, .axPointWarm:
            // Today there is no local "click <label>" route: every click is reviewed and model-driven.
            // The nearest local AX route is pointing, which is what this case measures.
            _ = await agent.tryLocalOrPoint("point to the Save button", fromVoice: true)

        case .reviewedClick:
            // What the agent does when it routes a desktop run: the only thing that asks for the stream.
            executor.noteFrameStream(.sessionStart)
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            desk.advanceClock(byMs: Self.modelTurnBeforeTheFirstStepMs)
            _ = try await executor.execute(steps: [DesktopActionStep(action: .click, x: Double(save.x), y: Double(save.y))], localOnly: false)

        case .typedText:
            executor.noteFrameStream(.sessionStart)
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            desk.advanceClock(byMs: Self.modelTurnBeforeTheFirstStepMs)
            _ = try await executor.execute(steps: [DesktopActionStep(action: .type, text: "synthetic note text")], localOnly: false)

        case .rawClick:
            // A click on empty note area: no control is hit, so it takes the raw pointer path.
            executor.noteFrameStream(.sessionStart)
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            desk.advanceClock(byMs: Self.modelTurnBeforeTheFirstStepMs)
            _ = try await executor.execute(steps: [DesktopActionStep(action: .click, x: 100, y: 100)], localOnly: false)

        case .rawClickWithHover:
            // The same click on an app that fades a hover highlight in as the pointer arrives.
            desk.hoverHighlightRect = DesktopRect(x: 40, y: 40, width: 60, height: 30)
            desk.hoverHighlightDelaysMs = [5, 40, 60]
            // The app answers the click somewhere else on screen (a panel opening), as a real one does.
            desk.regionPainting = true
            desk.reactionDirtyRect = DesktopRect(x: 300, y: 200, width: 100, height: 60)
            executor.noteFrameStream(.sessionStart)
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            desk.advanceClock(byMs: Self.modelTurnBeforeTheFirstStepMs)
            _ = try await executor.execute(steps: [DesktopActionStep(action: .click, x: 100, y: 100)], localOnly: false)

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
            actionPathFrameReads: counters.actionPathFrameReads,
            actionPathFramesPerStep: Double(counters.actionPathFrameReads) / Double(stepCount),
            jpegEncodes: counters.jpegEncodes,
            jpegDecodes: counters.jpegDecodes,
            jpegDecodesPerStep: Double(counters.jpegDecodes) / Double(stepCount),
            fixedSleepMs: desk.fixedSleepMs,
            fixedSleepMsPerStep: Double(desk.fixedSleepMs) / Double(stepCount),
            verifyMs: stageMs["verify_done"].flatMap { done in stageMs["input_posted"].map { done - $0 } },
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
            stopAckMs: { if let requested = trace.ms(.stopRequested), let ack = trace.ms(.stopAck) { return ack - requested } else { return nil } }(),
            logLine: finishedLine,
            streamNotes: desk.lifecycleNotes.map { String(describing: $0) }
        )
    }

    /// Collects the lines the trace writes, for tests that drive the agent without `run(_:)`.
    final class LineBox: @unchecked Sendable { var value: [String] = [] }

    /// The setup `run(_:)` does, for a test that drives the real agent itself: a synthetic desk on the executor,
    /// the fake clock on the trace, and every finished line collected. Everything is restored afterwards.
    static func withScopedDesk<T>(_ body: (SyntheticDesktop, LineBox) async throws -> T) async throws -> T {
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
        let lines = LineBox()
        agent.settings = settings
        executor.resetSession()
        agent.resetConversation()
        executor.testingInstallHost(desk)
        executor.accessibilityTrustedOverride = { true }
        executor.screenPermissionOverride = { true }
        executor.physicalPointerEnabledOverride = { true }
        executor.counters = DesktopRunCounters()
        review.testingDeclinesWithoutOverride = true
        review.approvalOverride = { _ in true }
        let clockStartMs = desk.clockMs
        latency.elapsedMsOverride = { Int(desk.clockMs - clockStartMs) }
        latency.emitOverride = { lines.value.append($0) }
        defer {
            agent.stop()
            agent.resetConversation()
            agent.settings = priorSettings
            executor.testingInstallHost(priorHost)
            executor.accessibilityTrustedOverride = nil
            executor.screenPermissionOverride = nil
            executor.physicalPointerEnabledOverride = nil
            review.approvalOverride = nil
            review.testingDeclinesWithoutOverride = false
            latency.elapsedMsOverride = nil
            latency.emitOverride = nil
            DesktopOverlayMarksController.shared.clear()
            defaults.removePersistentDomain(forName: suiteName)
        }
        return try await body(desk, lines)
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
            "| case | steps | frame reads/step | in-step reads/step | decodes/step | fixed sleep ms | verify ms (simulated) | reviews | model calls | bytes up | pointer moves | HID posts | first action ms (simulated clock) | steps free of screenshot and model |",
            "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|",
        ]
        for result in report.cases {
            let first = result.m1KeyUpToFirstActionMs.map(String.init) ?? "-"
            let verify = result.verifyMs.map(String.init) ?? "-"
            lines.append("| \(result.name) | \(result.steps) | \(fixed(result.capturesPerStep)) | \(fixed(result.actionPathFramesPerStep)) | \(fixed(result.jpegDecodesPerStep)) | \(result.fixedSleepMs) | \(verify) | \(result.reviews) | \(result.modelCalls) | \(result.bytesUploaded) | \(result.pointerMoves) | \(result.hidPosts) | \(first) | \(fixed(result.m2StepsWithoutScreenshotOrModelShare)) |")
        }
        lines += ["", "Simulated delays (ms): transcript \(report.simulated.transcriptMs), capture \(report.simulated.captureMs), AX snapshot \(report.simulated.accessibilitySnapshotMs), model first line \(report.simulated.modelFirstLineMs), model rest of reply \(report.simulated.modelRestOfReplyMs).",
                  "Fixed sleeps: the Accessibility-press, typed-text and scroll paths wait on frame events. The raw-click path still keeps a 15 ms wait after the pointer moves (35 ms more when the bar parks, not exercised here), and typed text paces its chunks by 12 ms. Neither claims zero.",
                  "Early settle exit: it needs 500 ms of watched stream time, the review card's time not counted. The hand-driven cases model a 600 ms model turn first. model_three_step runs the simulated 450 ms turn, so its first step sits just under the floor and keeps the full 330 ms quiet window: an artifact of the simulated turn, not a regression.",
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

    @Test func baseline_axPoint_pointsFromOneAccessibilityReadWithNoFrame() async throws {
        let result = try await DesktopBench.run(.axPoint)
        #expect(result.screenshots == 0)
        #expect(result.modelCalls == 0)
        #expect(result.hidPosts == 0)
        #expect(result.stageMs["ax_snapshot"] != nil)
        #expect(result.stageMs["route_decided"] != nil)
    }

    /// Suites outside the desktop parent run real voice turns in parallel, and a turn that ends closes whatever
    /// trace is open. A bench case must keep its own marks when that happens in the middle of it.
    @Test func anotherSuitesTurnEndingDoesNotCloseTheBenchTrace() async throws {
        let result = try await DesktopBench.run(.axPoint, meanwhile: {
            // Detached, like another suite's test: it does not inherit this task's values.
            await Task.detached { @MainActor in VoiceLatency.shared.finish() }.value
        })
        #expect(result.stageMs["ax_snapshot"] != nil)
        #expect(result.stageMs["route_decided"] != nil)
    }

    @Test func baseline_axPointWarm_pointsWithNoFrameAndNoWalk() async throws {
        let result = try await DesktopBench.run(.axPointWarm)
        #expect(result.screenshots == 0)
        #expect(result.modelCalls == 0)
        #expect(result.hidPosts == 0)
        #expect(result.stageMs["ax_snapshot"] != nil)
    }

    @Test func baseline_reviewedClick_readsThreeFramesDecodesNoneAndNeverSleeps() async throws {
        let result = try await DesktopBench.run(.reviewedClick)
        #expect(result.steps == 1)
        #expect(result.screenshots == 3, "observe, the patch recheck after review, and the compare that confirms the change")
        #expect(result.capturesPerStep == 3)
        #expect(result.actionPathFrameReads == 2, "the recheck and the confirming compare are inside the step")
        #expect(result.jpegDecodes == 0, "stream frames stay images")
        #expect(result.jpegEncodes == 0, "no model upload, no JPEG")
        #expect(result.fixedSleepMs == 0, "settle waits on frame events, not a timer")
        #expect(result.reviews == 1)
        #expect(result.pointerMoves == 0, "a button at its centre is pressed through Accessibility")
        #expect(result.m4PredicateBackedSteps == 0)
        for stage in ["review_shown", "review_answered", "input_posted", "settle_done", "verify_done", "frame_ready"] {
            #expect(result.stageMs[stage] != nil, "missing \(stage)")
        }
    }

    @Test func baseline_rawClick_keepsItsHoverWaitAndSaysSo() async throws {
        let result = try await DesktopBench.run(.rawClick)
        #expect(result.steps == 1)
        #expect(result.fixedSleepMs == 15, "the wait after the pointer moves is a fixed sleep, not an event wait")
        #expect(result.reviews == 1)
        #expect(result.actionPathFrameReads == 4, "recheck after review, baseline after the pointer moved, recheck before the click, verification compare")
        let table = DesktopBench.markdown(DesktopBenchReport(label: DesktopBench.simulatedLabel, simulated: SyntheticDesktop.SimulatedDelays(), cases: [result]))
        #expect(table.contains("raw-click path still keeps"))
    }

    @Test func baseline_typedText_isReviewedTakesTwoFrameReadsAndOnlyPacesTheTextChunks() async throws {
        let result = try await DesktopBench.run(.typedText)
        #expect(result.screenshots == 3)
        #expect(result.actionPathFrameReads == 2)
        #expect(result.fixedSleepMs == 12, "the 12 ms between text chunks stays until L3; review and settle no longer sleep")
        #expect(result.reviews == 1)
        #expect(result.hidPosts == 1)
        // Typed text is reviewed, and the review restarts the stream: the new session has not watched 150 ms at
        // the input, so no early settle exit and the keyboard's full 160 ms quiet window runs (about 158 ms).
        let verifyMs = try #require(result.verifyMs)
        #expect(verifyMs <= Int(DesktopLatencyBudget.verifyKeyboard.p95Ms), "typed text verify took \(verifyMs) ms (simulated)")
        withKnownIssue("a reviewed typing step gets no early settle exit: its restarted stream has watched under 150 ms") {
            #expect(DesktopLatencyBudget.verifyKeyboard.isMet(by: Double(verifyMs)), "typed text verify took \(verifyMs) ms (simulated)")
        }
    }

    @Test func baseline_modelThreeStep_bufferedReplyCostsFourModelCallsAndOneCapturePerStepPlusFirst() async throws {
        let result = try await DesktopBench.run(.modelThreeStep)
        #expect(result.steps == 3)
        #expect(result.modelCalls == 4, "three actions and one closing reply")
        #expect(result.m5ModelRoundTrips == 4)
        #expect(result.screenshots == 7, "one observation per round, and one confirming compare per scroll")
        #expect(result.actionPathFrameReads == 3)
        #expect(result.fixedSleepMs == 0, "was 165 ms: three 55 ms settles")
        #expect(result.rounds == 4)
        #expect(result.m2StepsWithoutScreenshotOrModelShare == 0)
        #expect(!result.m2ZeroNetworkBytes)
        let firstLine = try #require(result.stageMs["model_first_line"])
        let reply = try #require(result.stageMs["model_reply"])
        #expect(firstLine < reply, "a streamed reply has its first line before its last chunk")
        #expect(result.logLine.contains("rounds=4"))
        #expect(result.logLine.contains("r1_input_posted="))
    }

    @Test func baseline_stopMidRun_postsNothingAfterTheStop() async throws {
        let result = try await DesktopBench.run(.stopMidRun)
        #expect(result.hidPosts == 1, "only the event that triggered the stop")
        #expect(result.stageMs["stop_requested"] != nil, "the stop request has its own origin mark")
        #expect(result.stageMs["stop_ack"] != nil)
        #expect(result.logLine.contains("stop_ms="), "the line reports the request to ack delta")
        #expect(!result.logLine.contains("stop_ms=-"))
        #expect(result.modelCalls == 1, "no round starts after the stop")
    }

    @Test func aVoiceTurnBeganMidTypedRunKeepsItsOwnLine() async throws {
        let latency = VoiceLatency.shared
        var clockMs = 0
        var lines: [String] = []
        latency.elapsedMsOverride = { clockMs }
        latency.emitOverride = { lines.append($0) }
        defer {
            latency.finish()
            latency.elapsedMsOverride = nil
            latency.emitOverride = nil
        }
        let typedTurn = latency.begin()
        var voiceTurn = ""
        await VoiceLatency.$scopedTurn.withValue(typedTurn) {
            latency.mark(.routeDecided)
            clockMs = 50
            voiceTurn = latency.begin()
            clockMs = 120
            latency.mark(.transcriptFinal)
            // The typed run is still going. Its marks and its finish belong to its own turn.
            latency.setRound(1)
            latency.mark(.frameReady)
            latency.mark(.inputPosted)
            latency.finish(turn: typedTurn)
        }
        #expect(typedTurn != voiceTurn)
        #expect(lines.count == 1, "only the typed turn ended")
        #expect(lines.first?.contains("turn=\(typedTurn)") == true)
        #expect(lines.first?.contains("route_decided=0") == true)
        #expect(lines.first?.contains("turn_end=50") == true)
        #expect(lines.first?.contains("frame_ready=-") == true, "a typed mark after the handover must not land anywhere")

        clockMs = 700
        latency.mark(.firstAudio)
        latency.finish(turn: voiceTurn)
        #expect(lines.count == 2)
        let voiceLine = try #require(lines.last)
        #expect(voiceLine.contains("turn=\(voiceTurn)"))
        #expect(voiceLine.contains("first_audio=700"))
        #expect(voiceLine.contains("ttfa=700"))
        #expect(!voiceLine.contains("frame_ready"), "the typed run's marks reached the voice line")
        #expect(!voiceLine.contains("input_posted"), "the typed run's marks reached the voice line")
    }

    @Test func aTypedRunNeverFinishesAVoiceTurnThatStartedAfterIt() {
        let latency = VoiceLatency.shared
        var lines: [String] = []
        latency.elapsedMsOverride = { 10 }
        latency.emitOverride = { lines.append($0) }
        defer {
            latency.finish()
            latency.elapsedMsOverride = nil
            latency.emitOverride = nil
        }
        let typedTurn = latency.begin()
        let voiceTurn = latency.begin()
        latency.finish(turn: typedTurn)
        #expect(latency.isActive, "a stale finish closed the newer voice turn")
        latency.finish(turn: voiceTurn)
        #expect(!latency.isActive)
    }

    @Test func stopMarksOnlyCountWhileADesktopRunIsActive() {
        let latency = VoiceLatency.shared
        var lines: [String] = []
        latency.elapsedMsOverride = { 10 }
        latency.emitOverride = { lines.append($0) }
        defer {
            latency.finish()
            latency.elapsedMsOverride = nil
            latency.emitOverride = nil
        }
        latency.begin()
        latency.markStopRequested(desktopRunActive: false)
        latency.markStopAcknowledged(desktopRunActive: false)
        latency.finish()
        #expect(lines.isEmpty, "a spoken stop with no desktop run turned a plain voice turn into a desktop line")

        latency.begin()
        latency.markStopRequested(desktopRunActive: true)
        latency.markStopAcknowledged(desktopRunActive: true)
        latency.finish()
        #expect(lines.count == 1)
        #expect(lines.first?.contains("stop_requested=10") == true)
        #expect(lines.first?.contains("stop_ack=10") == true)
        #expect(lines.first?.contains("stop_ms=0") == true)
    }

    @Test func theTestSeamsAreNotCompiledIntoRelease() throws {
        let latency = try sourceLines("Sources/Zeus/Voice/VoiceLatency.swift")
        for needle in ["var elapsedMsOverride", "var emitOverride", "if let elapsedMsOverride", "if let emitOverride"] {
            let index = try #require(latency.firstIndex { $0.contains(needle) }, "\(needle) is gone")
            #expect(Self.isInsideDebugBlock(latency, at: index), "\(needle) is not DEBUG-only")
        }
        let executor = try sourceLines("Sources/Zeus/DesktopCopilot/DesktopCopilotExecutor.swift")
        let hostDeclaration = try #require(executor.first { $0.contains("var host: any DesktopHost") })
        #expect(hostDeclaration.contains("private(set)"), "release code can swap the host")
        let installer = try #require(executor.firstIndex { $0.contains("func testingInstallHost") })
        #expect(Self.isInsideDebugBlock(executor, at: installer), "the host setter is not DEBUG-only")
        let agent = try sourceLines("Sources/Zeus/DesktopCopilot/DesktopCopilotAgent.swift")
        let override = try #require(agent.firstIndex { $0.contains("modelProviderOverride()") })
        #expect(Self.isInsideDebugBlock(agent, at: override), "the scripted model hook is compiled into release")
    }

    /// The suites that swap the shared agent, executor, review controller, overlay-marks controller and latency
    /// trace must run one at a time. Swift Testing runs separate top-level suites in parallel even when each is
    /// `.serialized`, so they all nest in `DesktopCopilotAppTests`, the one serialized parent. A file counts when
    /// it names one of the singletons, suite attribute or not.
    @Test func everySuiteThatSwapsTheDesktopSingletonsIsNestedInTheOneSerializedParent() throws {
        let directory = URL(fileURLWithPath: "\(#filePath)").deletingLastPathComponent()
        let singletons = ["DesktopCopilotAgent.shared", "DesktopCopilotExecutor.shared", "DesktopOverlayMarksController.shared", "DesktopActionReviewController.shared", "VoiceLatency.shared"]
        let parentFile = "DesktopCopilotAppTests.swift"
        let parent = try String(contentsOf: directory.appendingPathComponent(parentFile), encoding: .utf8)
        #expect(parent.contains("@Suite(\"Desktop Copilot native app integration\", .serialized)"), "the parent is not serialized")
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".swift") }
        var checked = 0
        for file in files where file != parentFile && file != "SyntheticDesktop.swift" {
            let text = try String(contentsOf: directory.appendingPathComponent(file), encoding: .utf8)
            guard singletons.contains(where: text.contains) else { continue }
            checked += 1
            #expect(text.contains("extension DesktopCopilotAppTests {"), "\(file) swaps the desktop singletons outside the Desktop Copilot suite")
        }
        #expect(checked >= 2, "the guard found no suite to check")
    }

    /// Every rig that installs a host for the executor must also decline a review nobody answers, or a test that
    /// reaches one raises a real card and reads the real pointer to place it.
    @Test func everyRigThatInstallsAHostDeclinesUnansweredReviews() throws {
        let directory = URL(fileURLWithPath: "\(#filePath)").deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix("AppTests.swift") }
        var checked = 0
        for file in files {
            let text = try String(contentsOf: directory.appendingPathComponent(file), encoding: .utf8)
            guard text.contains("testingInstallHost(") else { continue }
            checked += 1
            #expect(text.contains("testingDeclinesWithoutOverride = true") || text.contains("enterHermeticDesktop()"), "\(file) installs a host and never sets the decline flag")
        }
        #expect(checked >= 3)
    }

    @Test func aHermeticHostNeverGoesToTheRealScreen() async {
        let host = DesktopCopilotAppTests.hermeticHost()
        let capture = await host.captureDisplayFrame(containing: DesktopPoint(x: 10, y: 10))
        #expect(capture == nil, "a test host captured the developer's real screen")
        #expect(host.realCaptureCount == 0)
    }

    @Test func theGuardStateCanOnlyBeChangedByTheExecutorItself() throws {
        let executor = try sourceLines("Sources/Zeus/DesktopCopilot/DesktopCopilotExecutor.swift")
        let declaration = try #require(executor.first { $0.contains("var guardState = DesktopActionGuardState()") })
        #expect(declaration.contains("private(set)"))
    }

    @Test func hotPathWaitsGoThroughTheHostSoTheyAreCounted() throws {
        for path in ["Sources/Zeus/DesktopCopilot/DesktopCopilotAgent.swift", "Sources/Zeus/DesktopCopilot/DesktopCopilotExecutor+Capture.swift"] {
            let lines = try sourceLines(path)
            #expect(!lines.contains { $0.contains("Task.sleep") }, "\(path) sleeps on the real clock, invisible to the bench")
        }
    }

    private func sourceLines(_ relativePath: String, file: StaticString = #filePath) throws -> [String] {
        var url = URL(fileURLWithPath: "\(file)")
        while url.lastPathComponent != "Tests" { url.deleteLastPathComponent() }
        url.deleteLastPathComponent()
        return try String(contentsOf: url.appendingPathComponent(relativePath), encoding: .utf8).components(separatedBy: "\n")
    }

    /// True when `index` sits between a `#if DEBUG` line and its `#endif`.
    private static func isInsideDebugBlock(_ lines: [String], at index: Int) -> Bool {
        var depth = 0
        var debugDepths: [Int] = []
        for line in lines[...index] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if") {
                depth += 1
                if trimmed == "#if DEBUG" { debugDepths.append(depth) }
            } else if trimmed.hasPrefix("#endif") {
                if debugDepths.last == depth { debugDepths.removeLast() }
                depth -= 1
            }
        }
        return !debugDepths.isEmpty
    }

    @Test func target_stopMidRun_isAcknowledgedWithinTheBudgetAndNothingPostsAfterIt() async throws {
        let result = try await DesktopBench.run(.stopMidRun)
        let requested = try #require(result.stageMs["stop_requested"])
        let ack = try #require(result.stageMs["stop_ack"])
        #expect(requested <= ack, "stop_requested is marked at detection, before the kill flag is acknowledged")
        let ackMs = try #require(result.stopAckMs)
        #expect(Double(ackMs) <= DesktopLatencyBudget.stopAck.p50Ms)
        #expect(result.hidPosts == 1, "no event was posted after the kill flag")
    }

    @Test func baseline_logLinesCarryCountsAndMillisecondsOnly() async throws {
        let report = try await DesktopBench.runAll()
        for result in report.cases {
            #expect(!result.logLine.isEmpty, "\(result.name) wrote no line")
            #expect(!result.logLine.contains("Save"), "a control name reached the log")
            #expect(!result.logLine.contains("synthetic"), "transcript or note text reached the log")
        }
    }

    @Test func agentRunWithNoActiveTraceWritesExactlyOneDesktopLine() async throws {
        let lines = try await DesktopBench.withScopedDesk { _, lines in
            #expect(!VoiceLatency.shared.isActive, "the case needs a run with no voice turn behind it")
            _ = await DesktopCopilotAgent.shared.run("scroll down", fromVoice: false)
            #expect(!VoiceLatency.shared.isActive, "the run left its own trace open")
            return lines.value
        }
        #expect(lines.count == 1)
        let line = try #require(lines.first)
        #expect(line.contains("brain=-"), "a desktop-only turn names no voice brain")
        #expect(!line.contains("route_decided=-"))
        #expect(!line.contains("input_posted=-"))
    }

    // MARK: Targets. Expected to fail today. A lane that meets one removes its known-issue wrapper.

    /// Was met before re-review 5: a change is now confirmed by one more frame read after the quiet window
    /// (background video and a press flash that reverts must not read as "done"), so a reviewed click reads two.
    @Test func target_reviewedClick_oneActionPathFramePerStep() async throws {
        let result = try await DesktopBench.run(.reviewedClick)
        withKnownIssue("The recheck and the pixel compare that confirms the change are two reads inside the step") {
            #expect(result.actionPathFramesPerStep <= Double(DesktopLatencyBudget.capturesPerStep))
        }
    }

    /// R2, a SIMULATED budget and not a measurement. The 40 ms cold walk and the 1 ms warm read below are both
    /// `SyntheticDesktop.SimulatedDelays` constants charged to a fake clock, so this only checks that the bench
    /// charges the budget's levels. What is real is the walk count, asserted in `WorldFreshnessTests` and
    /// `WorldAppTests`: the warm turn runs no walk at all. A real latency needs a real-Mac run.
    @Test func simulatedBudget_axSnapshot_aWarmReadIsChargedTheCachedLevel() async throws {
        let cold = try await DesktopBench.run(.axPoint)
        let warm = try await DesktopBench.run(.axPointWarm)
        func axMs(_ result: DesktopBenchCaseResult) throws -> Double {
            let snapshot = try #require(result.stageMs["ax_snapshot"])
            let transcript = try #require(result.stageMs[VoiceStage.transcriptFinal.rawValue])
            return Double(snapshot - transcript)
        }
        #expect(try axMs(cold) >= DesktopLatencyBudget.axCold.p50Ms, "simulated: a cold walk is charged the SyntheticDesktop 40 ms")
        #expect(DesktopLatencyBudget.axCached.isMet(by: try axMs(warm)), "simulated: a warm read is charged the SyntheticDesktop \(DesktopLatencyBudget.axCached.p50Ms) ms")
    }

    /// Observation plus the recheck is still two reads for the step. R1 (the world model) takes the observation
    /// read away; until then the full per-step count stays above the budget.
    @Test func target_reviewedClick_oneCapturePerStep() async throws {
        let result = try await DesktopBench.run(.reviewedClick)
        withKnownIssue("Observation and the post-review recheck each read a frame: two per step until R1") {
            #expect(result.capturesPerStep <= Double(DesktopLatencyBudget.capturesPerStep))
        }
    }

    /// Input posted to verification done, on the simulated clock, against the pointer verify target.
    @Test func target_reviewedClick_verifiedWithin120ms() async throws {
        let result = try await DesktopBench.run(.reviewedClick)
        let verifyMs = try #require(result.verifyMs)
        #expect(verifyMs <= 400, "verify took \(verifyMs) ms (simulated): well past the quiet window plus one compare")
        // Confirm finding 2: a click's review restarts the stream, and the new session has not watched 150 ms yet at
        // the input, so the early settle exit does not apply and the full quiet window runs.
        withKnownIssue("a reviewed click gets no early settle exit: its restarted stream has watched under 150 ms") {
            #expect(DesktopLatencyBudget.verifyPointer.isMet(by: Double(verifyMs)), "verify took \(verifyMs) ms (simulated)")
        }
    }

    @Test func target_rawClick_isMeasuredOnAFrameLargerThanItsPatch() async throws {
        // Re-review 3: on a 160 x 90 frame the whole frame lay inside the 240 x 108 click patch, so the bench
        // measured the full quiet window and not the path a real screen takes.
        let desk = SyntheticDesktop()
        #expect(desk.frameWidth >= 640 && desk.frameHeight >= 360, "fixture is \(desk.frameWidth) x \(desk.frameHeight)")
        let result = try await DesktopBench.run(.rawClick)
        let verifyMs = try #require(result.verifyMs)
        #expect(verifyMs <= 400, "raw click verify took \(verifyMs) ms (simulated)")
        withKnownIssue("a reviewed click gets no early settle exit: its restarted stream has watched under 150 ms") {
            #expect(DesktopLatencyBudget.verifyPointer.isMet(by: Double(verifyMs)), "raw click verify took \(verifyMs) ms (simulated)")
        }
    }

    @Test func target_rawClickWithAHoverFade_isVerifiedWithinTheQuietWindow() async throws {
        let result = try await DesktopBench.run(.rawClickWithHover)
        let verifyMs = try #require(result.verifyMs)
        #expect(result.hidPosts >= 1)
        #expect(verifyMs <= 400, "raw click with a hover fade verify took \(verifyMs) ms (simulated)")
        withKnownIssue("a reviewed click gets no early settle exit: its restarted stream has watched under 150 ms") {
            #expect(DesktopLatencyBudget.verifyPointer.isMet(by: Double(verifyMs)), "raw click with a hover fade verify took \(verifyMs) ms (simulated)")
        }
    }

    @Test func target_reviewedClick_noJPEGDecodeOnTheActionPath() async throws {
        let result = try await DesktopBench.run(.reviewedClick)
        #expect(result.jpegDecodesPerStep <= Double(DesktopLatencyBudget.jpegDecodesPerStep))
    }

    @Test func target_reviewedClick_noFixedSleeps() async throws {
        let result = try await DesktopBench.run(.reviewedClick)
        #expect(result.fixedSleepMsPerStep <= Double(DesktopLatencyBudget.fixedSleepMsPerStep))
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

import Foundation
import Observation
import SwiftUI
import ZeusCore

/// Main-actor orchestrator for Zeus's native Visualize Studio.
///
/// Opens the floating Metal/SwiftUI stage immediately, resolves instant flagship parametric scenes
/// in < 15 ms, or races fast LLM providers via `FastRaceRun` streaming 1-pass NDJSON lines so 3D CAD
/// and 2D Tactile scenes materialize live in under one second while synchronizing narration with `Speaker`.
@MainActor
@Observable
final class VisualizePresenter {
    static let shared = VisualizePresenter()

    struct PresentationResult: Equatable, Sendable {
        let title: String
        let engine: VisualizeEngineKind
        let spoken: String
        let stepCount: Int
        let usedBuiltin: Bool
        let superseded: Bool

        init(
            title: String,
            engine: VisualizeEngineKind,
            spoken: String,
            stepCount: Int,
            usedBuiltin: Bool,
            superseded: Bool = false
        ) {
            self.title = title
            self.engine = engine
            self.spoken = spoken
            self.stepCount = stepCount
            self.usedBuiltin = usedBuiltin
            self.superseded = superseded
        }
    }

    struct FrameSample {
        let frame: VisualizeEvaluatedFrame
        let dt: Double
    }

    private(set) var director: VisualizeDirectorState
    private(set) var isVisible: Bool = false
    private(set) var isStreaming: Bool = false
    private(set) var statusText: String?
    private(set) var contextBadge: String?
    var selectedPartID: String?
    var showTuneDrawer: Bool = false
    var showRefineBar: Bool = false
    /// Brief settle counter (> 0 while a paused 3D camera tween / streaming pop-in settles), then 0% idle CPU.
    private(set) var isSettling: Bool = false
    /// Monotonically increases each time a fresh scene mounts so reused views snap camera & reset state.
    private(set) var sceneEpoch: Int = 0

    // MARK: Live Lessons

    enum LessonPhase: Equatable {
        case idle
        case running
        case paused
        case finished
    }

    /// Where the current scene is shown. `.hologram` only while a lesson is up in the hologram panel.
    private(set) var presentation: VisualizePresentation = .studio
    private(set) var lessonPhase: LessonPhase = .idle
    /// The beat the scene has been sought to; a part revealed later has no node yet. nil outside a lesson.
    private(set) var lessonRevealedThroughStep: Int?
    private(set) var lessonRevealStepByPart: [String: Int] = [:]
    /// Beats the plan has sought to, in order (evidence for tests and the preview report).
    private(set) var lessonSeekLog: [Int] = []
    /// Labels revealed so far in the current beat, on the speech clock.
    private(set) var lessonVisibleLabels: [VisualizeCalloutSpec] = []
    /// The line being spoken, so a muted Mac still reads the lesson.
    private(set) var lessonCaption: String = ""

    /// Tests inject Reduce Motion here instead of flipping the process-wide flag across awaits.
    @ObservationIgnored var reducedMotionOverride: Bool?
    private var reducedMotion: Bool { reducedMotionOverride ?? Motion.reduced }

    /// True when the voice paused the running lesson (talk key), so the end of that voice turn resumes it.
    @ObservationIgnored private var lessonResumesAfterVoice = false

    @ObservationIgnored private let panel = VisualizeStagePanel()
    @ObservationIgnored private let hologramPanel = VisualizeHologramPanel()
    @ObservationIgnored private var narrator: VisualizeLessonNarrator?
    @ObservationIgnored private var lessonStreamTask: Task<Void, Never>?
    @ObservationIgnored private var lessonClock: (any VisualizeLessonClock)?
    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private var activeRace: FastRaceRun?
    @ObservationIgnored private var reducedMotionStepTask: Task<Void, Never>?
    @ObservationIgnored private weak var activeSpeaker: (any LineSpeaking)?
    @ObservationIgnored private var speaksSteps: Bool = false
    @ObservationIgnored private var manualTakeover: Bool = false
    @ObservationIgnored private var spokenStepIndices: Set<Int> = []
    @ObservationIgnored private var lastCandidates: [(engine: BrainEngineID, id: String, provider: BrainProvider)] = []
    @ObservationIgnored private var lastContext: VisualizeContext?

    // Continuous 120Hz playback clock kept outside @Observable so display ticks do NOT trigger double SwiftUI passes.
    @ObservationIgnored private var lastTickDate: Date?
    @ObservationIgnored private var liveTotalElapsed: Double = 0
    @ObservationIgnored private var liveStepElapsed: Double = 0
    @ObservationIgnored private var liveStepHoldElapsed: Double = 0
    @ObservationIgnored private var settleRemaining: Double = 0

    init() {
        self.director = VisualizeDirectorState(
            scene: VisualizeBuiltinScenes.teslaRoadsterFlight(),
            reducedMotion: Motion.reduced
        )
        self.panel.onWindowClose = { [weak self] in
            self?.handlePanelClosedBySystem()
        }
        self.hologramPanel.onWindowClose = { [weak self] in
            self?.handlePanelClosedBySystem()
        }
        self.hologramPanel.onEscape = { [weak self] outcome in
            switch outcome {
            case .close: self?.close()
            case .pauseVoice: self?.pauseLesson()
            }
        }
    }

    var isHologramPanelVisible: Bool { hologramPanel.isVisible }
    var isStagePanelVisible: Bool { panel.isVisible }
    var isLessonActive: Bool { lessonPhase != .idle }
    /// True while a lesson is being narrated (running, not paused or finished). The wake-word hands-free
    /// rearm checks this so the microphone never opens mid-narration.
    var isLessonNarrating: Bool { lessonPhase == .running }
    var isHologramContentMounted: Bool { hologramPanel.hasContent }
    var isStageContentMounted: Bool { panel.hasContent }
    /// A lesson started from a link or the chat speaks nothing: it has no speaker.
    var activeSpeakerIsSilent: Bool { activeSpeaker == nil }

    /// The Settings toggle `visualize.lessonLabels` (default on); unset counts as on.
    var lessonLabelsEnabled: Bool {
        let raw = SettingsStore.shared.string("visualize.lessonLabels")
        return raw.isEmpty || raw == "true"
    }

    /// Whether part `id` is on stage right now under the lesson reveal gate.
    func isPartRevealed(_ id: String) -> Bool {
        guard let limit = lessonRevealedThroughStep else { return director.scene.parts.contains { $0.id == id } }
        guard director.scene.parts.contains(where: { $0.id == id }) else { return false }
        return (lessonRevealStepByPart[id] ?? 0) <= limit
    }

    var shouldTick: Bool {
        isVisible && !reducedMotion && (director.isPlaying || isStreaming || isSettling)
    }

    // MARK: - Live On-The-Spot Streaming Presentation

    /// The scene on show was drawn from a request that carried screen content.
    private var sceneFromScreen = false

    private func carriesScreen(_ context: VisualizeContext?) -> Bool {
        guard let context else { return false }
        return context.carriesScreenContent || (context.activeSceneSummary != nil && sceneFromScreen)
    }

    func presentLive(
        topic: String,
        overrideEngine: String? = nil,
        candidates: [(engine: BrainEngineID, id: String, provider: BrainProvider)],
        speaker: (any LineSpeaking)? = nil,
        speak: Bool = false,
        context: VisualizeContext? = nil,
        screenshots: [ScreenShot] = [],
        history: [Exchange] = []
    ) async -> PresentationResult {
        // Read before the running lesson is torn down: is this a follow-up to the scene on screen?
        let refinesScene = !history.isEmpty
            && VisualizeRouter.shouldRefineActiveScene(topic, hasActiveScene: isVisible)
        endLessonIfActive()
        generation &+= 1
        let gen = generation
        cancelActiveStream()
        cancelReducedMotionStepLoop()
        stopActiveNarrationIfNeeded()
        director.reducedMotion = reducedMotion
        activeSpeaker = speaker
        speaksSteps = speak
        manualTakeover = false
        spokenStepIndices.removeAll()
        selectedPartID = nil
        resetLiveClock(settleSeconds: 0.9)
        showTuneDrawer = false
        showRefineBar = false
        lastCandidates = candidates

        var effectiveScreenshots = screenshots
        var effectiveContext: VisualizeContext? = {
            if var provided = context {
                if !effectiveScreenshots.isEmpty {
                    provided.hasScreenshot = true
                    provided.screenReferenced = true
                }
                if provided.recentExchanges.isEmpty && !history.isEmpty {
                    provided.recentExchanges = history.suffix(3).map {
                        VisualizeContext.ExchangeSnippet(user: $0.user, assistant: $0.assistant)
                    }
                }
                return provided.isEmpty ? nil : provided
            }
            guard !effectiveScreenshots.isEmpty || !history.isEmpty else { return nil }
            return VisualizeContext(
                recentExchanges: history.suffix(3).map {
                    VisualizeContext.ExchangeSnippet(user: $0.user, assistant: $0.assistant)
                },
                hasScreenshot: !effectiveScreenshots.isEmpty,
                screenReferenced: !effectiveScreenshots.isEmpty
            )
        }()
        lastContext = effectiveContext

        let route = VisualizeRouter.route(topic, override: overrideEngine)
        let bypassBuiltin = (effectiveContext?.requiresAdaptedScene == true)
            || !effectiveScreenshots.isEmpty
            || refinesScene

        // 1. Instant flagship match (zero latency when prompt is a clean signature topic without custom context)
        if overrideEngine == nil, let builtin = VisualizeBuiltinScenes.matchBuiltin(for: topic, hasContext: bypassBuiltin) {
            isStreaming = false
            statusText = nil
            contextBadge = nil
            mountScene(builtin, resetState: true)
            speakStepIfAllowed(index: 0, generation: gen)
            startReducedMotionStepLoopIfNeeded(generation: gen)
            return PresentationResult(
                title: builtin.header.title,
                engine: builtin.header.engine,
                spoken: builtin.combinedNarration,
                stepCount: builtin.steps.count,
                usedBuiltin: true
            )
        }

        // 2. Open the stage IMMEDIATELY with a themed live-streaming shell (< 20 ms)
        let placeholderSubtitle = (effectiveContext?.requiresLiveContextGeneration == true)
            ? "Adapting \(route.engine.displayName.lowercased()) to your context..."
            : "Generating \(route.engine.displayName.lowercased())..."
        let placeholderHeader = VisualizeHeader(
            engine: route.engine,
            title: cleanTitle(topic),
            subtitle: placeholderSubtitle,
            theme: .light
        )
        let placeholder = VisualizeScene(header: placeholderHeader)
        isStreaming = true
        statusText = (effectiveContext?.hasScreenshot == true) ? "Reading screen & building model..." : "Streaming live geometry..."
        contextBadge = effectiveContext?.badgeLabel
        mountScene(placeholder, resetState: true)

        guard !candidates.isEmpty else {
            let fallback = VisualizeBuiltinScenes.fallbackScene(for: topic, route: route)
            isStreaming = false
            statusText = nil
            contextBadge = nil
            mountScene(fallback, resetState: true)
            speakStepIfAllowed(index: 0, generation: gen)
            startReducedMotionStepLoopIfNeeded(generation: gen)
            return PresentationResult(
                title: fallback.header.title,
                engine: fallback.header.engine,
                spoken: fallback.combinedNarration,
                stepCount: fallback.steps.count,
                usedBuiltin: true
            )
        }

        let ordered = BrainLatencyBook.shared.ordered(candidates, id: \.id)
        let fastSet = Set(FastTier.fastRace(order: ordered.map(\.engine), ollamaWarm: RouterSettings.shared.ollamaHTTPReachable))
        var raced = ordered.filter { fastSet.contains($0.engine) }
        if raced.isEmpty { raced = Array(ordered.prefix(2)) }
        if !effectiveScreenshots.isEmpty {
            let sightedInRaced = raced.filter { $0.provider.capabilities.contains(.images) }
            if !sightedInRaced.isEmpty {
                raced = sightedInRaced
            } else {
                let sightedInOrdered = ordered.filter { $0.provider.capabilities.contains(.images) }
                if !sightedInOrdered.isEmpty {
                    raced = Array(sightedInOrdered.prefix(2))
                } else {
                    effectiveScreenshots = []
                    effectiveContext?.hasScreenshot = false
                    if effectiveContext?.isEmpty == true { effectiveContext = nil }
                    lastContext = effectiveContext
                    contextBadge = effectiveContext?.badgeLabel
                }
            }
        }

        let turnID = UUID()
        let request = BrainRequest(
            turn: turnID,
            transcript: VisualizePrompt.userPrompt(topic: topic, route: route, context: effectiveContext),
            screenshots: effectiveScreenshots,
            axSummary: nil,
            activeTab: nil,
            history: Array(history.suffix(4)),
            systemPrompt: VisualizePrompt.systemPrompt(for: route),
            deep: false,
            firstTextBudget: effectiveScreenshots.isEmpty ? nil : 25,
            carriesDrawImage: !effectiveScreenshots.isEmpty,
            screenReason: nil,
            maxTokens: 4096,
            // A refinement of a scene drawn from the screen carries it on in the scene summary.
            carriesScreenContent: carriesScreen(effectiveContext)
        )
        sceneFromScreen = request.carriesScreenContent

        var parser = VisualizeStreamParser()
        var receivedFirstFrame = false

        let race = FastRaceRun(
            tiers: raced.map { FastRaceRun.Tier(id: $0.id, provider: $0.provider) },
            request: request,
            deepTier: nil,
            deepReason: nil,
            callbacks: FastRaceRun.Callbacks(
                filler: { [weak self] in
                    guard let self, self.generation == gen else { return }
                    self.statusText = "Building interactive model..."
                },
                tierFailed: { id, text in
                    BrainLatencyBook.shared.recordFailure(id)
                    VoiceLog.logContent("route", text, prefix: "visualize \(id) failed: ")
                },
                firstText: { [weak self] id, ms in
                    VoiceLog.log("brain", "route=visualize engine=\(id) first_token_ms=\(ms)")
                    BrainLatencyBook.shared.record(id, firstTokenMs: Double(ms))
                    guard let self, self.generation == gen else { return }
                    self.statusText = "Assembling live parts..."
                },
                deliverDeep: { _ in }
            )
        )
        activeRace = race

        do {
            try await race.run { [weak self] delta in
                guard let self, self.generation == gen else { return }
                let events = parser.feed(delta)
                for ev in events {
                    self.applyStreamedEvent(ev, generation: gen, receivedFirstFrame: &receivedFirstFrame)
                }
            }
        } catch {
            guard generation == gen else {
                return PresentationResult(
                    title: director.scene.header.title,
                    engine: director.scene.header.engine,
                    spoken: "",
                    stepCount: director.scene.steps.count,
                    usedBuiltin: false,
                    superseded: true
                )
            }
            if Task.isCancelled {
                isStreaming = false
                statusText = nil
                return PresentationResult(
                    title: director.scene.header.title,
                    engine: director.scene.header.engine,
                    spoken: "",
                    stepCount: director.scene.steps.count,
                    usedBuiltin: false,
                    superseded: true
                )
            }
            VoiceLog.logContent("route", error.localizedDescription, prefix: "visualize stream error: ")
        }

        if activeRace === race { activeRace = nil }
        guard generation == gen else {
            return PresentationResult(
                title: director.scene.header.title,
                engine: director.scene.header.engine,
                spoken: "",
                stepCount: director.scene.steps.count,
                usedBuiltin: false,
                superseded: true
            )
        }

        // Flush any trailing NDJSON line that did not end with a newline before finishing.
        for ev in parser.flushPending() {
            applyStreamedEvent(ev, generation: gen, receivedFirstFrame: &receivedFirstFrame)
        }

        isStreaming = false
        statusText = nil

        if let assembled = parser.finish(), assembled.isRenderable {
            if !director.scene.isRenderable {
                mountScene(assembled, resetState: true)
            }
            if spokenStepIndices.isEmpty {
                speakStepIfAllowed(index: 0, generation: gen)
            }
            startReducedMotionStepLoopIfNeeded(generation: gen)
            let combined = director.scene.combinedNarration.trimmingCharacters(in: .whitespacesAndNewlines)
            let sub = director.scene.header.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let titleFallback = director.scene.header.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let spoken = !combined.isEmpty ? combined : (!sub.isEmpty ? sub : titleFallback)
            return PresentationResult(
                title: director.scene.header.title,
                engine: director.scene.header.engine,
                spoken: spoken,
                stepCount: director.scene.steps.count,
                usedBuiltin: false
            )
        }

        // Graceful deterministic fallback if model emitted invalid JSON or timed out before any part arrived.
        let fallback = VisualizeBuiltinScenes.fallbackScene(for: topic, route: route)
        contextBadge = nil
        mountScene(fallback, resetState: true)
        speakStepIfAllowed(index: 0, generation: gen)
        startReducedMotionStepLoopIfNeeded(generation: gen)
        return PresentationResult(
            title: fallback.header.title,
            engine: fallback.header.engine,
            spoken: fallback.combinedNarration,
            stepCount: fallback.steps.count,
            usedBuiltin: true
        )
    }

    /// Refines the currently displayed visualization in-place using its live scene summary and preserved context.
    @discardableResult
    func refine(prompt: String) async -> PresentationResult? {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let summary = director.scene.contextSummary(stepIndex: director.stepIndex)
        let engineOverride = VisualizeRouter.refinementEngineOverride(
            for: trimmed,
            activeEngine: director.scene.header.engine
        )
        let refinedContext = VisualizeContext(
            appName: lastContext?.appName,
            windowContext: lastContext?.windowContext,
            activeTabTitle: lastContext?.activeTabTitle,
            activeTabURL: lastContext?.activeTabURL,
            activeTabSelection: lastContext?.activeTabSelection,
            activeTabExcerpt: lastContext?.activeTabExcerpt,
            recentExchanges: lastContext?.recentExchanges ?? [],
            activeSceneSummary: summary,
            hasScreenshot: false,
            screenReferenced: false
        )
        let candidatesToUse: [(engine: BrainEngineID, id: String, provider: BrainProvider)]
        if !lastCandidates.isEmpty {
            candidatesToUse = lastCandidates
        } else {
            candidatesToUse = RouterSettings.shared.brainEngineCandidates(
                task: RouterTask.classify(trimmed),
                hasAnthropicKey: AnthropicAPIProvider.hasKey,
                claude: nil,
                preferAppClaude: true
            )
        }
        return await presentLive(
            topic: trimmed,
            overrideEngine: engineOverride,
            candidates: candidatesToUse,
            speaker: activeSpeaker,
            speak: speaksSteps,
            context: refinedContext
        )
    }

    /// Presents a prebuilt `VisualizeScene` immediately (used by tests, quick launches, and showcase controls).
    func presentScene(_ scene: VisualizeScene, speaker: (any LineSpeaking)? = nil, speak: Bool = false) {
        endLessonIfActive()
        generation &+= 1
        let gen = generation
        cancelActiveStream()
        cancelReducedMotionStepLoop()
        stopActiveNarrationIfNeeded()
        isStreaming = false
        statusText = nil
        contextBadge = nil
        selectedPartID = nil
        showTuneDrawer = false
        showRefineBar = false
        lastContext = nil
        activeSpeaker = speaker
        speaksSteps = speak
        manualTakeover = false
        spokenStepIndices.removeAll()
        mountScene(scene, resetState: true)
        speakStepIfAllowed(index: 0, generation: gen)
        startReducedMotionStepLoopIfNeeded(generation: gen)
    }

    func focusStageForInput() {
        panel.focusForInput()
    }

    func selectPart(_ id: String?) {
        guard let id, !id.isEmpty else {
            selectedPartID = nil
            return
        }
        selectedPartID = (selectedPartID == id) ? nil : id
        if selectedPartID != nil {
            markManualTakeover()
        }
    }

    // MARK: - Single-Pass Display Sampling & Post-Render Tick Commit

    /// Pure read used inside `VisualizeStageView.body` (zero @Observable mutation!).
    func sampleFrame(at now: Date) -> FrameSample {
        let reduced = reducedMotion
        let rawDT: Double = {
            guard !reduced, let prev = lastTickDate else { return 0 }
            return min(0.1, max(0, now.timeIntervalSince(prev)))
        }()
        let playDT = director.isPlaying ? rawDT : 0
        let evalTime = reduced ? 0.0 : (liveTotalElapsed + playDT)
        let evalStep = reduced ? 0.0 : (liveStepElapsed + playDT)
        let frame = director.evaluate(at: evalTime, stepElapsed: evalStep)
        // Pass rawDT while settling (for smooth camera tween / pop-in), otherwise playDT (0 when paused).
        let viewDT = (director.isPlaying || isSettling || isStreaming) ? rawDT : 0
        return FrameSample(frame: frame, dt: viewDT)
    }

    /// Advances continuous timers in `@ObservationIgnored` storage and mutates `@Observable` `director`
    /// ONLY when a discrete step transition or settle completion occurs (eliminating double renders).
    func commitTick(at now: Date) {
        let reduced = reducedMotion
        if director.reducedMotion != reduced {
            director.reducedMotion = reduced
        }
        let dt: Double = {
            guard !reduced, let prev = lastTickDate else { return 0 }
            return min(0.1, max(0, now.timeIntervalSince(prev)))
        }()
        lastTickDate = now
        guard dt > 0 else { return }

        if settleRemaining > 0 {
            settleRemaining = max(0, settleRemaining - dt)
            if settleRemaining == 0 && isSettling {
                isSettling = false
            }
        }

        guard director.isPlaying else { return }
        liveTotalElapsed += dt
        liveStepElapsed += dt

        // A lesson is driven only by its plan: the timer step advance below is for Studio.
        guard !isLessonActive else { return }
        guard let step = director.currentStep else { return }
        let waitingForSpeech = speaksSteps && !manualTakeover && (activeSpeaker?.isSpeaking == true)
        if waitingForSpeech && liveStepElapsed >= step.duration {
            liveStepHoldElapsed += dt
        } else {
            liveStepHoldElapsed = 0
        }
        let allowStepAdvance = !waitingForSpeech || liveStepHoldElapsed >= 16.0

        guard allowStepAdvance, liveStepElapsed >= step.duration else { return }

        if director.scene.steps.count <= 1 {
            liveStepElapsed = 0
            liveStepHoldElapsed = 0
            return
        }

        let outcome = director.commitStepAdvance(advanceCameraOnStep: !manualTakeover)
        liveStepElapsed = 0
        liveStepHoldElapsed = 0
        switch outcome {
        case .stepped(let nextIndex):
            triggerSettle(seconds: 0.85)
            speakStepIfAllowed(index: nextIndex, generation: generation)
        case .wrappedToStart:
            // First full narrated pass is complete: keep silent animation looping without repeating speech forever.
            speaksSteps = false
            triggerSettle(seconds: 0.85)
        case .none:
            break
        }
    }

    // MARK: - User Transport & Controls

    func togglePlay() {
        if isLessonActive {
            if lessonPhase == .paused { resumeLesson() } else { pauseLesson() }
            return
        }
        director.isPlaying.toggle()
        lastTickDate = nil
        if !director.isPlaying {
            cancelReducedMotionStepLoop()
            markManualTakeover()
        } else {
            startReducedMotionStepLoopIfNeeded(generation: generation)
        }
    }

    func selectStep(_ index: Int) {
        if isLessonActive { selectLessonBeat(index); return }
        cancelReducedMotionStepLoop()
        markManualTakeover()
        liveStepElapsed = 0
        liveStepHoldElapsed = 0
        director.selectStep(index, byUser: true)
        triggerSettle(seconds: 0.85)
    }

    func nextStep() {
        if isLessonActive { selectLessonBeat(director.stepIndex + 1); return }
        cancelReducedMotionStepLoop()
        markManualTakeover()
        liveStepElapsed = 0
        liveStepHoldElapsed = 0
        director.nextStep(byUser: true)
        triggerSettle(seconds: 0.85)
    }

    func previousStep() {
        if isLessonActive { selectLessonBeat(director.stepIndex - 1); return }
        cancelReducedMotionStepLoop()
        markManualTakeover()
        liveStepElapsed = 0
        liveStepHoldElapsed = 0
        director.previousStep(byUser: true)
        triggerSettle(seconds: 0.85)
    }

    func selectVariant(_ id: String) {
        markManualTakeover()
        director.selectVariant(id, byUser: true)
        triggerSettle(seconds: 0.45)
    }

    func setControl(_ id: String, value: Double) {
        markManualTakeover()
        director.setControl(id, value: value, byUser: true)
    }

    func toggleLabels() {
        director.showLabels.toggle()
    }

    func toggleTheme() {
        director.toggleTheme()
    }

    func resetView() {
        director.resetView()
        triggerSettle(seconds: 0.85)
    }

    func handleUserStageInteraction() {
        markManualTakeover()
    }

    // MARK: - Lifecycle & Privacy Policy

    func applyScreenSharePolicy(visibleInShare: Bool) {
        panel.applyScreenSharePolicy(visibleInShare: visibleInShare)
        hologramPanel.applyScreenSharePolicy(visibleInShare: visibleInShare)
    }

    func stop(hide: Bool = false) {
        endLessonIfActive()
        generation &+= 1
        cancelActiveStream()
        cancelReducedMotionStepLoop()
        stopActiveNarrationIfNeeded()
        isStreaming = false
        statusText = nil
        director.isPlaying = false
        speaksSteps = false
        manualTakeover = true
        lastTickDate = nil
        settleRemaining = 0
        isSettling = false
        if hide {
            isVisible = false
            panel.hide()
            hologramPanel.hide()
        }
    }

    func close() {
        stop(hide: false)
        activeSpeaker = nil
        selectedPartID = nil
        showTuneDrawer = false
        showRefineBar = false
        contextBadge = nil
        lastContext = nil
        isVisible = false
        panel.close()
        hologramPanel.close()
    }

    // MARK: - Internals

    private func handlePanelClosedBySystem() {
        stop(hide: false)
        activeSpeaker = nil
        selectedPartID = nil
        showTuneDrawer = false
        showRefineBar = false
        contextBadge = nil
        lastContext = nil
        isVisible = false
    }

    private func applyStreamedEvent(_ ev: VisualizeStreamEvent, generation gen: UInt64, receivedFirstFrame: inout Bool) {
        director.apply(event: ev)
        triggerSettle(seconds: 0.85)
        if !receivedFirstFrame && director.scene.isRenderable {
            receivedFirstFrame = true
            statusText = nil
        }
        if case .step = ev, director.scene.steps.count == 1 {
            speakStepIfAllowed(index: 0, generation: gen)
        }
    }

    private func mountScene(_ scene: VisualizeScene, resetState: Bool) {
        WhiteboardExplainPresenter.shared.stop(hideIfEmpty: true)
        if resetState {
            director = VisualizeDirectorState(scene: scene, reducedMotion: reducedMotion)
            selectedPartID = nil
            sceneEpoch &+= 1
            resetLiveClock(settleSeconds: 0.9)
        }
        isVisible = true
        showCurrentPanel()
    }

    /// The hologram panel for a lesson presented as a hologram, the regular stage otherwise.
    private func showCurrentPanel() {
        if presentation == .hologram {
            panel.hide(releasingContent: true)
            hologramPanel.show {
                VisualizeHologramStageView(presenter: self, hologramPanel: hologramPanel)
            }
        } else {
            hologramPanel.hide(releasingContent: true)
            panel.show {
                VisualizeStageView(presenter: self)
            }
        }
    }

    /// Under Reduce Motion (`shouldTick == false`), continuous 120 Hz ticks are disabled, so steps
    /// still advance cleanly on a calm discrete timer synchronized with spoken narration.
    private func startReducedMotionStepLoopIfNeeded(generation gen: UInt64) {
        cancelReducedMotionStepLoop()
        guard reducedMotion, isVisible, director.isPlaying, director.scene.steps.count > 1 else { return }
        reducedMotionStepTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.generation == gen,
                  reducedMotion, self.isVisible, self.director.isPlaying {
                guard let step = self.director.currentStep else { break }
                let waitSeconds = max(2.5, step.duration)
                try? await Task.sleep(for: .seconds(waitSeconds))
                guard !Task.isCancelled, self.generation == gen, self.isVisible, self.director.isPlaying else { break }
                var held = 0.0
                while self.speaksSteps && !self.manualTakeover && (self.activeSpeaker?.isSpeaking == true) && held < 16.0 {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled, self.generation == gen, self.isVisible, self.director.isPlaying else { return }
                    held += 0.25
                }
                let outcome = self.director.commitStepAdvance(advanceCameraOnStep: !self.manualTakeover)
                switch outcome {
                case .stepped(let nextIndex):
                    self.speakStepIfAllowed(index: nextIndex, generation: gen)
                case .wrappedToStart:
                    self.speaksSteps = false
                    return
                case .none:
                    return
                }
            }
        }
    }

    private func cancelReducedMotionStepLoop() {
        reducedMotionStepTask?.cancel()
        reducedMotionStepTask = nil
    }

    private func resetLiveClock(settleSeconds: Double) {
        lastTickDate = nil
        liveTotalElapsed = 0
        liveStepElapsed = 0
        liveStepHoldElapsed = 0
        triggerSettle(seconds: settleSeconds)
    }

    private func triggerSettle(seconds: Double) {
        guard !reducedMotion else {
            settleRemaining = 0
            isSettling = false
            return
        }
        settleRemaining = max(settleRemaining, seconds)
        if !isSettling { isSettling = true }
    }

    private func markManualTakeover() {
        guard !manualTakeover else { return }
        manualTakeover = true
        stopActiveNarrationIfNeeded()
    }

    private func stopActiveNarrationIfNeeded() {
        guard speaksSteps else { return }
        activeSpeaker?.bargeInFromUser()
    }

    private func speakStepIfAllowed(index: Int, generation gen: UInt64) {
        guard speaksSteps, !manualTakeover, generation == gen,
              !spokenStepIndices.contains(index),
              director.scene.steps.indices.contains(index) else { return }
        let narration = director.scene.steps[index].narration.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !narration.isEmpty else { return }
        spokenStepIndices.insert(index)
        activeSpeaker?.speak(narration, onStart: nil)
    }

    private func cancelActiveStream() {
        activeRace?.cancel()
        activeRace = nil
    }

    private func cleanTitle(_ prompt: String) -> String {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Interactive Visualization" }
        let clipped = trimmed.count > 44 ? String(trimmed.prefix(44)).trimmingCharacters(in: .whitespacesAndNewlines) : trimmed
        return clipped.prefix(1).uppercased() + clipped.dropFirst()
    }
}

// MARK: - Live Lessons

/// Stands in for the voice when a lesson has no speaker: each line "plays" for the time it would take
/// to say it, so beats stay up long enough to read in the hologram caption.
@MainActor
private final class SilentLessonSpeaker: LineSpeaking {
    private let clock: any VisualizeLessonClock
    private var speechGeneration = 0
    private(set) var isSpeaking = false
    var engineDescription: String { "silent" }

    init(clock: any VisualizeLessonClock) { self.clock = clock }

    func speak(_ text: String, onStart: (@MainActor () -> Void)?) {
        speechGeneration += 1
        let generation = speechGeneration
        isSpeaking = true
        onStart?()
        let duration = VisualizeLessonTiming.mutedSpeechDuration(forText: text)
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.clock.sleep(for: duration)
            if self.speechGeneration == generation { self.isSpeaking = false }
        }
    }

    func stop() {
        speechGeneration += 1
        isSpeaking = false
    }
}

extension VisualizePresenter {
    /// Plays a built-in lesson (`bicycle`, `jetengine`) through the real parser, plan, narrator and
    /// stage with no model and no network. Returns false for an unknown slug.
    @discardableResult
    func presentSample(
        slug: String,
        speaker: (any LineSpeaking)?,
        clock: (any VisualizeLessonClock)? = nil,
        presentation preferred: VisualizePresentation? = nil
    ) -> Bool {
        guard let sample = VisualizeLessonSamples.sample(forSlug: slug) else { return false }
        let lessonClock = clock ?? SystemLessonClock()
        let gen = beginLesson(topic: sample.topic, title: sample.title, presentation: preferred ?? .hologram, speaker: speaker, clock: lessonClock)
        let stream = VisualizeFixtureStream(sample: sample)
        lessonStreamTask = Task { @MainActor [weak self] in
            var parser = VisualizeStreamParser()
            for chunk in stream.chunks {
                await lessonClock.sleep(for: chunk.delaySeconds)
                guard !Task.isCancelled, let self, self.generation == gen else { return }
                let events = parser.feed(chunk.text)
                self.applyLessonEvents(events, revealStepByPart: parser.revealStepByPart)
            }
            guard !Task.isCancelled, let self, self.generation == gen else { return }
            let trailing = parser.flushPending()
            self.applyLessonEvents(trailing, revealStepByPart: parser.revealStepByPart)
            self.narrator?.endBeatStream()
        }
        return true
    }

    /// Streams a lesson from the model into the hologram (or Studio) stage while it is spoken.
    func presentLesson(
        topic: String,
        candidates: [(engine: BrainEngineID, id: String, provider: BrainProvider)],
        speaker: (any LineSpeaking)? = nil,
        context: VisualizeContext? = nil,
        history: [Exchange] = []
    ) async -> PresentationResult {
        let preferredSetting = VisualizePresentation.parse(SettingsStore.shared.string("visualize.presentation"))
        let chosenPresentation = VisualizeRouter.lessonPresentation(for: topic, preferred: preferredSetting)
        // A flagship topic with an instant built-in scene needs no model: it is narrated beat by beat at once.
        let bypassesBuiltin = (context?.requiresAdaptedScene == true)
            || (!history.isEmpty && VisualizeRouter.shouldRefineActiveScene(topic, hasActiveScene: isVisible))
        if let builtin = VisualizeBuiltinScenes.matchBuiltin(for: topic, hasContext: bypassesBuiltin) {
            // The hologram draws 3D parts only; a flat built-in keeps its Studio window.
            guard builtin.header.engine == .engineA else {
                return await presentLive(
                    topic: topic, candidates: candidates, speaker: speaker, speak: speaker != nil,
                    context: context, history: history
                )
            }
            return presentBuiltinLesson(builtin, topic: topic, presentation: chosenPresentation, speaker: speaker)
        }
        let route = VisualizeRouter.route(topic)
        guard !candidates.isEmpty else {
            let fallback = VisualizeBuiltinScenes.fallbackScene(for: topic, route: route)
            presentScene(fallback, speaker: speaker, speak: speaker != nil)
            return PresentationResult(
                title: fallback.header.title, engine: fallback.header.engine,
                spoken: fallback.combinedNarration, stepCount: fallback.steps.count, usedBuiltin: true
            )
        }
        let gen = beginLesson(topic: topic, title: nil, presentation: chosenPresentation, speaker: speaker, clock: SystemLessonClock())

        let ordered = BrainLatencyBook.shared.ordered(candidates, id: \.id)
        let fastSet = Set(FastTier.fastRace(order: ordered.map(\.engine), ollamaWarm: RouterSettings.shared.ollamaHTTPReachable))
        var raced = ordered.filter { fastSet.contains($0.engine) }
        if raced.isEmpty { raced = Array(ordered.prefix(2)) }
        let request = BrainRequest(
            turn: UUID(),
            transcript: VisualizePrompt.userPrompt(topic: topic, route: route, context: context),
            screenshots: [],
            axSummary: nil,
            activeTab: nil,
            history: Array(history.suffix(4)),
            systemPrompt: VisualizePrompt.systemPrompt(for: route, mode: .lesson),
            deep: false,
            firstTextBudget: nil,
            carriesDrawImage: false,
            screenReason: nil,
            maxTokens: 6000,
            carriesScreenContent: carriesScreen(context)
        )
        sceneFromScreen = request.carriesScreenContent
        let race = FastRaceRun(
            tiers: raced.map { FastRaceRun.Tier(id: $0.id, provider: $0.provider) },
            request: request,
            deepTier: nil,
            deepReason: nil,
            callbacks: FastRaceRun.Callbacks(
                filler: { [weak self] in
                    guard let self, self.generation == gen else { return }
                    self.statusText = "Building the lesson..."
                },
                tierFailed: { id, text in
                    BrainLatencyBook.shared.recordFailure(id)
                    VoiceLog.logContent("route", text, prefix: "visualize lesson \(id) failed: ")
                },
                firstText: { id, ms in
                    VoiceLog.log("brain", "route=visualize-lesson engine=\(id) first_token_ms=\(ms)")
                    BrainLatencyBook.shared.record(id, firstTokenMs: Double(ms))
                },
                deliverDeep: { _ in }
            )
        )
        activeRace = race
        isStreaming = true
        // The stream runs in a presenter-owned task, so cancelling the voice turn that started the lesson
        // (the talk key) does not cancel it. Only ending the lesson does (`endLessonIfActive`).
        let streamTask = Task { @MainActor [weak self] in
            var parser = VisualizeStreamParser()
            do {
                try await race.run { delta in
                    guard let self, self.generation == gen else { return }
                    let events = parser.feed(delta)
                    self.applyLessonEvents(events, revealStepByPart: parser.revealStepByPart)
                }
            } catch {
                VoiceLog.logContent("route", error.localizedDescription, prefix: "visualize lesson stream error: ")
            }
            guard let self, self.generation == gen else { return }
            let trailing = parser.flushPending()
            self.applyLessonEvents(trailing, revealStepByPart: parser.revealStepByPart)
        }
        lessonStreamTask = streamTask
        await streamTask.value
        if activeRace === race { activeRace = nil }
        guard generation == gen else {
            return PresentationResult(
                title: director.scene.header.title, engine: .engineA, spoken: "",
                stepCount: director.scene.steps.count, usedBuiltin: false, superseded: true
            )
        }
        isStreaming = false
        statusText = nil
        narrator?.endBeatStream()

        if director.scene.isRenderable {
            return PresentationResult(
                title: director.scene.header.title, engine: director.scene.header.engine,
                spoken: director.scene.combinedNarration, stepCount: director.scene.steps.count, usedBuiltin: false
            )
        }
        // The model produced nothing drawable: fall back to the deterministic scene in Studio.
        let fallback = VisualizeBuiltinScenes.fallbackScene(for: topic, route: route)
        presentScene(fallback, speaker: speaker, speak: speaker != nil)
        return PresentationResult(
            title: fallback.header.title, engine: fallback.header.engine,
            spoken: fallback.combinedNarration, stepCount: fallback.steps.count, usedBuiltin: true
        )
    }

    private func presentBuiltinLesson(
        _ builtin: VisualizeScene,
        topic: String,
        presentation chosen: VisualizePresentation,
        speaker: (any LineSpeaking)?
    ) -> PresentationResult {
        _ = beginLesson(topic: topic, title: builtin.header.title, presentation: chosen,
                        speaker: speaker, clock: SystemLessonClock())
        var scene = builtin
        scene.header.mode = .lesson
        scene.header.presentation = chosen
        mountScene(scene, resetState: true)
        narrator?.appendBeats(scene.steps.map {
            VisualizeLessonNarrator.Beat(narration: $0.narration, labels: $0.callouts)
        })
        narrator?.endBeatStream()
        return PresentationResult(
            title: scene.header.title, engine: scene.header.engine,
            spoken: scene.combinedNarration, stepCount: scene.steps.count, usedBuiltin: true
        )
    }

    /// `zeus://lesson?topic=`: a lesson with its own path. No screenshot, no tab, no context, no history,
    /// no speaker, no microphone. It never goes through chat, which can capture the screen for a topic
    /// that sounds like a screen question.
    func presentLessonFromLink(
        topic: String,
        candidates: [(engine: BrainEngineID, id: String, provider: BrainProvider)]
    ) async -> PresentationResult {
        await presentLesson(topic: topic, candidates: candidates, speaker: nil, context: nil, history: [])
    }

    /// Hands the running lesson between the hologram panel and the Studio stage. The lesson keeps
    /// playing; the other surface starts from the same scene, reveal state and voice.
    func switchPresentation(to newPresentation: VisualizePresentation) {
        guard isLessonActive, presentation != newPresentation else { return }
        presentation = newPresentation
        showCurrentPanel()
    }

    func pauseLesson() {
        lessonResumesAfterVoice = false
        guard lessonPhase == .running || lessonPhase == .finished else { return }
        narrator?.pause()
        if lessonPhase == .running { lessonPhase = .paused }
    }

    func resumeLesson() {
        guard isLessonActive else { return }
        lessonResumesAfterVoice = false
        narrator?.resume()
        director.isPlaying = true
        if lessonPhase == .paused { lessonPhase = .running }
    }

    /// The talk key (or a wake phrase) pauses a running lesson so the person can ask a question. The end of
    /// that voice turn resumes it; a pause the person chose themselves stays paused.
    func pauseLessonForVoice() {
        guard lessonPhase == .running else { return }
        pauseLesson()
        lessonResumesAfterVoice = true
    }

    /// Called when a voice turn ends (answered, nothing heard, or cancelled).
    func voiceTurnEnded() {
        guard lessonResumesAfterVoice else { return }
        lessonResumesAfterVoice = false
        if lessonPhase == .paused { resumeLesson() }
    }

    /// The chrome's play/pause control.
    func toggleLessonPause() {
        switch lessonPhase {
        case .running:
            lessonResumesAfterVoice = false
            pauseLesson()
        case .paused:
            resumeLesson()
        case .idle, .finished:
            break
        }
    }

    func selectLessonBeat(_ beat: Int) {
        guard isLessonActive, director.scene.steps.indices.contains(beat) else { return }
        narrator?.selectBeat(beat)
    }

    // MARK: Internals

    /// Mounts an empty lesson stage at once and starts the plan: intro line first, beats as they stream.
    private func beginLesson(
        topic: String,
        title: String?,
        presentation chosen: VisualizePresentation,
        speaker: (any LineSpeaking)?,
        clock: any VisualizeLessonClock
    ) -> UInt64 {
        endLessonIfActive()
        generation &+= 1
        let gen = generation
        cancelActiveStream()
        cancelReducedMotionStepLoop()
        stopActiveNarrationIfNeeded()
        isStreaming = false
        statusText = nil
        contextBadge = nil
        showTuneDrawer = false
        showRefineBar = false
        lastContext = nil
        speaksSteps = false
        manualTakeover = false
        spokenStepIndices.removeAll()
        activeSpeaker = speaker

        presentation = chosen
        lessonPhase = .running
        lessonClock = clock
        lessonSeekLog = []
        lessonRevealedThroughStep = -1
        lessonRevealStepByPart = [:]
        lessonVisibleLabels = []

        let introText = VisualizeLessonPlan.introSentence(forTopic: topic)
        lessonCaption = introText ?? ""
        let placeholderHeader = VisualizeHeader(
            engine: .engineA,
            title: title ?? cleanTitle(topic),
            subtitle: "",
            theme: .light,
            mode: .lesson,
            presentation: chosen
        )
        mountScene(VisualizeScene(header: placeholderHeader), resetState: true)

        let voice: any LineSpeaking = speaker ?? SilentLessonSpeaker(clock: clock)
        let lessonNarrator = VisualizeLessonNarrator(
            speaker: voice,
            clock: clock,
            hooks: VisualizeLessonNarrator.Hooks(
                seekBeat: { [weak self] beat in self?.lessonSeek(beat) },
                revealLabel: { [weak self] _, label in self?.lessonVisibleLabels.append(label) },
                clearLabels: { [weak self] in self?.lessonVisibleLabels = [] },
                pauseStage: { [weak self] in self?.director.isPlaying = false },
                finished: { [weak self] in self?.lessonFinished() }
            )
        )
        narrator = lessonNarrator
        lessonNarrator.start(introText: introText)
        lessonNarrator.stageReady()
        return gen
    }

    private func applyLessonEvents(_ events: [VisualizeStreamEvent], revealStepByPart: [String: Int]) {
        guard !events.isEmpty else { return }
        var newBeats: [VisualizeLessonNarrator.Beat] = []
        for event in events {
            director.apply(event: event)
            if case .step(let step) = event {
                newBeats.append(VisualizeLessonNarrator.Beat(narration: step.narration, labels: step.callouts))
            }
        }
        lessonRevealStepByPart = revealStepByPart
        triggerSettle(seconds: 0.85)
        if director.scene.isRenderable { statusText = nil }
        narrator?.appendBeats(newBeats)
    }

    /// The plan sought to `beat`: reveal its parts, move the camera, and show its line as the caption.
    private func lessonSeek(_ beat: Int) {
        lessonSeekLog.append(beat)
        lessonRevealedThroughStep = beat
        lessonVisibleLabels = []
        director.isPlaying = true
        director.selectStep(beat, byUser: false)
        liveStepElapsed = 0
        liveStepHoldElapsed = 0
        if director.scene.steps.indices.contains(beat) {
            lessonCaption = director.scene.steps[beat].narration
        }
        triggerSettle(seconds: 0.85)
    }

    private func lessonFinished() {
        lessonPhase = .finished
        lessonCaption = ""
        // After one narrated pass the motion loops silently.
        director.isPlaying = true
    }

    /// Leaves lesson mode: stops the stream, the plan and the voice, and returns to Studio defaults.
    func endLessonIfActive() {
        lessonStreamTask?.cancel()
        lessonStreamTask = nil
        narrator?.close()
        narrator = nil
        lessonClock = nil
        guard lessonPhase != .idle || presentation != .studio else { return }
        // A lesson that ends without closing leaves nothing half-built on the desktop: hide the hologram.
        if presentation == .hologram {
            hologramPanel.hide(releasingContent: true)
            isVisible = false
        }
        lessonResumesAfterVoice = false
        lessonPhase = .idle
        lessonRevealedThroughStep = nil
        lessonRevealStepByPart = [:]
        lessonVisibleLabels = []
        lessonCaption = ""
        presentation = .studio
    }
}

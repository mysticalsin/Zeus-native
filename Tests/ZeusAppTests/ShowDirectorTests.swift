import AppKit
import Foundation
import Testing
import ZeusCore
@testable import Zeus

// Fake speech, fake engines, a clock the test moves and a stage that opens no window.

@MainActor
final class FakeShowSpeaker: LineSpeaking {
    private(set) var lines: [String] = []
    private(set) var stops = 0
    var isSpeaking = false
    /// True makes every line fail: no start callback, and nothing is being spoken.
    var broken = false
    private var pending: (@MainActor () -> Void)?
    var engineDescription: String { "fake" }
    func speak(_ text: String, onStart: (@MainActor () -> Void)?) {
        lines.append(text)
        guard !broken else { return }
        isSpeaking = true
        pending = onStart
    }
    func stop() {
        stops += 1
        isSpeaking = false
        pending = nil
    }
    func start() {
        let run = pending
        pending = nil
        run?()
    }
    func finish() { isSpeaking = false }
}

@MainActor
final class FakeShowStage: ShowStaging {
    private(set) var presented = false
    private(set) var presentations = 0
    private(set) var dismissals = 0
    func present(_ director: ShowDirector) {
        presented = true
        presentations += 1
    }
    func dismiss() {
        presented = false
        dismissals += 1
    }
}

/// An engine whose reply the test feeds, or that replays fixed chunks at once.
final class FakeShowEngine: SceneAuthoring, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncThrowingStream<String, Error>.Continuation?
    private var sent: [ShowPromptParts] = []
    private var stopped = 0
    private let chunks: [String]?
    private let failure: Bool

    init(chunks: [String]? = nil, failure: Bool = false) {
        self.chunks = chunks
        self.failure = failure
    }

    var name: String { "fake" }
    var requests: [ShowPromptParts] { lock.withLock { sent } }
    var cancelled: Int { lock.withLock { stopped } }

    func stream(_ parts: ShowPromptParts, turn: UUID) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            lock.withLock {
                sent.append(parts)
                self.continuation = continuation
            }
            continuation.onTermination = { [weak self] reason in
                guard case .cancelled = reason, let self else { return }
                self.lock.withLock { self.stopped += 1 }
            }
            if failure {
                continuation.finish(throwing: URLError(.notConnectedToInternet))
            } else if let chunks {
                for chunk in chunks { continuation.yield(chunk) }
                continuation.finish()
            }
        }
    }

    func cancel(turn: UUID) async {}
    func feed(_ text: String) { lock.withLock { continuation }?.yield(text) }
    func end() { lock.withLock { continuation }?.finish() }
}

@MainActor
final class ShowTestRig {
    var time: TimeInterval = 100
    let stage = FakeShowStage()
    let speaker = FakeShowSpeaker()
    var speaks = true
    var engines: [any SceneAuthoring] = []
    private(set) var director: ShowDirector!

    init(engines: [any SceneAuthoring] = [], moves: Bool = false) {
        self.engines = engines
        director = ShowDirector(environment: ShowDirector.Environment(
            now: { [unowned self] in time },
            stage: stage,
            engines: { [unowned self] in self.engines },
            speaksReplies: { [unowned self] in speaks },
            reduceMotion: { false },
            makeSpeaker: { [unowned self] _ in speaker },
            heartbeat: false,
            beatHasMotion: { _, _ in moves }))
    }

    func intent(_ question: String, language: String = "en") -> ShowIntent {
        ShowIntent(verb: .explain, stage: .board, topic: question, language: language, confidence: 0.9)
    }

    /// Moves the clock and lets the director look.
    func pass(_ seconds: TimeInterval, step: TimeInterval = 0.1) {
        var left = seconds
        while left > 0 {
            time += min(step, left)
            left -= step
            director.tick()
        }
    }

    /// Lets the author's background work reach the director.
    func until(_ condition: () -> Bool) async {
        for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// The line said while the script is written, heard to its end.
    func endOpener() {
        speaker.start()
        pass(0.5)
        speaker.finish()
        pass(0.2)
    }

    /// Speaks every line to its end.
    func playThrough() async {
        await until { !director.isAuthoring }
        for _ in 0..<200 where director.phase != .finished {
            speaker.start()
            pass(6, step: 0.5)
            speaker.finish()
            pass(12, step: 0.5)
        }
    }
}

enum ShowReply {
    static let header = #"{"title":"Vaccines teach cells to spot a virus","subtitle":"How do mRNA vaccines work?","language":"en"}"# + "\n"
    static func beat(_ id: String, _ say: String, glyph: String = "cell", facts: String = "") -> String {
        #"{"id":"\#(id)","say":"\#(say)","layout":"flow","items":[{"id":"i\#(id)","ink":{"glyph":"\#(glyph)"},"name":"Part \#(id)"}],"facts":[\#(facts)]}"# + "\n"
    }
    static let first = beat("b1", "The vaccine carries a short recipe into a few of your own cells.", glyph: "mrna")
    static let second = beat("b2", "Each cell reads the recipe and builds a harmless piece of the virus.")
    static let third = beat("b3", "Your immune system sees that piece and learns what to attack next time.", glyph: "virus")
    static let fourth = beat("b4", "The recipe then breaks down, while the memory of the shape stays behind.", glyph: "brain")
    static let all = header + first + second + third + fourth
}

@MainActor
@Suite("Show director", .serialized)
struct ShowDirectorTests {
    @Test func aCuratedShowPlaysEveryBeatWithNoModelAndCaptionsTheSpokenWords() async {
        let engine = FakeShowEngine()
        let rig = ShowTestRig(engines: [engine])
        let outcome = await rig.director.run(rig.intent("How can a Tesla car fly?"), turn: UUID(), speaker: rig.speaker)
        #expect(outcome == .played)
        #expect(rig.stage.presented)
        #expect(engine.requests.isEmpty)
        rig.speaker.start()
        #expect(rig.director.caption == rig.speaker.lines.last)
        await rig.playThrough()
        #expect(rig.director.phase == .finished)
        #expect(rig.speaker.lines.count == 6)
        #expect(rig.director.caption == rig.speaker.lines.last)
        #expect(!rig.director.hasLiveWork)
    }

    @Test func anAuthoredShowTalksBeforeTheScriptIsFinished() async {
        let engine = FakeShowEngine()
        let rig = ShowTestRig(engines: [engine])
        let run = Task { await rig.director.run(rig.intent("How do mRNA vaccines work?"), turn: UUID(), speaker: rig.speaker) }
        await rig.until { !engine.requests.isEmpty }
        engine.feed(ShowReply.header + ShowReply.first + ShowReply.second)
        await rig.until { rig.director.title.hasPrefix("Vaccines") }
        #expect(rig.director.phase == .drafting)
        engine.feed(ShowReply.third)
        #expect(await run.value == .played)
        rig.endOpener()
        #expect(rig.director.phase == .playing)
        #expect(rig.speaker.lines.last?.hasPrefix("The vaccine carries") == true)
        engine.feed(ShowReply.fourth)
        engine.end()
        await rig.until { rig.director.beatCount == 4 && !rig.director.isAuthoring }
        await rig.playThrough()
        #expect(rig.director.phase == .finished)
        #expect(rig.director.caption.hasPrefix("The recipe then breaks down"))
    }

    @Test func fewerThanThreeValidBeatsIsNeverShownAsAPicture() async {
        let engine = FakeShowEngine(chunks: [ShowReply.header + ShowReply.first + ShowReply.second])
        let rig = ShowTestRig(engines: [engine])
        let outcome = await rig.director.run(rig.intent("How do mRNA vaccines work?"), turn: UUID(), speaker: rig.speaker)
        #expect(outcome == .spokenOnly)
        #expect(rig.director.beatCount == 0)
        #expect(!rig.speaker.lines.contains { $0.hasPrefix("The vaccine carries") })
        #expect(!rig.director.hasLiveWork)
    }

    @Test func anUnsourcedNumberIsNeverSpoken() async {
        let bare = ShowReply.beat("b2", "It protects 95 percent of people who take both of the doses.",
                                  facts: #"{"value":95,"unit":"%","status":"real"}"#)
        let engine = FakeShowEngine(chunks: [ShowReply.header + ShowReply.first + bare + ShowReply.third + ShowReply.fourth])
        let rig = ShowTestRig(engines: [engine])
        _ = await rig.director.run(rig.intent("How do mRNA vaccines work?"), turn: UUID(), speaker: rig.speaker)
        await rig.until { !rig.director.isAuthoring }
        await rig.playThrough()
        #expect(rig.director.beatCount == 3)
        #expect(!rig.speaker.lines.contains { $0.contains("95") })
    }

    @Test func noProviderIsHonest() async {
        let rig = ShowTestRig()
        let outcome = await rig.director.run(rig.intent("How do mRNA vaccines work?"), turn: UUID(), speaker: rig.speaker)
        guard case .failed(let reason) = outcome else {
            Issue.record("expected a failure, got \(outcome)")
            return
        }
        #expect(reason.contains("signed in"))
        #expect(rig.director.phase == .failed(reason))
        #expect(rig.director.beatCount == 0)
        #expect(rig.director.drawing?.inks.isEmpty != false)
        #expect(!rig.director.hasLiveWork)

        let offline = ShowTestRig(engines: [FakeShowEngine(failure: true)])
        let lost = await offline.director.run(offline.intent("How do mRNA vaccines work?"), turn: UUID(), speaker: offline.speaker)
        guard case .failed(let why) = lost else {
            Issue.record("expected a failure, got \(lost)")
            return
        }
        #expect(why.contains("reach"))
        #expect(offline.director.drawing?.inks.isEmpty != false)
    }

    private final class Keeping: BrainProvider, @unchecked Sendable {
        let id: ProviderID = .claudeCLI
        let capabilities: ProviderCapabilities = [.streaming]
        private let lock = NSLock()
        private var kept: BrainRequest?
        var request: BrainRequest? { lock.withLock { kept } }
        func healthCheck() async -> ProviderHealth { .ready(version: "fake") }
        func cancel(turn: UUID) async {}
        func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
            lock.withLock { kept = request }
            return AsyncThrowingStream { $0.finish() }
        }
    }

    @Test func aShowRequestStandsAloneAndAsksForLittleReasoning() async throws {
        let provider = Keeping()
        let engine = BrainSceneEngine(name: "claude", provider: provider)
        for try await _ in engine.stream(ShowPromptParts(system: "Write a board.", user: "Boats"), turn: UUID()) {}
        let request = try #require(provider.request)
        #expect(request.standalone && request.deep)
        #expect(request.screenshots.isEmpty && request.history.isEmpty)
        #expect(request.with(turn: UUID()).standalone)

        let launch = ClaudeCLIProvider.launch(for: request)
        let system = try #require(launch.arguments.firstIndex(of: "--system-prompt"))
        #expect(launch.arguments[system + 1] == "Write a board.")
        let effort = try #require(launch.arguments.firstIndex(of: "--effort"))
        #expect(launch.arguments[effort + 1] == "low")
        #expect(launch.context.isEmpty)
        #expect(!launch.joinsVoiceSession)

        // An ordinary spoken turn is as it was.
        let spoken = ClaudeCLIProvider.launch(for: BrainRequest(transcript: "hi", systemPrompt: "Standing facts.",
                                                                deep: true, firstTextBudget: 15))
        #expect(spoken.joinsVoiceSession && spoken.context == "Standing facts.")
        let medium = try #require(spoken.arguments.firstIndex(of: "--effort"))
        #expect(spoken.arguments[medium + 1] == "medium")
    }

    @Test func aFailedSheetStillCarriesItsTitle() async {
        let rig = ShowTestRig()
        _ = await rig.director.run(rig.intent("How do mRNA vaccines work?"), turn: UUID(), speaker: rig.speaker)
        // The title is lettered in the first fifth of a second of the sheet's own time.
        #expect(rig.director.boardTime.seconds > 1)
    }

    @Test func anEngineThatNeverAnswersIsGivenUpOn() async {
        let engine = FakeShowEngine()
        let rig = ShowTestRig(engines: [engine])
        let run = Task { await rig.director.run(rig.intent("How do mRNA vaccines work?"), turn: UUID(), speaker: rig.speaker) }
        await rig.until { !engine.requests.isEmpty }
        rig.pass(70, step: 1)
        guard case .failed = await run.value else {
            Issue.record("expected a failure")
            return
        }
        #expect(!rig.director.hasLiveWork)
        await rig.until { engine.cancelled == 1 }
        #expect(engine.cancelled == 1)
    }

    @Test func stopSilencesWithin200ms() async {
        let rig = ShowTestRig()
        _ = await rig.director.run(rig.intent("Why is the sky blue?"), turn: UUID(), speaker: rig.speaker)
        await rig.until { !rig.director.isAuthoring }
        rig.speaker.start()
        rig.pass(1)
        let spoken = rig.speaker.lines.count
        rig.director.stop()
        // Silence and stillness are immediate: no clock has moved since the call.
        #expect(rig.speaker.stops == 1)
        #expect(!rig.speaker.isSpeaking)
        #expect(rig.director.motion == .still)
        let frozen = rig.director.boardTime
        rig.pass(10, step: 0.5)
        #expect(rig.director.boardTime == frozen)
        #expect(rig.speaker.lines.count == spoken)
        #expect(!rig.director.hasLiveWork)
    }

    @Test func pauseResumeBackAndReplayNeedNoModel() async {
        let rig = ShowTestRig()
        _ = await rig.director.run(rig.intent("Why is the sky blue?"), turn: UUID(), speaker: rig.speaker)
        let opening = rig.speaker.lines[0]
        rig.speaker.start()
        rig.pass(6, step: 0.5)
        rig.speaker.finish()
        rig.pass(12, step: 0.5)
        #expect(rig.director.beatIndex == 1)
        rig.director.pause()
        #expect(rig.director.phase == .paused)
        rig.director.resume()
        #expect(rig.director.phase == .playing)
        #expect(rig.speaker.lines.last == rig.speaker.lines[1])
        rig.director.back()
        #expect(rig.director.beatIndex == 0)
        #expect(rig.speaker.lines.last == opening)
        await rig.playThrough()
        rig.director.replay()
        #expect(rig.director.beatIndex == 0)
        #expect(rig.director.phase == .playing)
        #expect(rig.speaker.lines.last == opening)
    }

    @Test func aNewAskReplacesTheRunningShow() async {
        let engine = FakeShowEngine()
        let rig = ShowTestRig(engines: [engine])
        let first = Task { await rig.director.run(rig.intent("How do mRNA vaccines work?"), turn: UUID(), speaker: rig.speaker) }
        await rig.until { !engine.requests.isEmpty }
        let outcome = await rig.director.run(rig.intent("Why is the sky blue?"), turn: UUID(), speaker: rig.speaker)
        #expect(outcome == .played)
        #expect(await first.value == .cancelled)
        await rig.until { engine.cancelled == 1 }
        #expect(engine.cancelled == 1)
        let lines = rig.speaker.lines.count
        engine.feed(ShowReply.all)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.speaker.lines.count == lines)
        #expect(!rig.director.title.hasPrefix("Vaccines"))
    }

    @Test func closingMidDrawLeavesNothingRunning() async {
        let engine = FakeShowEngine()
        let rig = ShowTestRig(engines: [engine])
        let run = Task { await rig.director.run(rig.intent("How do mRNA vaccines work?"), turn: UUID(), speaker: rig.speaker) }
        await rig.until { !engine.requests.isEmpty }
        engine.feed(ShowReply.header + ShowReply.first + ShowReply.second + ShowReply.third)
        _ = await run.value
        rig.endOpener()
        rig.speaker.start()
        // Just after the first word: the pen is still on the first mark.
        rig.pass(0.05)
        #expect(rig.director.motion == .drawing)
        rig.director.close()
        #expect(rig.director.phase == .idle)
        #expect(!rig.director.isActive)
        #expect(!rig.director.hasLiveWork)
        #expect(rig.director.motion == .still)
        #expect(!rig.stage.presented)
        #expect(!rig.speaker.isSpeaking)
        await rig.until { engine.cancelled == 1 }
        #expect(engine.cancelled == 1)
    }

    @Test func aVoiceThatFailsStillPlaysWithCaptions() async {
        let rig = ShowTestRig()
        rig.speaker.broken = true
        _ = await rig.director.run(rig.intent("Why is the sky blue?"), turn: UUID(), speaker: rig.speaker)
        rig.pass(1)
        #expect(!rig.director.caption.isEmpty)
        await rig.until { !rig.director.isAuthoring }
        rig.pass(200, step: 0.5)
        #expect(rig.director.phase == .finished)
        #expect(rig.director.caption == rig.speaker.lines.last)
    }

    @Test func speechOffPlaysOnNaturalTimingAndSaysNothing() async {
        let rig = ShowTestRig()
        rig.speaks = false
        _ = await rig.director.run(rig.intent("Why is the sky blue?"), turn: UUID(), speaker: rig.speaker)
        #expect(!rig.director.caption.isEmpty)
        #expect(rig.director.beatIndex == 0)
        rig.pass(1)
        #expect(rig.director.beatIndex == 0)
        await rig.until { !rig.director.isAuthoring }
        rig.pass(200, step: 0.5)
        #expect(rig.director.phase == .finished)
        #expect(rig.speaker.lines.isEmpty)
    }

    // MARK: The opener, while a script is written

    /// A show that has to be written, with an engine that has not answered yet.
    private func ask(_ rig: ShowTestRig, _ engine: FakeShowEngine, _ question: String,
                     language: String = "en") async -> Task<ShowOutcome, Never> {
        let run = Task { await rig.director.run(rig.intent(question, language: language), turn: UUID(), speaker: rig.speaker) }
        await rig.until { !engine.requests.isEmpty }
        return run
    }

    @Test func aShowBeingWrittenSaysAnOpenerNamingTheTopicAtOnce() async {
        for (question, language, word) in [("how does a refrigerator work", "en", "refrigerator"),
                                           ("comment fonctionne une pompe à chaleur", "fr", "pompe à chaleur")] {
            let engine = FakeShowEngine()
            let rig = ShowTestRig(engines: [engine])
            _ = await ask(rig, engine, question, language: language)
            #expect(rig.speaker.lines.count == 1)
            let line = rig.speaker.lines.first ?? ""
            #expect(line.localizedCaseInsensitiveContains(word))
            #expect(!line.contains { $0.isNumber })
            rig.speaker.start()
            #expect(rig.director.caption == line)
            #expect(rig.director.phase == .drafting)
            rig.director.close()
        }
    }

    @Test func beatOneFollowsTheOpenerAndNeverTalksOverIt() async {
        let engine = FakeShowEngine()
        let rig = ShowTestRig(engines: [engine])
        let run = await ask(rig, engine, "How do mRNA vaccines work?")
        rig.speaker.start()
        engine.feed(ShowReply.all)
        #expect(await run.value == .played)
        rig.pass(1)
        #expect(rig.speaker.lines.count == 1)
        rig.speaker.finish()
        rig.pass(0.1)
        #expect(rig.speaker.lines.count == 2)
        #expect(rig.speaker.lines.last?.hasPrefix("The vaccine carries") == true)
        #expect(rig.speaker.stops == 0)
        rig.director.close()
    }

    @Test func aScriptThatArrivesAfterTheOpenerStartsAtOnce() async {
        let engine = FakeShowEngine()
        let rig = ShowTestRig(engines: [engine])
        let run = await ask(rig, engine, "How do mRNA vaccines work?")
        rig.endOpener()
        engine.feed(ShowReply.all)
        _ = await run.value
        #expect(rig.speaker.lines.count == 2)
        #expect(rig.director.phase == .playing)
        rig.director.close()
    }

    @Test func curatedUnavailableAndMutedShowsSayNoOpener() async {
        let curated = ShowTestRig(engines: [FakeShowEngine()])
        _ = await curated.director.run(curated.intent("Why is the sky blue?"), turn: UUID(), speaker: curated.speaker)
        #expect(curated.speaker.lines.count == 1)
        #expect(curated.speaker.lines.first?.hasPrefix("The sky") == true || curated.director.phase == .playing)
        curated.director.close()

        let none = ShowTestRig()
        _ = await none.director.run(none.intent("How do mRNA vaccines work?"), turn: UUID(), speaker: none.speaker)
        #expect(none.speaker.lines.isEmpty)

        let engine = FakeShowEngine()
        let muted = ShowTestRig(engines: [engine])
        muted.speaks = false
        let run = await ask(muted, engine, "How do mRNA vaccines work?")
        engine.feed(ShowReply.all)
        _ = await run.value
        #expect(muted.director.phase == .playing)
        #expect(muted.speaker.lines.isEmpty)
        muted.director.close()
    }

    @Test func theOpenerStopsWithPauseInterruptAndClose() async {
        for stop in [{ (d: ShowDirector) in d.pause() }, { $0.interrupt() }, { $0.close() }] {
            let engine = FakeShowEngine()
            let rig = ShowTestRig(engines: [engine])
            _ = await ask(rig, engine, "How do mRNA vaccines work?")
            rig.speaker.start()
            stop(rig.director)
            #expect(rig.speaker.stops == 1)
            #expect(!rig.speaker.isSpeaking)
            engine.feed(ShowReply.all)
            try? await Task.sleep(for: .milliseconds(30))
            rig.pass(2)
            #expect(rig.speaker.lines.count == 1)
            rig.director.close()
        }
    }

    @Test func pausingOnceTheScriptIsInKeepsTheShow() async {
        let engine = FakeShowEngine()
        let rig = ShowTestRig(engines: [engine])
        let run = await ask(rig, engine, "How do mRNA vaccines work?")
        rig.speaker.start()
        engine.feed(ShowReply.all)
        _ = await run.value
        rig.director.pause()
        #expect(rig.director.phase == .paused)
        rig.director.resume()
        #expect(rig.speaker.lines.last?.hasPrefix("The vaccine carries") == true)
        rig.director.close()
    }

    @Test func theOpenerVariesAndAFailedOneDoesNotStallTheShow() async {
        let rig = ShowTestRig()
        var openers: Set<String> = []
        for _ in 0..<3 {
            let engine = FakeShowEngine()
            rig.engines = [engine]
            _ = await ask(rig, engine, "how do boats float")
            openers.insert(rig.speaker.lines.last ?? "")
            rig.director.close()
        }
        #expect(openers.count >= 2)

        rig.speaker.broken = true
        let engine = FakeShowEngine()
        rig.engines = [engine]
        let run = await ask(rig, engine, "How do mRNA vaccines work?")
        engine.feed(ShowReply.all)
        _ = await run.value
        rig.pass(1)
        #expect(rig.director.phase == .playing)
        rig.director.close()
    }

    // MARK: Voice turns

    private final class SilentBrain: BrainProvider, @unchecked Sendable {
        let id: ProviderID = .codexCLI
        let capabilities: ProviderCapabilities = [.streaming]
        private let lock = NSLock()
        private var seen = 0
        var requests: Int { lock.withLock { seen } }
        func healthCheck() async -> ProviderHealth { .ready(version: "fake") }
        func cancel(turn: UUID) async {}
        func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
            lock.withLock { seen += 1 }
            return AsyncThrowingStream {
                $0.yield(.textDelta("A plain answer."))
                $0.yield(.done(nil))
                $0.finish()
            }
        }
    }

    private func voiceTurns(_ rig: ShowTestRig, brain: SilentBrain,
                            _ body: (VoiceTurnController) async -> Void) async {
        let previous = ShowDirector.shared
        ShowDirector.shared = rig.director
        let replies = SettingsStore.shared.string("voice.speakReplies")
        SettingsStore.shared.set("voice.speakReplies", "true")
        let host = VoiceTurnController(buddy: BuddyController(), notch: NotchController(), brain: brain,
                                       speaker: rig.speaker, drawConsent: { false }, seeScreen: { false },
                                       screenPermission: { false })
        host.seams = .silent()
        host.onFinishChimePlayed = {}
        host.supportsNoSessionPersistence = { true }
        host.engineCandidatesOverride = { [(.codex, "codex", brain)] }
        await body(host)
        rig.director.close()
        host.buddy.stop()
        SettingsStore.shared.set("voice.speakReplies", replies)
        ShowDirector.shared = previous
    }

    @Test func teslaShowsOnSecondTurnToo() async {
        let rig = ShowTestRig()
        let brain = SilentBrain()
        await voiceTurns(rig, brain: brain) { host in
            for _ in 0..<2 {
                let result = await host.textTurn("how does a Tesla fly", turn: UUID(), deep: false, speak: true)
                #expect(result.error == nil)
                #expect(rig.director.phase == .playing)
                #expect(rig.director.beatCount == 6)
                #expect(rig.director.beatIndex == 0)
            }
            #expect(rig.speaker.lines.filter { $0.hasPrefix("No Tesla you can buy flies") }.count == 2)
            #expect(brain.requests == 0)
        }
    }

    @Test func coffeeShopNeverStartsAnAgent() async {
        let rig = ShowTestRig()
        let brain = SilentBrain()
        await voiceTurns(rig, brain: brain) { host in
            let result = await host.textTurn("Build me a landing page for a coffee shop", turn: UUID(), deep: false, speak: true)
            #expect(result.spoken.contains("not ready yet"))
            #expect(result.actions.isEmpty)
            #expect(brain.requests == 0)
            #expect(host.notch.model.sessions.isEmpty)
            #expect(!rig.director.isActive)
        }
    }

    @Test func aPersonalQuestionStillTakesTheOldPath() async {
        let rig = ShowTestRig()
        let brain = SilentBrain()
        await voiceTurns(rig, brain: brain) { host in
            _ = await host.textTurn("why is my build failing", turn: UUID(), deep: false, speak: true)
            #expect(!rig.director.isActive)
            #expect(rig.stage.presentations == 0)
            #expect(brain.requests > 0)
        }
    }

    @Test func aRestrictedCommandLineTurnNeverStartsAShow() async {
        let rig = ShowTestRig()
        let brain = SilentBrain()
        await voiceTurns(rig, brain: brain) { host in
            await CLIAccess.$turnRestricted.withValue(true) {
                _ = await host.textTurn("how does a Tesla fly", turn: UUID(), deep: false, speak: false)
            }
            #expect(!rig.director.isActive)
            #expect(rig.stage.presentations == 0)
        }
    }

    @Test func theTalkKeyStopsTheShowAndTheSheetStays() async {
        let rig = ShowTestRig()
        let brain = SilentBrain()
        await voiceTurns(rig, brain: brain) { host in
            _ = await host.textTurn("why is the sky blue", turn: UUID(), deep: false, speak: true)
            rig.speaker.start()
            host.stopSpeaking()
            #expect(rig.director.phase == .paused)
            #expect(rig.stage.presented)
            let result = await host.textTurn("close", turn: UUID(), deep: false, speak: true)
            #expect(result.error == nil)
            #expect(!rig.director.isActive)
        }
    }

    // MARK: The link, the panel and the harness

    @Test func aShowLinkAsksBeforeItRuns() async throws {
        let rig = ShowTestRig()
        let previous = ShowDirector.shared
        let confirm = DeepLinks.confirmShow
        defer {
            ShowDirector.shared = previous
            DeepLinks.confirmShow = confirm
        }
        ShowDirector.shared = rig.director
        var asked: [String] = []
        DeepLinks.confirmShow = { asked.append($0); return false }
        let url = try #require(URL(string: "zeus://show?q=why%20is%20the%20sky%20blue"))
        DeepLinks.handle([url])
        #expect(asked == ["why is the sky blue"])
        #expect(!rig.director.isActive)
        DeepLinks.confirmShow = { _ in true }
        DeepLinks.handle([url])
        await rig.until { rig.director.phase == .playing }
        #expect(rig.director.phase == .playing)
        rig.director.close()
    }

    @Test func thePanelNeverTakesFocusAndSitsUnderTheNotch() {
        let panel = ShowPanel.makeWindow(size: NSSize(width: 800, height: 600))
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.canBecomeMain)
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!panel.isVisible)

        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let notched = ShowPanelLayout.frame(screen: screen, visible: NSRect(x: 0, y: 0, width: 1512, height: 944), safeAreaTop: 37)
        #expect(notched.maxY == 982 - 37 - 1 - 12 || notched.maxY == 944 - 12)
        #expect(abs(notched.midX - screen.midX) <= 1)
        #expect(screen.contains(notched))
        let small = ShowPanelLayout.frame(screen: NSRect(x: 1512, y: 0, width: 1024, height: 640),
                                          visible: NSRect(x: 1512, y: 0, width: 1024, height: 615), safeAreaTop: 0)
        #expect(NSRect(x: 1512, y: 0, width: 1024, height: 615).contains(small))
        let wide = ShowPanelLayout.frame(screen: NSRect(x: 0, y: 0, width: 3008, height: 1692),
                                         visible: NSRect(x: 0, y: 0, width: 3008, height: 1667), safeAreaTop: 0)
        #expect(wide.width == 1180)
    }

    @Test func theRealPanelContentDrawsInEveryStateDayAndNight() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("panel-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await ShowDebugRuns.panels(folder: folder)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.count == ShowDebugRuns.panelStates.count * 2 * 2)
        #expect(names.contains("failed-760-night.png"))
    }

    @Test func theSheetPaintsAtTheScaleOfItsWidthWithoutInventedMovement() {
        #expect(BoardStageNSView.viewScale(width: 760, sheetWidth: 1200) == 760.0 / 1200)
        #expect(BoardStageNSView.viewScale(width: 0, sheetWidth: 1200) == 1)
        let empty = SceneAuthor.titleSheet("Boats", language: "en")
        #expect(!ShowDirector.beatHasMotion(empty, 0))
        let frame = BoardStageNSView.Frame(drawing: empty, time: BoardTime(beat: 0, seconds: 0), language: "fr",
                                           reduceMotion: false, paused: false, drafting: false, waiting: false)
        #expect(BoardStageNSView.renderOptions(for: frame, viewScale: 832.0 / 1200).viewScale == 832.0 / 1200)
    }

    @Test func aFinishedSheetThatStillMovesKeepsItsClock() async {
        for moves in [true, false] {
            let rig = ShowTestRig(moves: moves)
            _ = await rig.director.run(rig.intent("How can a Tesla car fly?"), turn: UUID(), speaker: rig.speaker)
            rig.speaker.start()
            await rig.playThrough()
            let rested = rig.director.boardTime.seconds
            rig.pass(2)
            #expect((rig.director.boardTime.seconds - rested > 1.5) == moves, "moves \(moves)")
        }
    }

    @Test func aTimedRunHearsEveryStageOfAWrittenScene() async {
        let lock = NSLock()
        nonisolated(unsafe) var seen: [SceneTrace] = []
        let bad = ShowReply.beat("b9", "Too short.")
        let author = SceneAuthor(engines: [FakeShowEngine(chunks: [ShowReply.all + bad])],
                                 trace: { event in lock.withLock { seen.append(event) } })
        for await _ in author.stream(SceneBrief(topic: "How do mRNA vaccines work?", language: "en",
                                                needsFreshFacts: false, today: Date())) {}
        let heard = lock.withLock { seen }
        #expect(heard.first == .request)
        #expect(heard.contains(.firstText) && heard.contains(.title) && heard.contains(.accepted(3)))
        #expect(heard.contains { if case .rejected("b9", let reasons) = $0 { !reasons.isEmpty } else { false } })
        #expect(heard.contains(.done))
    }

    @Test func theHarnessWritesOnePicturePerBeatAndAContactSheet() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("show-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let report = try await ShowRenderHarness.render(question: "How can a Tesla car fly?", folder: folder, engines: [])
        #expect(report.beats == 6)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.contains("contact-day.png") && names.contains("contact-night.png"))
        #expect(names.filter { $0.hasPrefix("beat-") && $0.hasSuffix(".png") }.count == 12)
        #expect(names.contains("cues.txt"))
    }
}

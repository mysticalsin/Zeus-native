import Foundation
import Observation
import ZeusCore

/// Where a show is drawn. The app's panel; tests and the render harness use one with no window.
@MainActor
protocol ShowStaging: AnyObject {
    func present(_ director: ShowDirector)
    func dismiss()
}

/// How much the sheet is moving, which sets how often it is redrawn.
enum ShowMotion: Equatable, Sendable {
    case still
    /// Strokes are being drawn.
    case drawing
    /// The beat is drawn and something in it keeps moving, slowly.
    case ambient
}

/// The one owner of every board show. One show at a time: a new ask replaces the old one.
///
/// Time only moves through `tick`, read from the environment's clock, so a test drives a whole show
/// with no waiting. Each beat is one spoken line; its drawing follows the time since that line's audio
/// began, stretched to the pace the voice really has. When there is no voice, or a line fails, the beat
/// runs on the time it would take to say it.
@MainActor
@Observable
final class ShowDirector {
    struct Environment {
        var now: () -> TimeInterval
        var stage: any ShowStaging
        var engines: () -> [any SceneAuthoring]
        var speaksReplies: () -> Bool
        var reduceMotion: () -> Bool
        /// A voice for a show that no voice turn started (a link).
        var makeSpeaker: (String) -> (any LineSpeaking)?
        /// False when the caller ticks by hand.
        var heartbeat: Bool
        /// True when a finished beat has something that keeps moving.
        var beatHasMotion: (BoardDrawing, Int) -> Bool = { _, _ in false }
        var today: () -> Date = { Date() }
        var trace: SceneTracer?
    }

    enum Phase: Equatable {
        case idle
        /// The sheet is up with its title; the beats are being written.
        case drafting
        case playing
        /// Said everything written so far; more is coming.
        case waiting
        case paused
        case finished
        case failed(String)
    }

    /// Replaced by tests.
    static var shared: ShowDirector = ShowDirector(environment: .live())

    private(set) var phase: Phase = .idle
    private(set) var title = ""
    private(set) var caption = ""
    private(set) var language = "en"
    private(set) var drawing: BoardDrawing?
    private(set) var beatIndex = 0
    private(set) var boardTime = BoardTime(beat: 0, seconds: 0)
    private(set) var motion = ShowMotion.still
    /// The question on screen, for a follow-up and for "Try again".
    private(set) var intent: ShowIntent?

    @ObservationIgnored private var environment: Environment
    @ObservationIgnored private var script: BoardScript?
    @ObservationIgnored private var speaker: (any LineSpeaking)?
    @ObservationIgnored private var speaks = true
    @ObservationIgnored private var engineSet: [any SceneAuthoring]?
    @ObservationIgnored private var authorTask: Task<Void, Never>?
    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored private var pending: CheckedContinuation<ShowOutcome, Never>?
    /// Bumped whenever a show ends or a line is abandoned, so late callbacks do nothing.
    @ObservationIgnored private var show = 0
    @ObservationIgnored private var line = 0
    @ObservationIgnored private var asked: TimeInterval = 0
    @ObservationIgnored private var voice = Voice.none
    /// When the line said while the script is written was asked for; nil once it is over.
    @ObservationIgnored private var openerAsked: TimeInterval?
    @ObservationIgnored private var openings = 0
    @ObservationIgnored private var pace = VisualizeLessonTiming.wordsPerSecond
    @ObservationIgnored private var drawEnds: [Int: Double] = [:]
    @ObservationIgnored private var looked: TimeInterval = 0

    /// The line of the current beat.
    private enum Voice: Equatable {
        case none
        case asked(at: TimeInterval)
        case speaking(since: TimeInterval)
        case silent(since: TimeInterval, lasts: TimeInterval)
    }

    private static let compiledWordsPerSecond = 2.5
    private static let leadSeconds = 0.25
    private static let failedLineGrace: TimeInterval = 0.5
    private static let slowLineLimit: TimeInterval = 20
    private static let authorLimit: TimeInterval = 60

    init(environment: Environment) {
        self.environment = environment
    }

    var isActive: Bool { phase != .idle }
    var isAuthoring: Bool { authorTask != nil }
    var hasLiveWork: Bool { authorTask != nil || heartbeatTask != nil }
    var beatCount: Int { script?.beats.count ?? 0 }
    var hasScene: Bool { script != nil }
    var stage: any ShowStaging { environment.stage }
    var reduceMotion: Bool { environment.reduceMotion() }

    /// What VoiceOver reads for the sheet: each beat's sentence and what it draws, in order.
    var spokenSheet: String {
        guard let script, let drawing else { return title }
        var parts = [title]
        for (index, beat) in script.beats.enumerated() where index <= max(beatIndex, 0) {
            parts.append(beat.say)
            let names = drawing.inks.filter { $0.cue.beat == index }.compactMap { ink in
                beat.items.first { $0.id == ink.id }?.name
            }.filter { !$0.isEmpty }
            if !names.isEmpty { parts.append(names.joined(separator: ", ")) }
        }
        return parts.joined(separator: ". ")
    }

    private var french: Bool { language.lowercased().hasPrefix("fr") }

    // MARK: Starting

    /// Starts a show, replacing the one on screen. Returns once it is playing, or cannot.
    func run(_ intent: ShowIntent, turn: UUID, speaker: (any LineSpeaking)?, speak: Bool = true,
             engines: [any SceneAuthoring]? = nil) async -> ShowOutcome {
        end()
        show += 1
        let number = show
        self.intent = intent
        language = intent.language.lowercased().hasPrefix("fr") ? "fr" : "en"
        title = Self.heading(intent.topic)
        caption = ""
        self.speaker = speaker ?? environment.makeSpeaker(language)
        speaks = speak
        engineSet = engines
        script = nil
        drawEnds = [:]
        beatIndex = 0
        pace = VisualizeLessonTiming.wordsPerSecond
        asked = environment.now()
        boardTime = BoardTime(beat: 0, seconds: 0)
        drawing = SceneAuthor.titleSheet(title, language: language)
        phase = .drafting
        environment.stage.present(self)
        startHeartbeat()
        refreshMotion()
        sayOpener(topic: intent.topic, number)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                pending = continuation
                author(number)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.show == number, self.phase == .drafting else { return }
                self.close()
            }
        }
    }

    /// A show asked for by a link: no voice turn, so it brings its own voice.
    @discardableResult
    func open(_ question: String) async -> ShowOutcome {
        var intent = ShowIntentClassifier.classify(question, active: nil)
            ?? ShowIntent(verb: .explain, stage: .board, topic: question, confidence: 1)
        if intent.stage == .page {
            let note = intent.language.hasPrefix("fr") ? "La création de pages n'est pas encore prête."
                : "Building pages is not ready yet."
            close()
            language = intent.language.hasPrefix("fr") ? "fr" : "en"
            title = Self.heading(question)
            caption = note
            drawing = SceneAuthor.titleSheet(title, language: language)
            boardTime = .end(ofBeat: 0)
            phase = .failed(note)
            environment.stage.present(self)
            return .failed(reason: note)
        }
        intent.stage = .board
        return await run(intent, turn: UUID(), speaker: nil)
    }

    // MARK: The opener

    /// One short line while a script is written, so the wait is not silent. Not for a curated board, which
    /// is instant, nor when nothing could write one.
    private func sayOpener(topic: String, _ number: Int) {
        guard speaks, environment.speaksReplies(), let speaker,
              BuiltinBoards.match(topic: topic, language: language) == nil,
              !(engineSet ?? environment.engines()).isEmpty else { return }
        let text = VoiceTurnController.voiced(Self.opener(topic: topic, language: language, variant: openings))
        openings += 1
        openerAsked = environment.now()
        speaker.speak(text) { [weak self] in
            guard let self, self.show == number, self.openerAsked != nil else { return }
            self.caption = text
        }
    }

    /// Names the topic and claims nothing. A long topic, or one carrying figures, is not repeated.
    static func opener(topic: String, language: String, variant: Int) -> String {
        let french = language.lowercased().hasPrefix("fr")
        let named = topic.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        let pick = max(0, variant) % 3
        guard !named.isEmpty, named.count <= 70, !named.contains(where: \.isNumber) else {
            return (french ? ["Je vous dessine ça.", "Voyons ça en dessin.", "Je dessine en expliquant."]
                : ["Let me draw that for you.", "Let me sketch this one.", "I'll draw it as I go."])[pick]
        }
        let heading = heading(named)
        return (french ? ["Je vous dessine ça : \(named).", "\(heading) : voyons ça en dessin.", "Bonne question, \(named). Je dessine."]
            : ["Let me draw this one: \(named).", "\(heading): let me sketch it.", "Good one, \(named). I'll draw it."])[pick]
    }

    /// Whether the opener has been heard out, or is not going to be.
    private func openerIsOver(_ asked: TimeInterval, _ now: TimeInterval) -> Bool {
        let waited = now - asked
        if waited > Self.slowLineLimit {
            speaker?.stop()
            return true
        }
        // A voice that has not started by now has failed; one that has is over when it goes quiet.
        return speaker?.isSpeaking != true && waited > (caption.isEmpty ? Self.failedLineGrace : 0.3)
    }

    private func author(_ number: Int) {
        guard let intent else { return }
        let brief = SceneBrief(topic: intent.topic, language: language, needsFreshFacts: intent.needsFreshFacts,
                               today: environment.today())
        let events = SceneAuthor(engines: engineSet ?? environment.engines(), trace: environment.trace).stream(brief)
        authorTask = Task { [weak self] in
            for await event in events {
                guard let self, self.show == number, !Task.isCancelled else { return }
                self.receive(event)
            }
        }
    }

    private func receive(_ event: SceneEvent) {
        switch event {
        case .title(let text):
            guard script == nil else { return }
            title = text
            drawing = SceneAuthor.titleSheet(text, language: language)
        case .scene(let scene):
            let first = script == nil
            script = scene.script
            title = scene.script.title
            drawing = scene.drawing
            drawEnds = [:]
            if first {
                if phase == .drafting {
                    // With the opener still being said, the next tick after it starts beat one.
                    if openerAsked == nil { begin(beat: 0) }
                    resolve(.played)
                }
            } else if phase == .waiting, beatIndex + 1 < beatCount {
                begin(beat: beatIndex + 1)
            }
        case .finished:
            authorTask = nil
            if phase == .waiting { finish() }
        case .failed(let failure):
            authorTask = nil
            fail(failure)
        }
    }

    private func fail(_ failure: SceneFailure) {
        let reason: String
        switch failure {
        case .noEngine:
            reason = french ? "Je ne peux pas le dessiner : aucun moteur d'IA n'est connecté."
                : "I can't draw that right now. No AI engine is signed in."
        case .unreachable:
            reason = french ? "Je n'ai joint aucun moteur d'IA, donc je n'ai rien dessiné."
                : "I couldn't reach an AI engine, so I haven't drawn this."
        case .tooFewBeats:
            reason = french ? "Je n'ai pas réussi à bien le dessiner. Voici la réponse courte."
                : "I couldn't draw this one properly. Here is the short answer."
        }
        silence()
        caption = reason
        // The title stays on the sheet, fully lettered.
        boardTime = .end(ofBeat: 0)
        phase = .failed(reason)
        stopHeartbeat()
        refreshMotion()
        resolve(failure == .tooFewBeats ? .spokenOnly : .failed(reason: reason))
    }

    private func resolve(_ outcome: ShowOutcome) {
        pending?.resume(returning: outcome)
        pending = nil
    }

    // MARK: Controls

    /// Voice and motion stop at once; the sheet stays.
    func pause() {
        switch phase {
        case .playing, .waiting:
            advanceTime()
            silence()
            phase = .paused
            stopHeartbeat()
            refreshMotion()
        case .drafting:
            guard script != nil else { return close() }
            silence()
            beatIndex = 0
            boardTime = BoardTime(beat: 0, seconds: Self.floor(0))
            phase = .paused
            stopHeartbeat()
            refreshMotion()
        case .idle, .paused, .finished, .failed:
            break
        }
    }

    /// Carries on from the start of the beat that was interrupted, so the caption matches the voice.
    func resume() {
        guard phase == .paused, script != nil else { return }
        startHeartbeat()
        begin(beat: beatIndex)
    }

    func stop() { pause() }

    /// The talk key, the wake word or "Stop Speaking": the person has the floor.
    func interrupt() { pause() }

    func replay() { jump(to: 0) }
    func back() { jump(to: beatIndex - 1) }
    func next() { jump(to: beatIndex + 1) }

    func retry() async {
        guard case .failed = phase, let intent else { return }
        _ = await run(intent, turn: UUID(), speaker: speaker, speak: speaks, engines: engineSet)
    }

    func close() {
        guard phase != .idle else { return }
        end()
        show += 1
        phase = .idle
        script = nil
        drawing = nil
        speaker = nil
        engineSet = nil
        intent = nil
        title = ""
        caption = ""
        refreshMotion()
        environment.stage.dismiss()
    }

    private func jump(to beat: Int) {
        guard script != nil, beat >= 0, beat < beatCount else { return }
        silence()
        startHeartbeat()
        begin(beat: beat)
    }

    /// Lets go of everything the current show holds, without touching the window.
    private func end() {
        silence()
        authorTask?.cancel()
        authorTask = nil
        stopHeartbeat()
        resolve(.cancelled)
    }

    private func silence() {
        line += 1
        if openerAsked != nil {
            openerAsked = nil
            speaker?.stop()
        }
        switch voice {
        case .asked, .speaking: speaker?.stop()
        case .none, .silent: break
        }
        voice = .none
    }

    // MARK: Beats

    private func begin(beat: Int) {
        guard let script, script.beats.indices.contains(beat) else { return }
        line += 1
        let mine = line
        beatIndex = beat
        phase = .playing
        boardTime = BoardTime(beat: beat, seconds: Self.floor(beat))
        let text = VoiceTurnController.voiced(script.beats[beat].say)
        let now = environment.now()
        if speaks, environment.speaksReplies(), let speaker {
            voice = .asked(at: now)
            speaker.speak(text) { [weak self] in self?.lineStarted(mine, caption: text) }
        } else {
            sayNothing(text, at: now)
        }
        refreshMotion()
    }

    private func lineStarted(_ number: Int, caption text: String) {
        guard number == line, phase == .playing else { return }
        caption = text
        voice = .speaking(since: environment.now())
    }

    private func sayNothing(_ text: String, at now: TimeInterval) {
        caption = text
        voice = .silent(since: now, lasts: VisualizeLessonTiming.mutedSpeechDuration(forText: text))
    }

    private func finish() {
        phase = .finished
        voice = .none
        refreshMotion()
        if motion == .still { stopHeartbeat() }
    }

    // MARK: Time

    func tick() {
        let now = environment.now()
        switch phase {
        case .drafting:
            boardTime = BoardTime(beat: 0, seconds: now - asked)
            if let said = openerAsked, openerIsOver(said, now) {
                openerAsked = nil
                if script != nil { begin(beat: 0) }
            }
            if script == nil, now - asked > Self.authorLimit {
                authorTask?.cancel()
                authorTask = nil
                fail(.unreachable)
            }
        case .playing:
            listen(now)
            advanceTime()
            endBeatIfDone(now)
        case .waiting, .finished:
            advanceTime()
        case .idle, .paused, .failed:
            break
        }
        refreshMotion()
        if phase == .finished, motion == .still { stopHeartbeat() }
    }

    private func listen(_ now: TimeInterval) {
        guard case .asked(let at) = voice, let speaker else { return }
        let gaveUp = !speaker.isSpeaking && now - at > Self.failedLineGrace
        guard gaveUp || now - at > Self.slowLineLimit else { return }
        if !gaveUp { speaker.stop() }
        line += 1
        sayNothing(VoiceTurnController.voiced(script?.beats[beatIndex].say ?? ""), at: now)
    }

    private func advanceTime() {
        let now = environment.now()
        let scale = pace / Self.compiledWordsPerSecond
        let sinceLooked = max(0, min(now - looked, 1))
        looked = now
        switch voice {
        case .asked(let at):
            // The title is lettered and the pen starts while the voice is being made.
            boardTime = BoardTime(beat: beatIndex, seconds: max(Self.floor(beatIndex), min(now - at, Self.leadSeconds)))
        case .speaking(let since), .silent(let since, _):
            boardTime = BoardTime(beat: beatIndex, seconds: Self.leadSeconds + (now - since) * scale)
        case .none:
            if phase == .finished || phase == .waiting {
                // A sheet that still moves keeps its clock; a still one rests where its last mark landed.
                let ran = motion == .ambient ? sinceLooked : 0
                boardTime = BoardTime(beat: beatIndex, seconds: max(boardTime.seconds, drawEnd(beatIndex)) + ran)
            }
        }
    }

    private func endBeatIfDone(_ now: TimeInterval) {
        let words = VisualizeLessonTiming.wordCount(in: caption)
        switch voice {
        case .speaking(let since):
            let said = now - since
            let limit = Double(words) / 1.2 + 8
            guard said >= 0.3, speaker?.isSpeaking != true || said > limit,
                  boardTime.seconds >= drawEnd(beatIndex) else { return }
            if speaker?.isSpeaking != true, said > 1, words > 3 {
                // The pace the voice really has places the next beat's words.
                pace = min(3.8, max(1.6, Double(words) / said))
            }
        case .silent(let since, let lasts):
            guard now - since >= lasts, boardTime.seconds >= drawEnd(beatIndex) else { return }
        case .asked, .none:
            return
        }
        voice = .none
        boardTime = BoardTime(beat: beatIndex, seconds: max(boardTime.seconds, drawEnd(beatIndex)))
        if beatIndex + 1 < beatCount {
            begin(beat: beatIndex + 1)
        } else if authorTask != nil {
            phase = .waiting
        } else {
            finish()
        }
    }

    /// When the last mark of a beat is down, in the drawing's own seconds.
    private func drawEnd(_ beat: Int) -> Double {
        if let known = drawEnds[beat] { return known }
        guard let drawing else { return 0 }
        var end = 0.0
        for ink in drawing.inks where ink.cue.beat == beat {
            let duration = ink.cue.duration > 0 ? ink.cue.duration : BoardRenderer.naturalDuration(for: ink)
            end = max(end, ink.cue.start + duration)
        }
        for arrow in drawing.arrows where arrow.cue.beat == beat {
            end = max(end, arrow.cue.start + (arrow.cue.duration > 0 ? arrow.cue.duration : 0.6))
        }
        for text in drawing.texts where text.cue.beat == beat {
            end = max(end, text.cue.start + 0.16)
        }
        drawEnds[beat] = end
        return end
    }

    /// The first beat keeps the title, already lettered while drafting, from blinking out.
    private static func floor(_ beat: Int) -> Double { beat == 0 ? 0.17 : 0 }

    private func refreshMotion() {
        let next: ShowMotion
        switch phase {
        case .drafting:
            // Only the nib taps while the beats are written.
            next = reduceMotion ? .still : .ambient
        case .playing:
            if boardTime.seconds < drawEnd(beatIndex) || boardTime.seconds < 0.25 {
                next = .drawing
            } else {
                next = ambient
            }
        case .waiting, .finished:
            next = ambient
        case .idle, .paused, .failed:
            next = .still
        }
        if next != motion { motion = next }
    }

    private var ambient: ShowMotion {
        guard !environment.reduceMotion(), let drawing, environment.beatHasMotion(drawing, beatIndex) else { return .still }
        return .ambient
    }

    // MARK: Heartbeat

    private func startHeartbeat() {
        guard environment.heartbeat, heartbeatTask == nil else { return }
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                // The sheet's display link also ticks while it is on screen; this keeps voice and beats moving
                // when it is not.
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled else { return }
                self.tick()
            }
        }
    }

    private func stopHeartbeat() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
    }

    /// The question as a heading, until the script brings its own title.
    static func heading(_ topic: String) -> String {
        let clean = topic.trimmingCharacters(in: .whitespacesAndNewlines).prefix(90)
        guard let first = clean.first else { return "" }
        return first.uppercased() + clean.dropFirst()
    }
}

extension ShowDirector.Environment {
    @MainActor
    static func live() -> ShowDirector.Environment {
        ShowDirector.Environment(
            now: { ProcessInfo.processInfo.systemUptime },
            stage: ShowPanel(),
            // The app's own claude provider, so a show launches it the same way from a turn and from a link.
            engines: { ShowDirector.signedInEngines(claude: ClaudeCLIProvider()) },
            speaksReplies: { SettingsStore.shared.bool("voice.speakReplies") },
            reduceMotion: { Motion.reduced },
            makeSpeaker: { Speaker(languageCode: $0 == "fr" ? "fr-FR" : "en-US") },
            heartbeat: true,
            beatHasMotion: ShowDirector.beatHasMotion)
    }
}

extension ShowDirector {
    /// Whether a finished beat keeps moving. The renderer knows which of its movements and flows do.
    static func beatHasMotion(_ drawing: BoardDrawing, _ beat: Int) -> Bool {
        BoardRenderer.isAnimating(drawing, at: .end(ofBeat: beat))
    }

    /// The engines the router would use for a written answer, in the person's own order.
    static func signedInEngines(claude: BrainProvider? = nil) -> [any SceneAuthoring] {
        engines(RouterSettings.shared.brainEngineCandidates(task: .longWriting, hasAnthropicKey: AnthropicAPIProvider.hasKey,
                                                            claude: claude, preferAppClaude: claude != nil))
    }

    static func engines(_ candidates: [(engine: BrainEngineID, id: String, provider: BrainProvider)]) -> [any SceneAuthoring] {
        candidates.map { BrainSceneEngine(name: $0.id, provider: $0.provider) }
    }
}

import Foundation
import ZeusCore

/// One engine that can write a board script, as a stream of text.
protocol SceneAuthoring: Sendable {
    var name: String { get }
    func stream(_ parts: ShowPromptParts, turn: UUID) -> AsyncThrowingStream<String, Error>
    func cancel(turn: UUID) async
}

/// A signed-in engine behind the ordinary brain router. The request carries the show prompt only: no
/// screen, no tab and no conversation history. A first-text budget launches a CLI lean, with no tools.
struct BrainSceneEngine: SceneAuthoring {
    let name: String
    let provider: BrainProvider

    func stream(_ parts: ShowPromptParts, turn: UUID) -> AsyncThrowingStream<String, Error> {
        let request = BrainRequest(turn: turn, transcript: parts.user, systemPrompt: parts.system,
                                   deep: true, firstTextBudget: 15, maxTokens: 6000, standalone: true)
        let events = provider.send(request)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await event in events {
                        if case .textDelta(let text) = event { continuation.yield(text) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func cancel(turn: UUID) async { await provider.cancel(turn: turn) }
}

struct SceneBrief: Sendable, Equatable {
    var topic: String
    var language: String
    var needsFreshFacts: Bool
    var today: Date
}

/// A script and the sheet compiled from it.
struct ShowScene: Sendable, Equatable {
    var script: BoardScript
    var drawing: BoardDrawing
}

enum SceneFailure: Sendable, Equatable {
    case noEngine
    case unreachable
    /// An engine answered, but fewer than three beats were good enough to show.
    case tooFewBeats
}

enum SceneEvent: Sendable, Equatable {
    /// The script's own title, ready before any beat can be shown.
    case title(String)
    /// Enough beats to start, or more of them.
    case scene(ShowScene)
    case finished
    case failed(SceneFailure)
}

/// What happened while a scene was written, for the debug run that times a real engine.
enum SceneTrace: Sendable, Equatable {
    case request
    case firstText
    case title
    case accepted(Int)
    case rejected(id: String, reasons: [String])
    case repair(ids: [String])
    case done
}

typealias SceneTracer = @Sendable (SceneTrace) -> Void

/// Writes the scene for one question: a curated board when one matches, else a signed-in engine. Beats
/// are parsed, checked and compiled off the main thread as they arrive. Nothing is shown until three
/// beats are good, so a picture is never made of less than that.
struct SceneAuthor: Sendable {
    static let minimumBeats = ShowRepair.minimumBeats

    var engines: [any SceneAuthoring]
    var trace: SceneTracer?

    func stream(_ brief: SceneBrief) -> AsyncStream<SceneEvent> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                await author(brief) { continuation.yield($0) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func author(_ brief: SceneBrief, emit: @Sendable (SceneEvent) -> Void) async {
        if let board = BuiltinBoards.match(topic: brief.topic, language: brief.language) {
            emit(.scene(Self.compile(board.script, note: Self.note(for: board.card, brief: brief))))
            emit(.finished)
            return
        }
        guard !engines.isEmpty else { return emit(.failed(.noEngine)) }
        var answered = false
        for engine in engines {
            if Task.isCancelled { return }
            switch await attempt(engine, brief: brief, emit: emit) {
            case .played: return emit(.finished)
            case .weak: answered = true
            case .silent: continue
            }
            // It answered and was not good enough: a second engine would only cost the person again.
            break
        }
        if !Task.isCancelled { emit(.failed(answered ? .tooFewBeats : .unreachable)) }
    }

    private enum Attempt { case played, weak, silent }

    private func attempt(_ engine: any SceneAuthoring, brief: SceneBrief,
                         emit: @Sendable (SceneEvent) -> Void) async -> Attempt {
        var take = Take(brief: brief, trace: trace)
        let parts = ShowPrompt.scene(topic: brief.topic, language: brief.language, glyphs: ShowGlyphs.all,
                                     today: Self.day(brief.today))
        let turn = UUID()
        var received = false
        trace?(.request)
        do {
            try await withTaskCancellationHandler {
                var parser = BoardScriptParser()
                for try await chunk in engine.stream(parts, turn: turn) {
                    try Task.checkCancellation()
                    if !received, !chunk.isEmpty { trace?(.firstText) }
                    received = received || !chunk.isEmpty
                    for event in parser.feed(chunk) { take.read(event, emit: emit) }
                }
                _ = parser.finish()
                trace?(.done)
            } onCancel: {
                Task { await engine.cancel(turn: turn) }
            }
        } catch {
            VoiceLog.logContent("show", error.localizedDescription, prefix: "\(engine.name) failed: ")
        }
        if Task.isCancelled { return .silent }
        if take.started { return .played }
        if !take.rejected.isEmpty, take.accepted.count + take.rejected.count >= Self.minimumBeats {
            await repair(&take, engine: engine)
            if Task.isCancelled { return .silent }
            if take.accepted.count >= Self.minimumBeats {
                take.publish(emit: emit)
                return .played
            }
        }
        return received ? .weak : .silent
    }

    /// One more call, naming only the broken beats. Good replacements go back where the bad ones were.
    private func repair(_ take: inout Take, engine: any SceneAuthoring) async {
        let ids = take.rejected.map(\.beat.id)
        trace?(.repair(ids: ids))
        let parts = ShowPrompt.repair(topic: take.brief.topic, language: take.brief.language,
                                      script: take.script(take.accepted), issues: take.rejected.flatMap(\.issues),
                                      beatIDs: ids, glyphs: ShowGlyphs.all)
        var parser = BoardScriptParser()
        var replacements: [String: BoardBeat] = [:]
        let turn = UUID()
        do {
            for try await chunk in engine.stream(parts, turn: turn) {
                for case .beat(let beat) in parser.feed(chunk) where ids.contains(beat.id) { replacements[beat.id] = beat }
            }
        } catch {
            VoiceLog.logContent("show", error.localizedDescription, prefix: "repair failed: ")
        }
        var rebuilt = Take(brief: take.brief, trace: trace)
        rebuilt.header = take.header
        for id in take.order {
            if let beat = take.accepted.first(where: { $0.id == id }) ?? replacements[id] {
                rebuilt.add(beat)
            }
        }
        take = rebuilt
    }

    /// The beats of one engine's reply.
    private struct Take {
        var brief: SceneBrief
        var trace: SceneTracer?
        var header: (title: String, subtitle: String)?
        var accepted: [BoardBeat] = []
        var rejected: [(beat: BoardBeat, issues: [ShowIssue])] = []
        var order: [String] = []
        var started = false

        func script(_ beats: [BoardBeat]) -> BoardScript {
            BoardScript(title: header?.title ?? brief.topic, subtitle: header?.subtitle ?? brief.topic,
                        language: brief.language, beats: beats)
        }

        mutating func read(_ event: BoardScriptEvent, emit: @Sendable (SceneEvent) -> Void) {
            switch event {
            case .header(let title, let subtitle, _):
                header = (title, subtitle)
                trace?(.title)
                emit(.title(title))
            case .beat(let beat):
                guard add(beat) else { return }
                if accepted.count >= SceneAuthor.minimumBeats { publish(emit: emit) }
            case .issue:
                break
            }
        }

        /// Keeps the beat when it passes every rule after the local fixes.
        @discardableResult
        mutating func add(_ source: BoardBeat) -> Bool {
            guard accepted.count < ShowLimits.beats, !order.contains(source.id) else { return false }
            order.append(source.id)
            let beat = SceneAuthor.sourcedOnly(source)
            let fixed = ShowRepair.fixLocally(script(accepted + [beat]), card: nil)
            guard fixed.beats.count == accepted.count + 1, let last = fixed.beats.last else {
                trace?(.rejected(id: source.id, reasons: ["dropped by the local fix"]))
                return false
            }
            var issues = ShowLint.check(beat: last, after: accepted, language: brief.language, card: nil,
                                        today: brief.today)
            if SceneAuthor.unhedgedEstimate(last) {
                issues.append(ShowIssue(code: .unbackedNumber, beatID: last.id,
                                        message: "An estimate must be said as one, with 'about' or 'roughly'."))
            }
            guard issues.isEmpty else {
                rejected.append((source, issues))
                trace?(.rejected(id: source.id, reasons: issues.map(\.message)))
                return false
            }
            accepted.append(last)
            trace?(.accepted(accepted.count))
            return true
        }

        mutating func publish(emit: @Sendable (SceneEvent) -> Void) {
            started = true
            emit(.scene(SceneAuthor.compile(script(accepted), note: SceneAuthor.note(for: nil, brief: brief))))
        }
    }

    // MARK: Truth

    /// A figure with no source backs nothing, unless it is offered as an estimate or a "what if".
    static func sourcedOnly(_ beat: BoardBeat) -> BoardBeat {
        var result = beat
        result.facts = beat.facts.filter { fact in
            fact.status == .estimate || fact.status == .hypothetical
                || !(fact.source ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return result
    }

    private static let hedges = ["about", "around", "roughly", "nearly", "estimate", "perhaps", "if ",
                                 "environ", "à peu près", "presque", "estimation", "estime", "si "]

    static func unhedgedEstimate(_ beat: BoardBeat) -> Bool {
        guard beat.facts.contains(where: { $0.status == .estimate && ($0.source ?? "").isEmpty }),
              beat.say.contains(where: \.isNumber) else { return false }
        let said = beat.say.lowercased()
        return !hedges.contains { said.contains($0) }
    }

    // MARK: Sheet

    /// The line along the bottom of the sheet.
    static func note(for card: FactCard?, brief: SceneBrief) -> String {
        let french = brief.language.lowercased().hasPrefix("fr")
        if let card { return card.provenance(language: brief.language) }
        var note = french ? "Rédigé par une IA. Vérifiez ce qui compte." : "Written by AI. Check what matters."
        if brief.needsFreshFacts { note += french ? " Ces informations sont peut-être anciennes." : " It may be out of date." }
        return note
    }

    static func compile(_ script: BoardScript, note: String) -> ShowScene {
        var drawing = BoardCompiler.compile(script, measure: CoreTextBoardTextMeasurer()).drawing
        if !note.isEmpty, !script.beats.isEmpty {
            let size = CoreTextBoardTextMeasurer().size(note, style: .tag)
            let frame = BoardRect(x: BoardMetrics.margin,
                                  y: drawing.size.height - BoardMetrics.provenanceHeight + (BoardMetrics.provenanceHeight - size.height) / 2,
                                  width: size.width, height: size.height)
            drawing.texts.append(BoardPlacedText(id: "provenance", text: note, style: .tag, frame: frame,
                                                 cue: BoardCue(beat: 0, duration: 0.16)))
        }
        return ShowScene(script: script, drawing: drawing)
    }

    /// A sheet that holds only a title: what is up while the first beats are written.
    static func titleSheet(_ title: String, language: String) -> BoardDrawing {
        let empty = BoardBeat(id: "draft", say: "", layout: .hero)
        return compile(BoardScript(title: String(title.prefix(ShowLimits.title)), language: language, beats: [empty]),
                       note: "").drawing
    }

    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

import AppKit
import Foundation
import ZeusCore

#if DEBUG
/// Debug-only runs beside `--show-render`. No voice, no visible window.
///
/// `Zeus --show-live <question> <folder>` writes one show with the installed `claude` CLI, through the
/// app's own provider, renders it and records how long each stage took in `live.txt`.
/// `Zeus --show-panel <folder>` draws the real panel content offscreen in every state, day and night.
enum ShowDebugRuns {
    /// Keeps the reply as it streams, so a run can be replayed with `--show-render --reply`.
    private struct Recording: SceneAuthoring {
        let base: any SceneAuthoring
        let log: Log
        var name: String { base.name }
        func stream(_ parts: ShowPromptParts, turn: UUID) -> AsyncThrowingStream<String, Error> {
            log.asked(parts)
            let source = base.stream(parts, turn: turn)
            return AsyncThrowingStream { continuation in
                let task = Task {
                    do {
                        for try await chunk in source {
                            log.reply(chunk)
                            continuation.yield(chunk)
                        }
                        continuation.finish()
                    } catch {
                        log.note("engine error: \(error.localizedDescription)")
                        continuation.finish(throwing: error)
                    }
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
        func cancel(turn: UUID) async { await base.cancel(turn: turn) }
    }

    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private let began = ContinuousClock.now
        private var lines: [String] = []
        private var text = ""

        private var elapsed: String {
            let parts = (ContinuousClock.now - began).components
            return String(format: "%6.1f s", Double(parts.seconds) + Double(parts.attoseconds) / 1e18)
        }

        func note(_ line: String) { lock.withLock { lines.append("\(elapsed)  \(line)") } }
        func reply(_ chunk: String) { lock.withLock { text += chunk } }
        func asked(_ parts: ShowPromptParts) {
            note("request: system \(parts.system.utf8.count) bytes, user \(parts.user.utf8.count) bytes")
        }

        func trace(_ event: SceneTrace) {
            switch event {
            case .request: break
            case .firstText: note("first text")
            case .title: note("title")
            case .accepted(let count): note("valid beat \(count)")
            case .rejected(let id, let reasons): note("rejected \(id): \(reasons.joined(separator: " "))")
            case .repair(let ids): note("repair call for \(ids.joined(separator: " "))")
            case .done: note("reply complete")
            }
        }

        var written: (log: String, reply: String) { lock.withLock { (lines.joined(separator: "\n") + "\n", text) } }
    }

    @MainActor
    static func live(question: String, folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = Log()
        let engine = Recording(base: BrainSceneEngine(name: "claude", provider: ClaudeCLIProvider()), log: log)
        var outcome = "played"
        do {
            let report = try await ShowRenderHarness.render(question: question, folder: folder, engines: [engine],
                                                            trace: { log.trace($0) })
            outcome = "played \(report.beats) beats"
        } catch {
            outcome = "no show: \(error.localizedDescription)"
        }
        let written = log.written
        try Data("question: \(question)\n\(written.log)outcome: \(outcome)\n".utf8)
            .write(to: folder.appendingPathComponent("live.txt"))
        try Data(written.reply.utf8).write(to: folder.appendingPathComponent("reply.ndjson"))
        print(written.log + "outcome: \(outcome)")
    }

    /// An engine that is still thinking, for the drafting picture.
    private struct Thinking: SceneAuthoring {
        var name: String { "thinking" }
        func stream(_ parts: ShowPromptParts, turn: UUID) -> AsyncThrowingStream<String, Error> {
            AsyncThrowingStream { _ in }
        }
        func cancel(turn: UUID) async {}
    }

    static let panelStates = ["drafting", "playing", "paused", "finished", "failed"]

    /// The panel's own content view in a window that is never ordered front.
    @MainActor
    static func panels(folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        GlassFonts.register()
        // The width on a 1512 point laptop, and the smallest the layout gives.
        for screen in [CGSize(width: 1512, height: 982), CGSize(width: 1280, height: 800)] {
            let area = NSRect(origin: .zero, size: screen)
            let size = ShowPanelLayout.frame(screen: area, visible: area, safeAreaTop: 37).size
            for state in panelStates {
                let clock = ShowRenderHarness.VirtualClock()
                let voice = ShowRenderHarness.SilentVoice()
                voice.clock = { clock.now }
                let engines: [any SceneAuthoring] = state == "drafting" ? [Thinking()] : []
                let director = ShowDirector(environment: ShowDirector.Environment(
                    now: { clock.now }, stage: ShowRenderHarness.NoStage(), engines: { engines },
                    speaksReplies: { true }, reduceMotion: { false }, makeSpeaker: { _ in voice }, heartbeat: false))
                let topic = state == "drafting" || state == "failed" ? "how does a refrigerator work" : "why is the sky blue"
                let intent = ShowIntent(verb: .explain, stage: .board, topic: topic, confidence: 1)
                func pass(_ seconds: Double) {
                    for _ in 0..<Int(seconds * 10) {
                        voice.start()
                        clock.now += 0.1
                        director.tick()
                    }
                }
                let running = Task { await director.run(intent, turn: UUID(), speaker: voice) }
                if state == "drafting" {
                    try await Task.sleep(for: .milliseconds(150))
                    pass(1)
                } else {
                    _ = await running.value
                    pass(state == "finished" ? 120 : 14)
                    if state == "paused" { director.pause() }
                }
                for night in [false, true] {
                    let window = ShowPanel.makeWindow(size: size)
                    window.appearance = NSAppearance(named: night ? .darkAqua : .aqua)
                    let view = ShowPanel.makeContent(director, size: size, save: {})
                    window.contentView = view
                    view.layoutSubtreeIfNeeded()
                    try await Task.sleep(for: .milliseconds(200))
                    view.layoutSubtreeIfNeeded()
                    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    let name = "\(state)-\(Int(size.width))-\(night ? "night" : "day").png"
                    try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name))
                    window.contentView = nil
                }
                director.close()
                _ = await running.value
            }
        }
    }

    @MainActor
    static func runIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        if let at = arguments.firstIndex(of: "--show-live"), arguments.count > at + 2 {
            finish { try await live(question: arguments[at + 1], folder: URL(fileURLWithPath: arguments[at + 2])) }
            return true
        }
        if let at = arguments.firstIndex(of: "--show-panel"), arguments.count > at + 1 {
            finish { try await panels(folder: URL(fileURLWithPath: arguments[at + 1])) }
            return true
        }
        return false
    }

    @MainActor
    private static func finish(_ work: @escaping @MainActor () async throws -> Void) {
        Task { @MainActor in
            do {
                try await work()
                exit(0)
            } catch {
                fputs("show debug run: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        }
    }
}
#endif

import AppKit
import Foundation
import ZeusCore

/// `Zeus --show-render <question> <folder> [--live] [--reply <file>]`: plays a show offscreen on a
/// virtual clock and writes one picture per beat in day and night, a contact sheet of each, and a cue
/// log. No window and no audio. No network unless `--live` asks for the signed-in engines; `--reply`
/// replays a saved model reply.
enum ShowRenderHarness {
    struct Report {
        var beats = 0
        var title = ""
        var firstInkMs = 0
        var firstWordMs = 0
    }

    enum Failure: Error, LocalizedError {
        case noShow(String)
        var errorDescription: String? {
            switch self {
            case .noShow(let reason): reason
            }
        }
    }

    private static let widths = [760.0, 1180.0]

    /// A voice that records when each line was asked for and "speaks" at 2.6 words a second.
    @MainActor
    final class SilentVoice: LineSpeaking {
        var clock: () -> TimeInterval = { 0 }
        private var until: TimeInterval = 0
        private var pending: (@MainActor () -> Void)?
        var firstLine: ContinuousClock.Instant?
        var engineDescription: String { "silent" }
        var isSpeaking: Bool { pending != nil || clock() < until }
        func speak(_ text: String, onStart: (@MainActor () -> Void)?) {
            if firstLine == nil { firstLine = .now }
            until = clock() + VisualizeLessonTiming.mutedSpeechDuration(forText: text)
            pending = onStart
        }
        func start() {
            let run = pending
            pending = nil
            run?()
        }
        func stop() {
            pending = nil
            until = 0
        }
    }

    @MainActor
    final class NoStage: ShowStaging {
        func present(_ director: ShowDirector) {}
        func dismiss() {}
    }

    @MainActor
    final class VirtualClock { var now: TimeInterval = 0 }

    @MainActor
    static func render(question: String, folder: URL, engines: [any SceneAuthoring],
                       trace: SceneTracer? = nil) async throws -> Report {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let clock = VirtualClock()
        let voice = SilentVoice()
        voice.clock = { clock.now }
        let director = ShowDirector(environment: ShowDirector.Environment(
            now: { clock.now }, stage: NoStage(), engines: { engines }, speaksReplies: { true },
            reduceMotion: { false }, makeSpeaker: { _ in voice }, heartbeat: false, trace: trace))
        var intent = ShowIntentClassifier.classify(question, active: nil)
            ?? ShowIntent(verb: .explain, stage: .board, topic: question, confidence: 1)
        intent.stage = .board

        let began = ContinuousClock.now
        func since(_ instant: ContinuousClock.Instant) -> Int {
            let parts = (instant - began).components
            return Int(parts.seconds) * 1000 + Int(parts.attoseconds / 1_000_000_000_000_000)
        }
        var report = Report()
        let outcome = await director.run(intent, turn: UUID(), speaker: voice)
        guard outcome == .played else {
            if case .failed(let reason) = outcome { throw Failure.noShow(reason) }
            throw Failure.noShow("Fewer than three good beats, so no picture was made.")
        }
        // The title is inked as the sheet appears; the first beat's marks exist once the scene is in.
        report.firstInkMs = since(.now)
        report.firstWordMs = voice.firstLine.map(since) ?? 0
        while director.isAuthoring { try await Task.sleep(for: .milliseconds(20)) }

        report.beats = director.beatCount
        report.title = director.title
        guard let drawing = director.drawing else { throw Failure.noShow("Nothing was drawn.") }
        let language = director.language
        var log = "question: \(question)\nlanguage: \(language)\ntitle: \(director.title)\n"
        log += "first ink ms: \(report.firstInkMs)\nfirst word ms (line handed to the voice): \(report.firstWordMs)\n"

        var seen = -1
        for _ in 0..<100_000 where director.phase == .playing || director.phase == .drafting {
            voice.start()
            if director.beatIndex != seen {
                seen = director.beatIndex
                log += String(format: "beat %d at %.1f s: %@\n", seen + 1, clock.now, director.caption)
            }
            clock.now += 0.1
            director.tick()
        }
        log += String(format: "finished at %.1f s\n", clock.now)

        var frameTimes: [Double] = []
        for theme in [BoardTheme.day, .night] {
            var sheets: [CGImage] = []
            for beat in 0..<report.beats {
                for width in widths {
                    let started = ContinuousClock.now
                    let options = BoardRenderOptions(language: language, nib: .hidden)
                    guard let image = BoardRenderer.image(drawing, at: .end(ofBeat: beat), theme: theme,
                                                          scale: width / drawing.size.width, options: options),
                          let data = BoardRenderer.png(image) else { throw Failure.noShow("A frame could not be drawn.") }
                    let parts = (ContinuousClock.now - started).components
                    frameTimes.append(Double(parts.attoseconds) / 1e15 + Double(parts.seconds) * 1000)
                    let suffix = width == widths[0] ? "-760" : ""
                    if width == widths[1] { sheets.append(image) }
                    if width == widths[1] || theme.id == .day && beat == report.beats - 1 {
                        let name = width == widths[1] ? "beat-\(beat + 1)-\(theme.id.rawValue).png" : "last\(suffix).png"
                        try data.write(to: folder.appendingPathComponent(name))
                    }
                }
            }
            try contact(sheets).write(to: folder.appendingPathComponent("contact-\(theme.id.rawValue).png"))
        }
        let sorted = frameTimes.sorted()
        log += String(format: "frame draw with PNG ms: median %.1f, worst %.1f\n", sorted[sorted.count / 2], sorted.last ?? 0)
        try Data(log.utf8).write(to: folder.appendingPathComponent("cues.txt"))
        director.close()
        return report
    }

    /// Two columns, one cell per beat.
    private static func contact(_ images: [CGImage]) throws -> Data {
        guard let first = images.first else { throw Failure.noShow("No frames.") }
        let cell = CGSize(width: first.width / 2, height: first.height / 2)
        let gap = 12.0
        let rows = (images.count + 1) / 2
        let size = CGSize(width: cell.width * 2 + gap, height: cell.height * Double(rows) + gap * Double(rows - 1))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure.noShow("No contact sheet.") }
        for (index, image) in images.enumerated() {
            let x = Double(index % 2) * (cell.width + gap)
            let y = size.height - cell.height - Double(index / 2) * (cell.height + gap)
            context.draw(image, in: CGRect(x: x, y: y, width: cell.width, height: cell.height))
        }
        guard let sheet = context.makeImage(), let data = BoardRenderer.png(sheet) else {
            throw Failure.noShow("No contact sheet.")
        }
        return data
    }

    /// Replays a saved reply as if an engine had streamed it.
    private struct SavedReply: SceneAuthoring {
        let text: String
        var name: String { "saved" }
        func stream(_ parts: ShowPromptParts, turn: UUID) -> AsyncThrowingStream<String, Error> {
            AsyncThrowingStream { continuation in
                continuation.yield(text)
                continuation.finish()
            }
        }
        func cancel(turn: UUID) async {}
    }

    /// Returns false when the process was not started with `--show-render`.
    @MainActor
    static func runIfRequested() -> Bool {
        #if DEBUG
        if ShowDebugRuns.runIfRequested() { return true }
        #endif
        let arguments = CommandLine.arguments
        guard let at = arguments.firstIndex(of: "--show-render") else { return false }
        guard arguments.count > at + 2 else {
            fputs("usage: --show-render <question> <folder> [--live] [--reply <file>]\n", stderr)
            exit(64)
        }
        var engines: [any SceneAuthoring] = []
        if let reply = arguments.firstIndex(of: "--reply"), arguments.count > reply + 1,
           let text = try? String(contentsOfFile: arguments[reply + 1], encoding: .utf8) {
            engines = [SavedReply(text: text)]
        }
        let live = arguments.contains("--live")
        Task { @MainActor in
            do {
                if live { engines = ShowDirector.signedInEngines() }
                let report = try await render(question: arguments[at + 1], folder: URL(fileURLWithPath: arguments[at + 2]),
                                              engines: engines)
                print("show: \(report.beats) beats, first ink \(report.firstInkMs) ms, first word \(report.firstWordMs) ms")
                exit(0)
            } catch {
                fputs("show-render: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        }
        return true
    }
}

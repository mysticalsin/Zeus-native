import Foundation
import ZeusCore

/// Collects the stage times of the voice turn in flight and writes one `[ZEUS] voice-latency ...` line when
/// it ends (also appended to voice.log, which `scripts/voice-latency.sh` reads). The line holds numbers and
/// engine names only: no transcript, no answer text, no key.
@MainActor
final class VoiceLatency {
    #if DEBUG
    /// A test that measures a turn gives itself a recorder of its own. Other suites run voice turns in the same
    /// process, and a turn that ends closes whatever trace is open in the one they share.
    @TaskLocal static var isolated: VoiceLatency?
    private static let process = VoiceLatency()
    static var shared: VoiceLatency { isolated ?? process }
    #else
    static let shared = VoiceLatency()
    #endif

    private var trace: VoiceLatencyTrace?
    private var origin: ContinuousClock.Instant?
    private var watchdog: Task<Void, Never>?
    /// The most recent finished turn, for the Settings "Test voice" panel and tests.
    private(set) var last: VoiceLatencyTrace?
    /// The Desktop Copilot round now running. Desktop marks also land in this round's slot.
    private var currentRound = 0
    /// The turn a running desktop task belongs to. A typed or bar run sets it to the trace it began, so once a
    /// newer turn replaces that trace, the run's late marks are dropped instead of landing on the newer turn.
    /// Nil (a voice turn's own run, or no run) means every mark goes to whichever trace is active.
    @TaskLocal static var scopedTurn: String?

    #if DEBUG
    /// Test seams, compiled out of release builds. The bench drives the trace from a fake clock and reads the
    /// finished line without writing to the user's voice.log.
    var elapsedMsOverride: (@MainActor () -> Int)?
    var emitOverride: ((String) -> Void)?
    #endif

    private func elapsedMs() -> Int {
        #if DEBUG
        if let elapsedMsOverride { return elapsedMsOverride() }
        #endif
        guard let origin else { return 0 }
        let d = ContinuousClock.now - origin
        return max(0, Int(d.components.seconds) * 1000 + Int(d.components.attoseconds / 1_000_000_000_000_000))
    }

    /// Key-up (or the transcript, for a wake or typed turn) is time zero. An unfinished earlier trace is written
    /// first. Returns the new turn's ID, which a caller that owns the turn passes to `finish(turn:)`.
    @discardableResult
    func begin(at instant: ContinuousClock.Instant = .now) -> String {
        finish()
        let started = VoiceLatencyTrace()
        trace = started
        origin = instant
        currentRound = 0
        return started.turnID
    }

    var isActive: Bool { trace != nil }

    /// True when the caller's scope (if it has one) is the turn now being timed.
    private var scopeMatchesActiveTurn: Bool {
        guard let scoped = Self.scopedTurn else { return true }
        return scoped == trace?.turnID
    }

    func mark(_ stage: VoiceStage) {
        guard trace != nil, scopeMatchesActiveTurn else { return }
        let now = elapsedMs()
        if stage.isDesktop {
            trace?.mark(stage, atMs: now, round: currentRound)
        } else {
            trace?.mark(stage, atMs: now)
        }
    }

    /// Marks `stage` as it happened `msAgo` milliseconds before now. A stop is acknowledged on another thread
    /// and reported to the main actor later; the mark keeps the moment it happened, not the moment it arrived.
    func mark(_ stage: VoiceStage, msAgo: Double) {
        guard trace != nil, scopeMatchesActiveTurn else { return }
        let now = max(0, elapsedMs() - Int(max(0, msAgo).rounded()))
        if stage.isDesktop {
            trace?.mark(stage, atMs: now, round: currentRound)
        } else {
            trace?.mark(stage, atMs: now)
        }
    }

    /// A new observe, act, verify round of a multi-step desktop run starts.
    func setRound(_ round: Int) {
        guard trace != nil, scopeMatchesActiveTurn else { return }
        currentRound = round
    }

    func setBrain(engine: String, model: String) {
        trace?.brainEngine = engine
        trace?.model = model
    }

    func setSpeech(engine: String, voice: String, model: String?, reason: String, effectPercent: Int) {
        guard trace?.ttsEngine == "-" else { return }
        trace?.ttsEngine = model.map { "\(engine)/\($0)" } ?? engine
        trace?.voice = voice
        trace?.reason = reason
        trace?.effectPercent = effectPercent
    }

    /// The reply was handed over; the turn ends when the speaker goes quiet, or after 45 s at the latest.
    func finishWhenQuiet(isSpeaking: @escaping @MainActor () -> Bool) {
        watchdog?.cancel()
        let started = ContinuousClock.now
        watchdog = Task { @MainActor [weak self] in
            while isSpeaking(), ContinuousClock.now - started < .seconds(45), !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    /// Ends `turn` only if it is still the turn being timed. A run that began its own trace uses this, so a
    /// voice turn that started in the meantime is never closed by it.
    func finish(turn: String) {
        guard trace?.turnID == turn else { return }
        finish()
    }

    /// A stop was asked for. Counts only while a desktop run is active, so a spoken "stop" with nothing
    /// running does not turn a plain voice turn into a desktop line.
    func markStopRequested(desktopRunActive: Bool, msAgo: Double = 0) {
        guard desktopRunActive else { return }
        mark(.stopRequested, msAgo: msAgo)
    }

    /// The stop finished cancelling the run. Same rule as `markStopRequested`.
    func markStopAcknowledged(desktopRunActive: Bool, msAgo: Double = 0) {
        guard desktopRunActive else { return }
        mark(.stopAck, msAgo: msAgo)
    }

    func finish() {
        watchdog?.cancel()
        watchdog = nil
        guard var finished = trace else { return }
        trace = nil
        finished.mark(.turnEnd, atMs: elapsedMs())
        origin = nil
        last = finished
        // Turns that never reached the speaker (an instant action, an error) have nothing to time, unless
        // they ran a desktop action: those have the desktop stages to report.
        guard finished.ms(.requestSent) != nil || finished.ms(.firstAudio) != nil || finished.hasDesktopMarks else { return }
        let detail = finished.logDetail
        #if DEBUG
        if let emitOverride {
            emitOverride(detail)
            return
        }
        #endif
        NSLog("[ZEUS] voice-latency %@", detail)
        VoiceLog.log("voice-latency", detail, mirror: false)
    }
}

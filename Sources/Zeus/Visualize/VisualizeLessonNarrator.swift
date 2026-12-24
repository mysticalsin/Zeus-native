import Foundation
import ZeusCore

/// The clock the narrator waits on. The real one sleeps; tests use a virtual one so a whole lesson
/// runs instantly and every timestamp is exact.
@MainActor
protocol VisualizeLessonClock: AnyObject {
    var now: TimeInterval { get }
    func sleep(for seconds: TimeInterval) async
}

@MainActor
final class SystemLessonClock: VisualizeLessonClock {
    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func sleep(for seconds: TimeInterval) async {
        try? await Task.sleep(for: .seconds(max(0, seconds)))
    }
}

/// Runs the commands of the pure `VisualizeLessonPlan` against the real world: the scene (through
/// `Hooks`), the voice (`LineSpeaking`) and a clock. It owns no lesson rules; the order of a lesson,
/// the 120 ms scene lead and the token guard all come from the plan.
@MainActor
final class VisualizeLessonNarrator {
    struct Beat: Equatable {
        var narration: String
        var labels: [VisualizeCalloutSpec]
    }

    struct Hooks {
        var seekBeat: (Int) -> Void
        var revealLabel: (_ beat: Int, _ label: VisualizeCalloutSpec) -> Void
        var clearLabels: () -> Void
        var pauseStage: () -> Void
        var finished: () -> Void
    }

    /// A line that never reports audio start (muted, engine failed) is treated as started after this long.
    static let audioStartTimeoutSeconds: TimeInterval = 8
    private static let finishPollSeconds: TimeInterval = 0.1

    private let speaker: any LineSpeaking
    private let clock: any VisualizeLessonClock
    private let hooks: Hooks
    private var plan = VisualizeLessonPlan()
    private var speechTask: Task<Void, Never>?
    private var labelTasks: [Task<Void, Never>] = []

    private(set) var beats: [Beat] = []
    /// Beats the plan asked to download early. The speech layer has no prefetch, so this is the gap
    /// the preview report measures.
    private(set) var prefetchRequests: [Int] = []

    init(speaker: any LineSpeaking, clock: any VisualizeLessonClock, hooks: Hooks) {
        self.speaker = speaker
        self.clock = clock
        self.hooks = hooks
    }

    // MARK: Inputs

    func start(introText: String?) { send(.start(introText: introText)) }
    func stageReady() { send(.stageReady) }
    func stageFailed() { send(.stageFailed) }
    func endBeatStream() { send(.beatStreamEnded) }
    func pause() { send(.userPaused) }
    func resume() { send(.userResumed) }
    func selectBeat(_ beat: Int) { send(.userSelectedBeat(beat)) }

    func appendBeats(_ newBeats: [Beat]) {
        guard !newBeats.isEmpty else { return }
        beats.append(contentsOf: newBeats)
        send(.beatsAppended(count: newBeats.count))
    }

    func close() {
        send(.lessonClosed)
        cancelPendingWork()
    }

    private func send(_ input: VisualizeLessonInput) {
        execute(plan.handle(input))
    }

    // MARK: Commands

    private func execute(_ commands: [VisualizeLessonCommand]) {
        var sawSeek = false
        for command in commands {
            switch command {
            case .speakIntro(let text, let token):
                runSpeech(text: text, token: token, beat: nil, sceneLead: 0)
            case .seekBeat(let beat):
                // The previous beat's labels and speech belong to the past.
                cancelPendingWork()
                hooks.clearLabels()
                hooks.seekBeat(beat)
                sawSeek = true
            case .prefetch(let beat):
                prefetchRequests.append(beat)
            case .speak(let beat, let token):
                guard beats.indices.contains(beat) else { continue }
                runSpeech(
                    text: beats[beat].narration,
                    token: token,
                    beat: beat,
                    sceneLead: sawSeek ? VisualizeLessonPlan.sceneLeadSeconds : 0
                )
            case .stopSpeech:
                cancelPendingWork()
                speaker.stop()
                hooks.clearLabels()
            case .pauseStage:
                hooks.pauseStage()
            case .finished:
                hooks.finished()
            }
        }
    }

    private func cancelPendingWork() {
        speechTask?.cancel()
        speechTask = nil
        labelTasks.forEach { $0.cancel() }
        labelTasks.removeAll()
    }

    /// Everything one spoken line needs after its audio starts.
    @MainActor
    private final class SpeechProbe {
        var hasStarted = false
        private var labelsBegun = false
        var beginLabels: (@MainActor () -> Void)?

        func markStarted() {
            guard !hasStarted else { return }
            hasStarted = true
            beginLabelsOnce()
        }

        /// Labels start when audio starts, or when the wait for audio gives up (muted output).
        func beginLabelsOnce() {
            guard !labelsBegun else { return }
            labelsBegun = true
            beginLabels?()
        }
    }

    private func runSpeech(text: String, token: Int, beat: Int?, sceneLead: TimeInterval) {
        speechTask?.cancel()
        speechTask = Task { @MainActor [weak self] in
            guard let self else { return }
            // The scene moves 120 ms before the words so the picture is there when they land.
            if sceneLead > 0 { await self.clock.sleep(for: sceneLead) }
            guard !Task.isCancelled else { return }

            let probe = SpeechProbe()
            var cueRevealsByID: [String: VisualizeCalloutSpec] = [:]
            if let beat {
                probe.beginLabels = { [weak self] in
                    guard let self else { return }
                    cueRevealsByID = self.scheduleLabelReveals(beat: beat, narration: text)
                }
            }
            let issuedAt = self.clock.now
            self.speaker.speak(text, onStart: { probe.markStarted() })

            var consecutiveSilentPolls = 0
            var revealedCueIDs: Set<String> = []
            while !Task.isCancelled {
                await self.clock.sleep(for: Self.finishPollSeconds)
                guard !Task.isCancelled else { return }
                if !probe.hasStarted, self.clock.now - issuedAt >= Self.audioStartTimeoutSeconds {
                    // No audio ever started (muted): do not mark the line started. Labels fall back to
                    // timers, any label waiting on a speech cue that will never come shows now, and the
                    // muted wait below keeps the line up for the time it would take to say it.
                    probe.beginLabelsOnce()
                    if let beat {
                        for (cueID, label) in cueRevealsByID where revealedCueIDs.insert(cueID).inserted {
                            self.hooks.revealLabel(beat, label)
                        }
                    }
                    break
                }
                if let beat, !cueRevealsByID.isEmpty {
                    for onset in self.speaker.sampleSpeechCues().onsets {
                        guard let label = cueRevealsByID[onset.id], revealedCueIDs.insert(onset.id).inserted else { continue }
                        self.hooks.revealLabel(beat, label)
                    }
                }
                if probe.hasStarted, !self.speaker.isSpeaking {
                    consecutiveSilentPolls += 1
                    if consecutiveSilentPolls >= 2 { break }
                } else {
                    consecutiveSilentPolls = 0
                }
            }
            guard !Task.isCancelled else { return }
            if !probe.hasStarted {
                // No audio ever played (muted): keep the line up for the time it would take to say it.
                await self.clock.sleep(for: VisualizeLessonTiming.mutedSpeechDuration(forText: text))
                guard !Task.isCancelled else { return }
            }
            self.send(.beatSpeechFinished(token: token))
        }
    }

    /// Reveals each of the beat's labels as the voice says its part. On a speaker that drives the
    /// speech clock the reveals are cues on that clock (the poll loop fires them); otherwise they are
    /// timers on the lesson clock. Returns the cue ids that are waiting on the speech clock.
    private func scheduleLabelReveals(beat: Int, narration: String) -> [String: VisualizeCalloutSpec] {
        let labels = Array(beats[beat].labels.prefix(2))
        guard !labels.isEmpty else { return [:] }
        let offsets = VisualizeLessonTiming.labelRevealOffsets(narration: narration, labels: labels, speechDuration: nil)
        var cuesWaiting: [String: VisualizeCalloutSpec] = [:]
        for (index, label) in labels.enumerated() {
            let offset = offsets[index]
            if speaker.drivesSpeechClock {
                let cueID = "lesson-label-\(beat)-\(index)"
                let receipt = speaker.scheduleCue(at: .media(offset), id: cueID, duration: SpeechCueMotion.proposedStroke, persistence: .turn, kind: .reveal)
                if case .rejected = receipt.status {} else {
                    cuesWaiting[cueID] = label
                    continue
                }
            }
            if offset <= 0 {
                hooks.revealLabel(beat, label)
                continue
            }
            labelTasks.append(Task { @MainActor [weak self] in
                guard let self else { return }
                await self.clock.sleep(for: offset)
                guard !Task.isCancelled else { return }
                self.hooks.revealLabel(beat, label)
            })
        }
        return cuesWaiting
    }
}

import AppKit
import Foundation
import ZeusCore

/// Drives live HeyClicky-style animated whiteboard explanations on `WhiteboardGlassOverlay`
/// synchronized with Zeus's voice playback (`Speaker`).
///
/// Each beat's marks draw stroke-by-stroke via `WhiteboardMotion` as Zeus begins speaking that
/// sentence (or on a paced silent cadence when `speak == false`). Empty glass stays click-through,
/// user persistent marks remain untouched, and Esc or a new turn clears only turn-scoped marks.
@MainActor
final class WhiteboardExplainPresenter {
    static let shared = WhiteboardExplainPresenter()

    private var activeGeneration: UInt64 = 0
    private var activeDisplay: WhiteboardDisplayFrame?
    private var silentTask: Task<Void, Never>?
    private var fallbackTask: Task<Void, Never>?
    private var nextZ = 10
    private var revealedBeats: Set<Int> = []
    private var isActive = false

    private init() {}

    var hasActiveSession: Bool { isActive }

    /// Opens the glass whiteboard for a new streaming visual explanation session.
    @discardableResult
    func beginSession(title: String) -> UInt64 {
        stop(hideIfEmpty: false)
        activeGeneration &+= 1
        nextZ = 10
        revealedBeats.removeAll()
        isActive = true
        activeDisplay = WhiteboardGlassOverlay.shared.beginExplanation(title: title)
        return activeGeneration
    }

    func updateTitle(_ title: String, generation: UInt64) {
        guard generation == activeGeneration, isActive else { return }
        WhiteboardGlassOverlay.shared.updateExplanationTitle(title)
    }

    /// Queues one streaming beat: speaks `beat.say` through `speaker` when `speak == true` and
    /// triggers the beat's animated whiteboard strokes the moment its speech starts.
    /// Beat 0 draws immediately so the pen is already moving as the first words land.
    func enqueueBeat(
        _ beat: WhiteboardExplainProtocol.Beat,
        beatIndex: Int,
        generation: UInt64,
        speaker: any LineSpeaking,
        buddy: BuddyController,
        speak: Bool
    ) {
        guard generation == activeGeneration, isActive else { return }
        let overlay = WhiteboardGlassOverlay.shared
        let display = activeDisplay ?? overlay.beginExplanation(title: beat.title ?? "Visual explanation")
        guard let display else { return }
        activeDisplay = display

        let projected = WhiteboardExplainProtocol.buildMarks(
            for: beat,
            beatIndex: beatIndex,
            display: display,
            startingZ: nextZ
        )
        nextZ += max(projected.count, 1)

        if beatIndex == 0 {
            reveal(projected, beatIndex: beatIndex, generation: generation)
        }

        if speak {
            let spokenLine = VoiceTurnController.voiced(beat.say)
            let caption = beat.say
            speaker.speak(spokenLine, onStart: { [weak self] in
                guard let self, generation == self.activeGeneration else { return }
                self.reveal(projected, beatIndex: beatIndex, generation: generation)
                buddy.showCaption(caption)
            })
        } else if beatIndex > 0 {
            // Silent/CLI mode: stagger later beats cleanly so the full diagram animates step by step.
            let delayMs = beatIndex * 1100
            let prev = silentTask
            silentTask = Task { @MainActor [weak self] in
                _ = await prev?.value
                try? await Task.sleep(for: .milliseconds(delayMs == 0 ? 0 : 1100))
                guard let self, !Task.isCancelled, generation == self.activeGeneration else { return }
                self.reveal(projected, beatIndex: beatIndex, generation: generation)
            }
        }
    }

    /// Watches `speaker.isSpeaking` after streaming ends: once speech finishes (or if TTS fails
    /// silently without firing `onStart`), reveals any unrevealed beats so the full diagram appears.
    func scheduleFallbackReveal(
        beats: [WhiteboardExplainProtocol.Beat],
        generation: UInt64,
        speaker: any LineSpeaking
    ) {
        guard generation == activeGeneration, isActive, beats.count > revealedBeats.count else { return }
        fallbackTask?.cancel()
        fallbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            for _ in 0..<240 {
                guard let self, !Task.isCancelled, generation == self.activeGeneration, self.isActive else { return }
                if self.revealedBeats.count >= beats.count { return }
                if !speaker.isSpeaking { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard let self, !Task.isCancelled, generation == self.activeGeneration, self.isActive else { return }
            self.ensureAllRevealed(beats: beats, generation: generation)
        }
    }

    /// Ensures any beat whose `onStart` never fired (for example, TTS fallback) is still drawn cleanly.
    func ensureAllRevealed(
        beats: [WhiteboardExplainProtocol.Beat],
        generation: UInt64
    ) {
        guard generation == activeGeneration, isActive, let display = activeDisplay else { return }
        for (index, beat) in beats.enumerated() where !revealedBeats.contains(index) {
            let projected = WhiteboardExplainProtocol.buildMarks(
                for: beat,
                beatIndex: index,
                display: display,
                startingZ: nextZ
            )
            nextZ += max(projected.count, 1)
            reveal(projected, beatIndex: index, generation: generation)
        }
    }

    /// Cancels active timers and clears turn-scoped assistant marks.
    func stop(hideIfEmpty: Bool = true) {
        activeGeneration &+= 1
        silentTask?.cancel()
        silentTask = nil
        fallbackTask?.cancel()
        fallbackTask = nil
        revealedBeats.removeAll()
        if isActive {
            isActive = false
            activeDisplay = nil
            WhiteboardGlassOverlay.shared.endExplanation(hideIfEmpty: hideIfEmpty)
        }
    }

    private func reveal(
        _ projected: [WhiteboardExplainProtocol.ProjectedMark],
        beatIndex: Int,
        generation: UInt64
    ) {
        guard generation == activeGeneration, isActive else { return }
        guard revealedBeats.insert(beatIndex).inserted else { return }
        guard !projected.isEmpty else { return }
        let overlay = WhiteboardGlassOverlay.shared
        let nowMs = overlay.currentPlayheadMs
        let staggerMs = Motion.reduced ? 0.0 : 150.0
        var marks: [WhiteboardMark] = []
        var cues: [WhiteboardCue] = []
        for (offset, item) in projected.enumerated() {
            marks.append(item.mark)
            let startMs = nowMs + Double(offset) * staggerMs
            cues.append(WhiteboardCue(
                id: "explain-cue-\(beatIndex)-\(offset)-\(item.mark.id)",
                markID: item.mark.id,
                atMs: startMs,
                durationMs: item.revealMs,
                easing: .easeInOut,
                kind: .reveal
            ))
            if item.pulse && !Motion.reduced {
                cues.append(WhiteboardCue(
                    id: "explain-pulse-\(beatIndex)-\(offset)-\(item.mark.id)",
                    markID: item.mark.id,
                    atMs: startMs + item.revealMs + 80,
                    durationMs: 420,
                    easing: .easeInOut,
                    kind: .pulse
                ))
            }
        }
        overlay.revealExplanationMarks(marks, cues: cues)
    }
}

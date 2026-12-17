import Observation
import SwiftUI
import ZeusCore

/// Drives an enrolment the owner started: three clips, each read aloud, then the print is saved on this Mac. The model
/// download (about 150 MB, shared with Speaker recognition) and the microphone are both reached only from here.
@MainActor
@Observable
final class VoiceEnrollmentController {
    static let shared = VoiceEnrollmentController(gate: .shared)

    enum Phase: Equatable {
        case idle
        /// Fetching the model, if it was not on disk.
        case preparing
        case reading(index: Int, of: Int, line: String)
        case recording(index: Int, of: Int, line: String)
        case judging
        case done
        case failed(String)

        var isActive: Bool {
            switch self {
            case .preparing, .reading, .recording, .judging: true
            case .idle, .done, .failed: false
            }
        }
    }

    /// A clip is stopped for the owner after this long, in case they forget.
    static let clipLimit: Duration = .seconds(10)

    private(set) var phase = Phase.idle
    /// A line under the prompt, for a clip that was refused.
    private(set) var hint: String?

    @ObservationIgnored private let gate: VoiceIDGate
    @ObservationIgnored private let recorder: any VoiceClipRecorder
    @ObservationIgnored private let embedder: VoiceIDGate.EmbedderProvider
    @ObservationIgnored private let ensureModel: @MainActor () async throws -> Void
    @ObservationIgnored private var plan = VoiceEnrollmentPlan()
    @ObservationIgnored private var limitTask: Task<Void, Never>?
    @ObservationIgnored private var model: (any VoiceEmbedder)?

    init(gate: VoiceIDGate, recorder: any VoiceClipRecorder = MicClipRecorder(),
         embedder: @escaping VoiceIDGate.EmbedderProvider = { await VoiceEmbedderLoader.loadIfDownloaded() },
         ensureModel: @escaping @MainActor () async throws -> Void = { try await VoiceEmbedderLoader.downloadModel() }) {
        self.gate = gate
        self.recorder = recorder
        self.embedder = embedder
        self.ensureModel = ensureModel
    }

    /// The owner pressed Enroll. Downloads the model if it is not on disk, then asks for the first line.
    func start() async {
        guard !phase.isActive else { return }
        plan = VoiceEnrollmentPlan()
        hint = nil
        phase = .preparing
        model = await embedder()
        if model == nil {
            do {
                try await ensureModel()
            } catch {
                phase = .failed("The voice model did not download. Try again when you are online.")
                return
            }
            model = await embedder()
        }
        guard model != nil else {
            phase = .failed("The voice model could not be loaded.")
            return
        }
        showStep()
    }

    private func showStep() {
        switch plan.step {
        case .read(let index, let total, let line): phase = .reading(index: index, of: total, line: line)
        case .complete: phase = .done
        }
    }

    /// The owner pressed Record for the line on screen.
    func startClip() async {
        guard case .reading(let index, let total, let line) = phase else { return }
        do {
            try recorder.start()
        } catch {
            hint = (error as? VoiceClipRecorderError) == .notAllowed
                ? "Allow the microphone for Zeus in System Settings, then try again."
                : "The microphone did not start. Check the input and try again."
            return
        }
        hint = nil
        phase = .recording(index: index, of: total, line: line)
        limitTask?.cancel()
        limitTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.clipLimit)
            guard !Task.isCancelled else { return }
            await self?.finishClip()
        }
    }

    /// The owner pressed Done (or the limit ran out). Judges the clip and either moves on or asks again.
    func finishClip() async {
        guard case .recording = phase else { return }
        limitTask?.cancel()
        limitTask = nil
        let clip = recorder.stop()
        phase = .judging
        guard let model else { phase = .failed("The voice model could not be loaded."); return }
        let embedding: [Float]? = await Task.detached(priority: .userInitiated) {
            guard SpeechSeconds.seconds(samples: clip) >= SpeechSeconds.minimum else { return nil }
            return try? model.embedding(samples: clip)
        }.value
        switch plan.offer(samples: clip, embedding: embedding) {
        case .accepted:
            hint = nil
            if let print = plan.finish() {
                if gate.enrolled(print) { phase = .done } else { phase = .failed("The voiceprint could not be saved on this Mac.") }
            } else {
                showStep()
            }
        case .tooShort:
            hint = "That was too quiet or too short. Read the line again."
            showStep()
        case .unreadable:
            hint = "Zeus could not read that clip. Read the line again."
            showStep()
        case .alreadyComplete:
            showStep()
        }
    }

    /// Stops an enrolment in progress. A print saved earlier stays.
    func cancel() {
        limitTask?.cancel()
        limitTask = nil
        _ = recorder.stop()
        plan = VoiceEnrollmentPlan()
        hint = nil
        phase = .idle
    }

    /// Back to a plain card after a finished or failed run has been shown.
    func dismiss() {
        guard !phase.isActive else { return }
        hint = nil
        phase = .idle
    }
}

/// The rows an enrolment shows inside the Voice ID card: which clip, the line to read, and one button.
struct VoiceEnrollmentView: View {
    let phase: VoiceEnrollmentController.Phase
    let hint: String?
    var record: () -> Void = {}
    var done: () -> Void = {}
    var cancel: () -> Void = {}

    var body: some View {
        switch phase {
        case .reading(let index, let total, let line):
            prompt(index: index, total: total, line: line, recording: false)
        case .recording(let index, let total, let line):
            prompt(index: index, total: total, line: line, recording: true)
        case .preparing:
            GSRow(symbol: "arrow.down.circle", title: "Getting the voice model ready", text: "This happens once, on this Mac.") {
                Button("Cancel", action: cancel).buttonStyle(GSButtonStyle())
            }
        case .judging:
            GSRow(symbol: "waveform", title: "Listening back to that clip")
        case .failed(let message):
            GSInfo(text: message)
        case .idle, .done:
            EmptyView()
        }
    }

    @ViewBuilder
    private func prompt(index: Int, total: Int, line: String, recording: Bool) -> some View {
        GSRow(symbol: recording ? "waveform" : "text.quote", title: "Clip \(index + 1) of \(total)", text: "Read aloud: \u{201C}\(line)\u{201D}") {
            HStack(spacing: 8) {
                if recording {
                    Button("Done", action: done).buttonStyle(GSButtonStyle())
                } else {
                    Button("Record", action: record).buttonStyle(GSButtonStyle())
                }
                Button("Cancel", action: cancel).buttonStyle(GSButtonStyle())
            }
        }
        if let hint { GSInfo(text: hint) }
    }
}

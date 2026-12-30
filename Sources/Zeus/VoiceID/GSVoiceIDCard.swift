import SwiftUI
import ZeusCore

/// What the Voice ID card shows, as plain values. Built from the switch, whether a voice is enrolled and where the
/// enrolment is, so the view holds no rules.
struct VoiceIDCardModel: Equatable {
    let statusWord: String
    let statusSymbol: String
    let statusOK: Bool
    let enrollTitle: String
    /// Enroll is available only while the switch is on and no enrolment is running.
    let enrollEnabled: Bool
    let canForget: Bool
    /// Shown before the first enrolment: the one-time model download.
    let modelNote: String?
    let explanation: String

    static let explanationText = "Voice ID is a filter, not a lock. Hey Zeus and a spoken yes then answer only to your voice. "
        + "When Zeus is not sure, a spoken yes waits for a click, and Hey Zeus still works. "
        + "While Voice ID is on, short spoken approvals need a click: a bare yes is too brief to judge. The voiceprint never leaves this Mac."

    static func make(
        isOn: Bool,
        enrolled: Bool,
        phase: VoiceEnrollmentController.Phase,
        modelReady: Bool,
        vaultUnreadable: Bool = false
    ) -> VoiceIDCardModel {
        let word: String
        let symbol: String
        var ok = false
        switch phase {
        case .preparing: (word, symbol) = ("Getting ready", "arrow.down.circle")
        case .reading, .recording, .judging: (word, symbol) = ("Enrolling", "waveform")
        case .failed: (word, symbol) = ("Could not enroll", "exclamationmark.triangle")
        case .idle, .done:
            if !isOn { (word, symbol) = ("Off", "person.wave.2") }
            else if enrolled { (word, symbol, ok) = ("Only your voice", "person.wave.2.fill", true) }
            else if vaultUnreadable { (word, symbol) = ("Voiceprint unreadable", "exclamationmark.triangle") }
            else { (word, symbol) = ("Not enrolled", "person.wave.2") }
        }
        return VoiceIDCardModel(
            statusWord: word, statusSymbol: symbol, statusOK: ok,
            enrollTitle: (enrolled || vaultUnreadable) ? "Enroll again" : "Enroll",
            enrollEnabled: isOn && !phase.isActive,
            canForget: (enrolled || vaultUnreadable) && !phase.isActive,
            modelNote: (!enrolled && !modelReady && isOn)
                ? "Enrolling fetches a voice model of about 150 MB, once, and keeps it on this Mac." : nil,
            explanation: explanationText)
    }
}

/// Settings: Voice ID. Off until the owner turns it on and enrolls. Enrol, re-enrol and forget live here.
struct GSVoiceIDCard: View {
    let model: VoiceIDCardModel
    let phase: VoiceEnrollmentController.Phase
    let hint: String?
    @Binding var isOn: Bool
    var enroll: () -> Void = {}
    var forget: () -> Void = {}
    var record: () -> Void = {}
    var done: () -> Void = {}
    var cancel: () -> Void = {}

    var body: some View {
        GSCard("Voice ID") {
            GSToggleRow(symbol: "person.wave.2", title: "Only my voice",
                        text: "Hey Zeus and spoken approvals answer to your voice.", detail: "Off until you turn it on.",
                        isOn: $isOn)
            GSDivider()
            GSRow(symbol: model.statusSymbol, title: "Status") {
                GSStatus(ok: model.statusOK, text: model.statusWord)
                    .accessibilityLabel("Voice ID: \(model.statusWord)")
            }
            VoiceEnrollmentView(phase: phase, hint: hint, record: record, done: done, cancel: cancel)
            GSDivider()
            GSRow(symbol: "plus.circle", title: model.enrollTitle, text: model.modelNote) {
                Button(model.enrollTitle, action: enroll)
                    .buttonStyle(GSButtonStyle())
                    .disabled(!model.enrollEnabled)
            }
            GSDivider()
            GSRow(symbol: "trash", title: "Forget my voice", text: "Deletes the voiceprint from this Mac.") {
                Button("Forget", action: forget)
                    .buttonStyle(GSButtonStyle())
                    .disabled(!model.canForget)
            }
            GSInfo(text: model.explanation)
        }
    }
}

/// The card on the Voice page, tied to the gate, the enrolment and the stored switch. Snapshots draw the fixed Off
/// card: they never touch the vault, the model or the microphone.
struct GSVoiceIDCardHost: View {
    private var gate: VoiceIDGate { .shared }
    private var enrollment: VoiceEnrollmentController { .shared }
    private var store: SettingsStore { .shared }

    var body: some View {
        if TopBarStyle.isSnapshot {
            GSVoiceIDCard(model: .make(isOn: false, enrolled: false, phase: .idle, modelReady: false), phase: .idle, hint: nil,
                          isOn: .constant(false))
        } else {
            let on = store.bool(VoiceIDSetting.id)
            GSVoiceIDCard(
                model: .make(
                    isOn: on,
                    enrolled: gate.voicePrint != nil,
                    phase: enrollment.phase,
                    modelReady: SpeakerModelStore.isDownloaded,
                    vaultUnreadable: gate.vaultUnreadable
                ),
                phase: enrollment.phase, hint: enrollment.hint,
                isOn: Binding(
                    get: { store.bool(VoiceIDSetting.id) },
                    set: { value in
                        store.set(VoiceIDSetting.id, value ? "true" : "false")
                        if !value { enrollment.cancel() }
                        gate.refresh()
                    }),
                enroll: {
                    Task { @MainActor in
                        // The microphone prompt belongs to the person who pressed Enroll, never to launch.
                        guard await VoicePermissions.ensureMicrophoneOnly() == .ready else { return }
                        await enrollment.start()
                    }
                },
                forget: { enrollment.cancel(); gate.forget() },
                record: { Task { await enrollment.startClip() } },
                done: { Task { await enrollment.finishClip() } },
                cancel: { enrollment.cancel() })
        }
    }
}

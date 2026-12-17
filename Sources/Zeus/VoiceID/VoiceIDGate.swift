import Foundation
import Observation
import ZeusCore

/// The one place the wake word and a spoken approval ask "is this the owner?". Voice ID is a filter, never an
/// authorisation:
///
/// - The wake word fails open. Only a clear mismatch is ignored. Off, nothing enrolled, no model on disk, too little
///   speech or a model that throws all let the wake word through, so a broken model never makes Zeus deaf.
/// - A spoken yes for a reviewed action fails closed. Once Voice ID is on and a voice is enrolled, only a match
///   resolves the card; mismatched, unjudged and failed all leave the card for a click.
///
/// It opens no microphone and downloads nothing. The voiceprint and the audio stay in memory or in the private vault
/// file, and neither is ever logged.
@MainActor
@Observable
final class VoiceIDGate {
    static let shared = VoiceIDGate()

    typealias EmbedderProvider = @MainActor () async -> (any VoiceEmbedder)?

    /// The wake verdict is good for the request spoken in the same breath, and not for a later one.
    static let wakeVerdictLifetime: TimeInterval = 30

    private(set) var voicePrint: VoicePrint?
    /// A damaged file: shown in Settings so the owner can enroll again. Treated as nothing enrolled.
    private(set) var vaultUnreadable = false

    @ObservationIgnored private let vault: VoicePrintVault
    @ObservationIgnored private let isEnabled: @MainActor () -> Bool
    @ObservationIgnored private let provider: EmbedderProvider
    @ObservationIgnored private let policy: VoiceIDPolicy
    @ObservationIgnored private var cachedEmbedder: (any VoiceEmbedder)?
    @ObservationIgnored private var wakeVerdict: (verdict: VoiceIDVerdict, at: Date)?

    init(vault: VoicePrintVault = VoicePrintVault(),
         isEnabled: @escaping @MainActor () -> Bool = { SettingsStore.shared.bool(VoiceIDSetting.id) },
         embedder: @escaping EmbedderProvider = { await VoiceEmbedderLoader.loadIfDownloaded() },
         policy: VoiceIDPolicy = VoiceIDPolicy()) {
        self.vault = vault
        self.isEnabled = isEnabled
        self.provider = embedder
        self.policy = policy
        refresh()
    }

    /// On, and a voice is enrolled. Anything else is "not in play" and changes nothing.
    var isActive: Bool { isEnabled() && voicePrint != nil }

    /// Re-reads the vault and the switch (a toggle, an enrolment, a forget). Warms the model when active, from disk
    /// only: this never downloads.
    func refresh() {
        switch vault.load() {
        case .empty: voicePrint = nil; vaultUnreadable = false
        case .print(let print): voicePrint = print; vaultUnreadable = false
        case .unreadable: voicePrint = nil; vaultUnreadable = true
        }
        VoiceIDAudioTap.setCollecting(isActive)
        if isActive, cachedEmbedder == nil {
            Task { @MainActor [weak self] in _ = await self?.resolveEmbedder() }
        }
    }

    /// Saves a new voiceprint (the enrolment finished). The switch is the owner's own and is not flipped here.
    @discardableResult
    func enrolled(_ print: VoicePrint) -> Bool {
        guard vault.save(print) else { return false }
        voicePrint = print
        vaultUnreadable = false
        wakeVerdict = nil
        VoiceIDAudioTap.setCollecting(isActive)
        return true
    }

    /// Wipes the voiceprint, the file, the loaded model and anything remembered about the last wake.
    @discardableResult
    func forget() -> Bool {
        let gone = vault.forget()
        voicePrint = nil
        vaultUnreadable = false
        cachedEmbedder = nil
        wakeVerdict = nil
        VoiceIDAudioTap.setCollecting(false)
        return gone
    }

    private func resolveEmbedder() async -> (any VoiceEmbedder)? {
        if let cachedEmbedder { return cachedEmbedder }
        let loaded = await provider()
        if cachedEmbedder == nil { cachedEmbedder = loaded }
        return cachedEmbedder
    }

    /// What Voice ID thinks of this audio. Never throws; every failure is `.unjudged`.
    func verdict(forAudio audio: [Float]?) async -> VoiceIDVerdict {
        guard isActive, let print = voicePrint, let audio, SpeechSeconds.seconds(samples: audio) >= SpeechSeconds.minimum,
              let embedder = await resolveEmbedder()
        else { return .unjudged }
        let policy = policy
        return await Task.detached(priority: .userInitiated) {
            policy.judge(samples: audio, print: print) { try embedder.embedding(samples: $0) }
        }.value
    }

    // MARK: Wake

    /// Whether the wake phrase heard in `audio` may fire. Remembers the verdict for the same-breath request.
    func admitsWake(audio: [Float]?) async -> Bool {
        guard isActive else { return true }
        let verdict = await verdict(forAudio: audio)
        wakeVerdict = (verdict, Date())
        return VoiceIDPolicy.wakeAdmits(verdict)
    }

    /// The wake word's hook. Off or nothing enrolled, `proceed` runs at once in this call, so wake timing is what it
    /// was before Voice ID existed. Otherwise the audio is judged first and `rejected` runs only for a clear mismatch.
    func filterWake(audio: [Float]?, proceed: @escaping @MainActor () -> Void, rejected: @escaping @MainActor () -> Void) {
        guard isActive else { proceed(); return }
        Task { @MainActor [self] in
            if await admitsWake(audio: audio) { proceed() } else { rejected() }
        }
    }

    /// The verdict for the request spoken in the wake breath, once. Nil when none, or older than 30 seconds.
    func consumeWakeVerdict() -> VoiceIDVerdict? {
        defer { wakeVerdict = nil }
        guard let wakeVerdict, Date().timeIntervalSince(wakeVerdict.at) <= Self.wakeVerdictLifetime else { return nil }
        return wakeVerdict.verdict
    }

    // MARK: Approval

    /// What a spoken approval must pass to `SpokenApprovalCapture.applies`. Nil when Voice ID is not in play (the old
    /// rule). When it is, a missing verdict is `.unjudged`, never a pass: the card stays for a click.
    func approvalVoice(judged: VoiceIDVerdict?) -> VoiceIDVerdict? {
        guard isActive else { return nil }
        return judged ?? .unjudged
    }
}

import Foundation
import Observation
import ZeusCore

/// The one place the wake word and a spoken approval ask "is this the owner?". Voice ID is a filter, never an
/// authorisation:
///
/// - The wake word fails open. Only a clear mismatch is ignored. Off, nothing enrolled, no model on disk, too little
///   speech, a model that throws or one that is slower than the deadline all let the wake word through, so a broken
///   or cold model never makes Zeus deaf.
/// - A spoken yes for a reviewed action fails closed. Once Voice ID is on and a voice is enrolled (or the stored
///   voice cannot be read), only a match resolves the card; mismatched, unjudged and failed all leave it for a click.
///
/// The wake verdict is a value, not state: `filterWake` hands it to `proceed`, and it travels with that one wake to
/// its turn. Nothing here remembers a verdict, so one wake can never vouch for another.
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

    /// What Voice ID thought of one wake, and when. It belongs to that wake's turn alone.
    struct WakeVerdict: Equatable, Sendable {
        let verdict: VoiceIDVerdict
        let at: Date
    }

    private(set) var voicePrint: VoicePrint?
    /// A damaged, changed or keyless file: shown in Settings so the owner can enroll again. Treated as nothing
    /// enrolled for the wake word, and as "someone must click" for a spoken approval.
    private(set) var vaultUnreadable = false

    /// Whether the wake tap may keep audio. Its own for each gate, so a test never touches the app's.
    @ObservationIgnored let collecting: VoiceIDCollecting

    @ObservationIgnored private let vault: VoicePrintVault
    @ObservationIgnored private let isEnabled: @MainActor () -> Bool
    @ObservationIgnored private let provider: EmbedderProvider
    /// A fixed policy for tests; otherwise each judgement uses the owner's own stored threshold.
    @ObservationIgnored private let policyOverride: VoiceIDPolicy?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let wakeDeadline: Duration
    @ObservationIgnored private let approvalDeadline: Duration
    @ObservationIgnored private var cachedEmbedder: (any VoiceEmbedder)?
    @ObservationIgnored private var loading: Task<(any VoiceEmbedder)?, Never>?

    /// A cold model load can take seconds. The wake word waits this long for a verdict and then goes ahead unjudged.
    static let defaultWakeDeadline: Duration = .milliseconds(400)
    /// A spoken yes can wait a little longer than the wake word, but not forever: past this it is unjudged and the
    /// card waits for a click.
    static let defaultApprovalDeadline: Duration = .seconds(2)

    init(vault: VoicePrintVault = VoicePrintVault(),
         isEnabled: @escaping @MainActor () -> Bool = { SettingsStore.shared.bool(VoiceIDSetting.id) },
         embedder: @escaping EmbedderProvider = { await VoiceEmbedderLoader.loadIfDownloaded() },
         policy: VoiceIDPolicy? = nil,
         collecting: VoiceIDCollecting = .shared,
         now: @escaping @Sendable () -> Date = { Date() },
         wakeDeadline: Duration = VoiceIDGate.defaultWakeDeadline,
         approvalDeadline: Duration = VoiceIDGate.defaultApprovalDeadline) {
        self.vault = vault
        self.isEnabled = isEnabled
        self.provider = embedder
        self.policyOverride = policy
        self.collecting = collecting
        self.now = now
        self.wakeDeadline = wakeDeadline
        self.approvalDeadline = approvalDeadline
        refresh()
    }

    /// On, and a voice is enrolled. Anything else is "not in play" for the wake word and changes nothing there.
    var isActive: Bool { isEnabled() && voicePrint != nil }

    /// On, and either a voice is enrolled or the stored one cannot be read. A spoken approval must not fall back to
    /// "anyone" because the file was damaged: it stays for a click.
    var approvalInPlay: Bool { isEnabled() && (voicePrint != nil || vaultUnreadable) }

    /// Called when the wake listener starts, before its microphone opens: reads the switch and the vault now and starts
    /// the tap collecting (when Voice ID is on), so the first wake after launch is judged like any other.
    func arm() { refresh() }

    /// Re-reads the vault and the switch (a toggle, an enrolment, a forget). Warms the model when active, from disk
    /// only: this never downloads.
    func refresh() {
        switch vault.load() {
        case .empty: voicePrint = nil; vaultUnreadable = false
        case .print(let print): voicePrint = print; vaultUnreadable = false
        case .unreadable: voicePrint = nil; vaultUnreadable = true
        }
        collecting.setEnrolled(voicePrint != nil)
        if isActive, cachedEmbedder == nil {
            Task { @MainActor [weak self] in _ = await self?.resolveEmbedder() }
        }
    }

    /// Saves a new voiceprint (the enrolment finished). The switch is the owner's own and is not flipped here. The
    /// enrolment's own model is kept, so the gate never loads a second copy.
    @discardableResult
    func enrolled(_ print: VoicePrint, embedder: (any VoiceEmbedder)? = nil) -> Bool {
        guard vault.save(print) else { return false }
        voicePrint = print
        vaultUnreadable = false
        if cachedEmbedder == nil, let embedder { cachedEmbedder = embedder }
        collecting.setEnrolled(true)
        return true
    }

    /// Wipes the voiceprint, the file, the loaded model and any load in flight.
    @discardableResult
    func forget() -> Bool {
        let gone = vault.forget()
        voicePrint = nil
        vaultUnreadable = false
        cachedEmbedder = nil
        loading = nil
        collecting.setEnrolled(false)
        return gone
    }

    /// The model, loaded once: callers that arrive while a load is running wait for that load.
    private func resolveEmbedder() async -> (any VoiceEmbedder)? {
        if let cachedEmbedder { return cachedEmbedder }
        if let loading { return await loading.value }
        let provider = provider
        let task = Task { @MainActor in await provider() }
        loading = task
        let loaded = await task.value
        if loading == task {
            loading = nil
            if let loaded, cachedEmbedder == nil { cachedEmbedder = loaded }
        }
        return loaded
    }

    /// What Voice ID thinks of this audio. Never throws; every failure is `.unjudged`.
    func verdict(forAudio audio: [Float]?) async -> VoiceIDVerdict {
        guard isActive, let print = voicePrint, let audio, SpeechSeconds.seconds(samples: audio) >= SpeechSeconds.minimum,
              let embedder = await resolveEmbedder()
        else { return .unjudged }
        let policy = policyOverride ?? VoiceIDPolicy(for: print)
        return await Task.detached(priority: .userInitiated) {
            policy.judge(samples: audio, print: print) { try embedder.embedding(samples: $0) }
        }.value
    }

    // MARK: Wake

    /// Whether the wake phrase heard in `audio` may fire, with no deadline and nothing remembered.
    func admitsWake(audio: [Float]?) async -> Bool {
        guard isActive else { return true }
        return VoiceIDPolicy.wakeAdmits(await verdict(forAudio: audio))
    }

    /// The wake word's hook. Off or nothing enrolled, `proceed(nil)` runs at once in this call, so wake timing is what
    /// it was before Voice ID existed. Otherwise the audio is judged, for at most the deadline: a mismatch runs
    /// `rejected`; everything else, a timeout included, runs `proceed` with the verdict of this one wake, for its turn.
    func filterWake(audio: [Float]?, proceed: @escaping @MainActor (WakeVerdict?) -> Void, rejected: @escaping @MainActor () -> Void) {
        guard isActive else { proceed(nil); return }
        let deadline = wakeDeadline
        Task { @MainActor [self] in
            let judged = await Self.race(deadline: deadline) { await self.verdict(forAudio: audio) }
            if judged == nil { VoiceLog.log("voice-id", "wake: no verdict inside the deadline, went ahead unjudged") }
            let verdict = judged ?? .unjudged
            if VoiceIDPolicy.wakeAdmits(verdict) { proceed(WakeVerdict(verdict: verdict, at: now())) } else { rejected() }
        }
    }

    /// The verdict for a spoken approval's audio, or `.unjudged` once the approval deadline passes (the card then waits
    /// for a click).
    func approvalVerdict(forAudio audio: [Float]?) async -> VoiceIDVerdict {
        let judged = await Self.race(deadline: approvalDeadline) { await self.verdict(forAudio: audio) }
        if judged == nil { VoiceLog.log("voice-id", "approval: no verdict inside the deadline, left for a click") }
        return judged ?? .unjudged
    }

    /// `work`'s answer, or nil once `deadline` passes. The work is not cancelled (a model load keeps going and serves
    /// the next wake); its late answer is dropped.
    private static func race(deadline: Duration, _ work: @escaping @MainActor @Sendable () async -> VoiceIDVerdict) async -> VoiceIDVerdict? {
        await withCheckedContinuation { (continuation: CheckedContinuation<VoiceIDVerdict?, Never>) in
            let once = Once(continuation)
            Task { @MainActor in once.resume(await work()) }
            Task { try? await Task.sleep(for: deadline); once.resume(nil) }
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<VoiceIDVerdict?, Never>?
        init(_ continuation: CheckedContinuation<VoiceIDVerdict?, Never>) { self.continuation = continuation }
        func resume(_ value: VoiceIDVerdict?) {
            let taken = lock.withLock { () -> CheckedContinuation<VoiceIDVerdict?, Never>? in
                defer { continuation = nil }
                return continuation
            }
            taken?.resume(returning: value)
        }
    }

    // MARK: Approval

    /// What a spoken approval must pass to `SpokenApprovalCapture.applies`. Nil when Voice ID is not in play (the old
    /// rule). When it is, a missing verdict is `.unjudged`, never a pass: the card stays for a click.
    func approvalVoice(judged: VoiceIDVerdict?) -> VoiceIDVerdict? {
        guard approvalInPlay else { return nil }
        return judged ?? .unjudged
    }

    /// The same for a turn that began with a wake: the verdict that wake produced, if it is still fresh. A turn that
    /// carries none, or an old one, is unjudged.
    func approvalVoice(wake: WakeVerdict?) -> VoiceIDVerdict? {
        guard approvalInPlay else { return nil }
        guard let wake, now().timeIntervalSince(wake.at) <= Self.wakeVerdictLifetime else { return .unjudged }
        return wake.verdict
    }
}

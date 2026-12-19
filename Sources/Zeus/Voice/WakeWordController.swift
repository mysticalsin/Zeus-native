import AppKit
import AVFoundation
import CoreAudio
import Observation
import Speech
import ZeusCore

/// "Hey Zeus": off until the user turns it on, on-device only. Decides when the listener may run
/// (`WakeGate`) and hands a heard request to the voice turn, exactly as if the talk key had been
/// pressed. macOS is asked for the microphone and speech recognition only when the user enables
/// it (`VoicePermissions`), never at launch; when refused it says so in the notch, with a button.
@MainActor
@Observable
final class WakeWordController {
    static let shared = WakeWordController()
    static let defaultsKey = "wake.enabled"

    var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            retry = .ready
            if !TopBarStyle.isSnapshot { UserDefaults.standard.set(enabled, forKey: Self.defaultsKey) }
            if enabled, !TopBarStyle.isSnapshot { Task { await VoicePermissions.ensure(explicit: true); evaluate() } }
            evaluate()
        }
    }
    /// "Listening", "Paused: dictation", "Off"… for Settings.
    private(set) var status = "Off"
    /// The Voice settings card speaks the pill it shows.
    var speakWake: () -> Void = {}
    private(set) var needsPermissions = false
    private(set) var listening = false

    @ObservationIgnored private weak var voice: VoiceTurnController?
    @ObservationIgnored private weak var topBar: TopBarModel?
    @ObservationIgnored private var listener: WakeWordListener?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var screenLocked = false
    @ObservationIgnored private var cooldownUntil = Date.distantPast
    @ObservationIgnored private var otherAppRecording = false
    @ObservationIgnored private var lastMicCheck = Date.distantPast
    @ObservationIgnored private var micCheckRunning = false
    @ObservationIgnored private var lastReason: String?
    @ObservationIgnored private var cpuMark: (ProcessEnergy, Date)?
    /// Whether a failed listener start may be tried again (see `WakeRetry`): backs off, then needs attention.
    @ObservationIgnored private var retry = WakeRetry.State.ready
    @ObservationIgnored private var lastGate = WakeGate()
    @ObservationIgnored private var lastLoggedStatus = ""
    /// The `zeus status` line: "listening", "paused (dictation)", "no permission", "off".
    var cliStatus: String { lastGate.statusLine(listening: listening) }
    /// True while the talk key is held (set by the hotkey), so the two never share the mic.
    /// The notch indicator reads the copy made in this same call, not the next avatar-feed tick.
    @ObservationIgnored var talkKeyHeld = false {
        didSet {
            publishTalkHold()
            evaluate()
        }
    }

    init() {
        enabled = UserDefaults.standard.object(forKey: Self.defaultsKey) as? Bool ?? false
    }

    func start(voice: VoiceTurnController, topBar: TopBarModel) {
        guard !TopBarStyle.isSnapshot else { return }
        self.voice = voice
        self.topBar = topBar
        publishTalkHold()
        let distributed = DistributedNotificationCenter.default()
        observers.append(distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WakeWordController.shared.setLocked(true) }
        })
        observers.append(distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WakeWordController.shared.setLocked(false) }
        })
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { WakeWordController.shared.setLocked(true) }
            })
        }
        for name in [NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    // Display wake never clears a real OS screen lock; consult the session dictionary.
                    let isLocked = FacePresenceController.systemSessionState() != .unlocked
                    WakeWordController.shared.setLocked(isLocked)
                }
            })
        }
        updateGateTimer()
        evaluate()
        // Launch never asks macOS for anything: permissions are requested only from the explicit
        // enable action (`enabled.didSet`) or the talk key. Just record the current state.
        VoiceLog.log("launch", "wake word \(enabled ? "on" : "off"), voice access \(VoicePermissions.access)")
    }

    /// Runs the gate poll only while wake word is enabled and the screen is unlocked (zero idle wakeups when off).
    private func updateGateTimer() {
        guard !TopBarStyle.isSnapshot, voice != nil else { return }
        if enabled, !screenLocked {
            if timer == nil {
                let scheduled = Timer.scheduledTimer(withTimeInterval: TickRules.wakeGateSeconds, repeats: true) { _ in
                    MainActor.assumeIsolated { WakeWordController.shared.evaluate() }
                }
                scheduled.tolerance = 0.5
                timer = scheduled
            }
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    /// Copies the held flag onto the top bar in this call. A feed tick that repeats it writes nothing.
    private func publishTalkHold() {
        guard let topBar else { return }
        let sample = PTTHoldPublish.sample(previous: topBar.talkHeld, published: talkKeyHeld)
        if sample.changed { topBar.talkHeld = sample.held }
    }

    /// Assigns only on change, so an open Settings page isn't redrawn by the 0.5 s poll.
    private func setStatus(_ text: String) {
        if status != text { status = text }
    }

    private func setLocked(_ locked: Bool) {
        screenLocked = locked
        updateGateTimer()
        evaluate()
    }

    func evaluate() {
        updateGateTimer()
        let gate = currentGate()
        lastGate = gate
        let missing = !(gate.micAllowed && gate.speechAllowed)
        if missing != needsPermissions { needsPermissions = missing }
        if let reason = gate.pauseReason {
            if listener != nil { stopListener() }
            setStatus(reason == "off" ? "Off" : needsPermissions ? "Needs permissions" : "Paused: \(reason)")
            if reason != lastReason, listener == nil, reason != "off" { VoiceLog.log("wake", "paused (\(reason))") }
            lastReason = reason
            // Something else is in charge for now (a permission, a call, the lock): a later start is a fresh try.
            retry = WakeRetry.reduce(retry, .reset).0
        } else if listener == nil, WakeRetry.canTry(retry, now: Date().timeIntervalSinceReferenceDate) {
            startListener()
            lastReason = nil
        }
        logCPUIfDue()
    }

    private func currentGate() -> WakeGate {
        var gate = WakeGate()
        gate.enabled = enabled
        gate.micAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        gate.speechAllowed = SFSpeechRecognizer.authorizationStatus() == .authorized
        gate.screenLocked = screenLocked
        gate.talkKeyActive = talkKeyHeld || (voice?.isListening ?? false)
            || OpenAILiveController.shared.isRunning || GeminiLiveController.shared.isRunning
        gate.dictating = (topBar?.isDictating ?? false) || TodoController.shared.listening
            || (topBar.map { $0.prompterActive && $0.roll.voiceFollow } ?? false)
        gate.speaking = voice?.isSpeaking ?? false
        gate.turnRunning = voice?.turnRunning ?? false
        gate.cooldown = Date() < cooldownUntil
        // Core Audio is asked off the main thread (it walks every audio process), and only while the
        // wake word is on: nobody reads the answer otherwise.
        if enabled, !micCheckRunning, Date().timeIntervalSince(lastMicCheck) > TickRules.micCheckSeconds {
            lastMicCheck = Date()
            micCheckRunning = true
            Task.detached(priority: .utility) {
                let recording = MicUsage.otherAppRecording()
                await MainActor.run {
                    let controller = WakeWordController.shared
                    controller.micCheckRunning = false
                    guard controller.otherAppRecording != recording else { return }
                    controller.otherAppRecording = recording
                    controller.evaluate()
                }
            }
        }
        // Debug-only escape hatch for QA: a build or test environment where Core Audio keeps
        // reporting a conflict that isn't real can force it off instead of never hearing "Hey Zeus".
        // Release builds always keep the call guard, whatever a stored setting or imported file says.
        #if DEBUG
        gate.otherAppRecording = otherAppRecording && !SettingsStore.shared.bool("wake.ignoreMicConflicts")
        #else
        gate.otherAppRecording = otherAppRecording
        #endif
        return gate
    }

    private func startListener() {
        guard let voice else { return }
        let listener = WakeWordListener(localeIdentifier: voice.speechLocale)
        guard listener.onDeviceSupported else {
            setStatus("Paused: on-device recognition isn't available for \(voice.speechLocale)")
            noteFailure(.onDeviceRecognition, detail: status)
            return
        }
        listener.onWake = { request in
            Task { @MainActor in WakeWordController.shared.handleWakeFromListener(request) }
        }
        listener.onInterrupted = { [weak listener] in
            Task { @MainActor in
                let controller = WakeWordController.shared
                guard let listener, controller.listener === listener else { return }
                controller.stopListener()
                controller.evaluate()
            }
        }
        // Before the microphone opens, so the first wake after launch is judged like any other.
        VoiceIDGate.shared.arm()
        do {
            try listener.start()
            self.listener = listener
            retry = WakeRetry.reduce(retry, .started).0
            if !listening { listening = true }
            setStatus("Listening")
            cpuMark = (ProcessEnergy.sample(), Date())
            VoiceLog.log("wake", "listening on this Mac (recogniser locale \(listener.localeIdentifier))")
        } catch {
            setStatus("Paused: the microphone didn't start")
            noteFailure(.microphone, detail: error.localizedDescription)
        }
    }

    /// Records a failed start: one log line per streak, a bounded backoff, then "needs attention".
    private func noteFailure(_ failure: WakeRetry.Failure, detail: String) {
        let (next, effects) = WakeRetry.reduce(retry, .failed(failure, now: Date().timeIntervalSinceReferenceDate))
        retry = next
        for effect in effects {
            switch effect {
            case .logFailure(.microphone): VoiceLog.logContent("error", detail, prefix: "wake mic start failed: ")
            case .logFailure(.onDeviceRecognition): VoiceLog.log("error", detail)
            case .gaveUp:
                setStatus("Needs attention: turn Hey Zeus off and on to try again")
                VoiceLog.log("wake", "gave up restarting the listener until something changes")
            }
        }
    }

    private func stopListener() {
        listener?.stop()
        listener = nil
        if listening { listening = false }
    }

    private func handleWakeFromListener(_ request: String) {
        guard let listener else { return }
        routeWake(request, audio: listener.voiceIDTap.snapshot(), listener: listener)
    }

    /// Set by the app: starts a Zeus Live session and returns true, or returns false to keep the one-shot turn.
    /// It is given the spoken request, so the session opens with it instead of discarding it.
    @ObservationIgnored var startLiveSession: (@MainActor (String) -> Bool)?

    /// Every wake, from the microphone or injected, passes Voice ID here (off by default): only a clear mismatch is
    /// ignored. Off, unjudged, too slow or a broken model all wake. The verdict goes with this wake to its turn.
    private func routeWake(_ request: String, audio: [Float]?, listener: WakeWordListener?, done: (@MainActor (Bool) -> Void)? = nil) {
        VoiceIDGate.shared.filterWake(audio: audio, proceed: { [weak self] wake in
            guard let self, self.listener === listener else { done?(false); return }
            self.woke(request, voice: wake)
            done?(true)
        }, rejected: { [weak self] in
            guard let self, self.listener === listener else { done?(false); return }
            defer { done?(false) }
            VoiceLog.log("wake", "voice id: not the owner's voice, ignored")
            self.stopListener()
            self.evaluate()
        })
    }

    private func woke(_ request: String, voice wake: VoiceIDGate.WakeVerdict? = nil) {
        stopListener()
        cooldownUntil = Date().addingTimeInterval(1.5)
        if request.isEmpty {
            VoiceLog.log("wake", "heard, request (none yet)")
        } else {
            VoiceLog.logContent("wake", request, prefix: "heard, request ")
        }
        // With the Zeus Live wake opt-in on (and Desktop Copilot on), the wake phrase opens a Live session with the
        // request that was spoken, instead of a one-shot voice turn. Voice ID has already judged this wake in routeWake.
        if startLiveSession?(request) == true {
            evaluate()
            return
        }
        voice?.wakeTurn(request: request, voice: wake)
        evaluate()
    }

    /// Debug/E2E (`zeus debug dictate-file`): feed a rendered WAV through the wake listener (no
    /// microphone, no dictation pause). Returns "ok" when the wake phrase fired; nil to fall through
    /// to Murmur dictation for clips that are not a wake phrase.
    func injectWakeFile(_ url: URL) async -> String? {
        guard enabled, let voice else { return nil }
        stopListener()
        VoiceLog.log("inject", "wake probe \(url.lastPathComponent)")
        guard let request = await WakeWordFilePlayer.play(url: url, localeIdentifier: voice.speechLocale, onWake: { _ in }) else {
            evaluate()
            return nil
        }
        // No audio to judge, so Voice ID has no opinion: the wake opens and any spoken approval waits for a click.
        let woke = await withCheckedContinuation { (finished: CheckedContinuation<Bool, Never>) in
            routeWake(request, audio: nil, listener: nil) { finished.resume(returning: $0) }
        }
        guard woke else {
            evaluate()
            return "error: the wake was dropped because the listener restarted; try again"
        }
        for _ in 0..<400 {
            if !voice.turnRunning, !voice.isListening { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        evaluate()
        return "ok"
    }

    /// Every 10 minutes while listening: process CPU and how much of the time the recogniser ran.
    private func logCPUIfDue() {
        guard let listener, let (mark, at) = cpuMark, Date().timeIntervalSince(at) >= 600 else { return }
        let now = ProcessEnergy.sample()
        let cpu = ProcessEnergy.cpuPercent(from: mark, to: now, over: Date().timeIntervalSince(at))
        let stats = listener.stats
        NSLog("[ZEUS] wake: Zeus process CPU %.1f%% over 10 min; recogniser ran %.0f%% of %.0f s of audio",
              cpu, stats.audio > 0 ? stats.recognizing / stats.audio * 100 : 0, stats.audio)
        cpuMark = (now, Date())
    }
}

/// Whether another app is recording from a microphone right now (a call, a voice memo), through
/// Core Audio's process objects (macOS 14.2+). Apple's own background daemons are ignored, except
/// the ones that carry calls.
enum MicUsage {
    static func otherAppRecording() -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &processes) == noErr else { return false }
        let own = ProcessInfo.processInfo.processIdentifier
        for process in processes {
            var running: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            var runningAddress = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningInput,
                                                            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(process, &runningAddress, 0, nil, &runningSize, &running) == noErr, running != 0 else { continue }
            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var pidAddress = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID,
                                                        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(process, &pidAddress, 0, nil, &pidSize, &pid) == noErr, pid != own else { continue }
            var bundle: Unmanaged<CFString>?
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var bundleAddress = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID,
                                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            let id = AudioObjectGetPropertyData(process, &bundleAddress, 0, nil, &bundleSize, &bundle) == noErr
                ? (bundle?.takeRetainedValue() as String?) ?? "" : ""
            if MicConflict.counts(bundleID: id, pid: pid, ownPID: own) { return true }
        }
        return false
    }
}

// Adapted from Glance (MIT, Copyright (c) 2026 Jonathan Zhou): LockMonitor.swift, SessionAutoLocker.swift.
import AppKit
@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import Observation
import ZeusCore

/// Runs face presence: owns one `FacePresenceMachine` value, carries out its effects, and keeps the camera in step
/// with `wantsCamera` after every event, so no path can forget to stop it. All rules live in the machine; this type
/// only listens (switch, notices, frames, the clock) and acts (consent, camera, vault, the event-free lock).
///
/// What it never does: open the camera at launch, unlock anything, type or post an event, store or show an image.
/// Other features read `presence` and nothing else.
@MainActor
@Observable
final class FacePresenceController {
    static let shared = FacePresenceController(environment: .live())

    /// The camera permission calls, wired to `PermissionsModel` by `start(permissions:)`. This is the only way the
    /// feature asks macOS for the camera, so no new permission call site exists.
    struct Permissions {
        var cameraAccess: @MainActor () -> FacePresenceMachine.CameraAccess
        var askCamera: @MainActor () async -> Void
        var openCameraSettings: @MainActor () -> Void

        /// Until `start` wires the real ones: denied, and nothing to ask.
        static let unwired = Permissions(cameraAccess: { .denied }, askCamera: {}, openCameraSettings: {})
    }

    /// The two stored settings, read when they change.
    struct Settings {
        var switchIsOn: @MainActor () -> Bool
        var lockAfterLabel: @MainActor () -> String
    }

    /// Everything outside the machine, so tests run with a fake camera, lock, clock and vault.
    struct Environment {
        var source: any FaceFrameSource
        var vault: FaceVaultStore
        var analyze: @Sendable (CGImage, CGRect?) throws -> FaceVision.FrameAnalysis
        var featurePrintRevision: Int
        /// The one lock call. Live it is `ScreenLock.lockWithoutEvents`, which never posts an event.
        var lock: @MainActor () -> Bool
        var canLock: @MainActor () -> Bool
        var sessionState: @MainActor () -> FacePresenceMachine.SessionLockState
        var uptime: @MainActor () -> Double
        var settings: Settings
        var permissions: Permissions = .unwired
        /// False in tests: no one second timer and no enrollment watchdog is scheduled.
        var usesTimers = true
        /// Fails closed until `live()` installs the system check. Tests pass a synthetic proof and never show a dialog.
        var presence: @MainActor (FaceTemplateProof.Operation) -> FaceTemplateProof = { operation in
            FaceTemplateProof(operation: operation, userPresent: false)
        }
        /// Enrollment analyzer (includes face capture quality). Nil falls back to `analyze`.
        var analyzeForEnrollment: (@Sendable (CGImage, CGRect?) throws -> FaceVision.FrameAnalysis)? = nil

        @MainActor
        static func live() -> Environment {
            Environment(
                source: FaceCamera(), vault: FaceVaultStore(),
                analyze: { try FaceVision.analyze($0, previousFace: $1, includeQuality: false) },
                featurePrintRevision: FaceVision.featurePrintRevision,
                lock: { ScreenLock.lockWithoutEvents() },
                canLock: { ScreenLock.canLockWithoutEvents },
                sessionState: { FacePresenceController.systemSessionState() },
                uptime: { ProcessInfo.processInfo.systemUptime },
                settings: Settings(switchIsOn: { SettingsStore.shared.bool(FacePresenceController.switchID) },
                                   lockAfterLabel: { SettingsStore.shared.string(FacePresenceController.lockAfterID) }),
                presence: { FaceSystemPresence.proof(for: $0) },
                analyzeForEnrollment: { try FaceVision.analyze($0, previousFace: $1, includeQuality: true) })
        }
    }

    static let switchID = "face.presence"
    static let lockAfterID = "face.lockAfter"
    /// Frames Vision could not read in a row before the camera is called unavailable.
    static let visionFailureLimit = 5

    // MARK: State

    private(set) var machine = FacePresenceMachine()
    /// The Privacy card speaks the status word it shows. A face name stays off that line.
    var speakFace: () -> Void = {}
    /// Notified whenever the state changes so Canopy notch lights can reflect scan and presence transitions.
    var onStateChange: ((FacePresenceMachine.State, FacePresenceMachine.State) -> Void)?
    /// The faces in the vault, enabled or not. Embeddings never leave this type except as `EnrolledFace` for matching.
    private(set) var faces: [FaceRecord] = [] {
        didSet { cachedEnrolledFaces = faces.map(\.enrolledFace) }
    }
    @ObservationIgnored private var cachedEnrolledFaces: [EnrolledFace] = []
    private(set) var vaultReadable = true

    @ObservationIgnored var environment: Environment
    @ObservationIgnored private(set) var cameraRun = 0
    @ObservationIgnored private var cameraRunning = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var spoofWindow = SpoofCues.Window()
    @ObservationIgnored private var previousFace: CGRect?
    @ObservationIgnored private var visionFailures = 0
    /// The latest enrollment line: "3 of 10." or why the last frame was turned down. Cleared when enrollment ends.
    var enrollmentLine: String?
    @ObservationIgnored private var enrollment: EnrollmentSession?
    @ObservationIgnored private var enrollmentWatchdog: Task<Void, Never>?
    @ObservationIgnored private(set) var consentTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    @ObservationIgnored private var activeCaptureOwners: Set<String> = []

    private struct EnrollmentSession {
        let token: Int
        var plan: EnrollmentPlan
    }

    init(environment: Environment) {
        self.environment = environment
    }

    // MARK: What other features may read

    /// The only value other features may read. Read-only: nothing here starts the camera, unlocks or loosens a gate.
    var presence: FacePresenceMachine.Presence { machine.presence }

    var enabledFaceCount: Int { faces.filter(\.isEnabled).count }

    func status() -> FacePresenceStatus { machine.status(at: environment.uptime()) }

    // MARK: Start

    /// Called once from launch. Reads the stored switch and the vault, and starts nothing: with the switch on the
    /// state is `paused(.launch)` until the next unlock.
    func start(permissions: Permissions) {
        guard !TopBarStyle.isSnapshot, !started else { return }
        started = true
        environment.permissions = permissions
        begin()
        installObservers()
    }

    /// The launch step without the system observers.
    func begin() {
        loadVault()
        send(.launch(storedOn: environment.settings.switchIsOn()))
        send(.setLockAfter(seconds: FaceLockAfter.seconds(forLabel: environment.settings.lockAfterLabel())))
        send(.facesChanged(enabledFaces: enabledFaceCount, uptime: environment.uptime()))
    }

    // MARK: Settings

    /// A stored setting changed: the switch in the card, an import or a section reset. The one path from a setting
    /// to the machine, so there is nothing to keep in step by hand.
    func settingChanged(_ id: String) {
        switch id {
        case Self.switchID:
            let on = environment.settings.switchIsOn()
            guard on != machine.switchOn else { return }
            if on {
                switchOn()
            } else {
                consentTask?.cancel()
                consentTask = nil
                send(.switchOff)
            }
        case Self.lockAfterID:
            send(.setLockAfter(seconds: FaceLockAfter.seconds(forLabel: environment.settings.lockAfterLabel())))
        default:
            break
        }
    }

    private func switchOn() {
        loadVault()
        send(.switchOn(camera: environment.permissions.cameraAccess(), enabledFaces: enabledFaceCount,
                       canLock: environment.canLock(), vaultReadable: vaultReadable, uptime: environment.uptime()))
    }

    // MARK: Owner actions on the card

    func enroll() { send(.enroll) }

    func setFace(_ id: String, enabled: Bool) {
        guard let index = faces.firstIndex(where: { $0.id == id }), faces[index].isEnabled != enabled else { return }
        var updated = faces
        updated[index] = faces[index].with(isEnabled: enabled)
        commit(updated)
    }

    func deleteFace(_ id: String) {
        guard faces.contains(where: { $0.id == id }) else { return }
        commit(faces.filter { $0.id != id })
    }

    /// Saves the new list and only then adopts it, so a refused or failed save leaves what the owner sees equal to what
    /// is stored. Deleting the last face removes the file and the Keychain key.
    private func commit(_ updated: [FaceRecord]) {
        guard environment.vault.save(updated, presence: environment.presence(.save)) == .saved else { return }
        faces = updated
        send(.facesChanged(enabledFaces: enabledFaceCount, uptime: environment.uptime()))
    }

    // MARK: Notices

    // Lock, unlock and wake notices can be posted by any process of the same user, so they are hints: each one
    // reads the session dictionary, and only a plainly unlocked session starts anything.

    func screenLockedNotice() { send(.screenLocked) }
    func screenUnlockedNotice() {
        let session = environment.sessionState()
        reloadVaultIfNeededOnUnlock(session: session)
        send(.screenUnlocked(uptime: environment.uptime(), session: session))
    }
    func willSleepNotice() { send(.willSleep) }
    func didWakeNotice() {
        let session = environment.sessionState()
        reloadVaultIfNeededOnUnlock(session: session)
        send(.didWake(uptime: environment.uptime(), session: session))
    }

    /// Re-reads the face vault once the Mac is plainly unlocked if launch happened while locked or unreadable.
    private func reloadVaultIfNeededOnUnlock(session: FacePresenceMachine.SessionLockState) {
        guard session == .unlocked, machine.switchOn, !vaultReadable || faces.isEmpty else { return }
        let beforeCount = enabledFaceCount
        let beforeReadable = vaultReadable
        loadVault()
        if enabledFaceCount != beforeCount || vaultReadable != beforeReadable {
            send(.facesChanged(enabledFaces: enabledFaceCount, uptime: environment.uptime()))
        }
    }

    /// Re-checks camera authorization when Zeus returns to the foreground after opening System Settings.
    func refreshCameraConsentIfNeeded() {
        guard machine.state == .needsCameraConsent,
              environment.permissions.cameraAccess() == .authorized else { return }
        if !vaultReadable || faces.isEmpty { loadVault() }
        send(.consentAnswered(granted: true, enabledFaces: enabledFaceCount, uptime: environment.uptime()))
    }

    /// Ref-counted pause while another Zeus surface (teleprompter, camera preview) holds the camera.
    func setZeusCapture(owner: String, active: Bool) {
        let wasActive = !activeCaptureOwners.isEmpty
        if active {
            activeCaptureOwners.insert(owner)
        } else {
            activeCaptureOwners.remove(owner)
        }
        let nowActive = !activeCaptureOwners.isEmpty
        if nowActive != wasActive {
            send(.zeusCapture(active: nowActive, uptime: environment.uptime()))
        }
    }

    /// The teleprompter holds the camera while it records: face presence pauses, then resumes.
    func teleprompterCapture(active: Bool) {
        setZeusCapture(owner: "teleprompter", active: active)
    }

    func tick() { send(.tick(uptime: environment.uptime())) }

    func cameraEvent(_ event: FaceCameraEvent, run: Int) {
        guard run == cameraRun, cameraRunning else { return }
        switch event {
        case .deviceLost, .interrupted, .runtimeError: send(.cameraFailed)
        case .interruptionEnded: send(.cameraReturned(uptime: environment.uptime()))
        }
    }

    // MARK: Events and effects

    private func send(_ event: FacePresenceMachine.Event) {
        let before = machine.state
        let effects = machine.handle(event)
        let after = machine.state
        if after != before {
            NSLog("[ZEUS] face presence: %@ to %@", before.logName, after.logName)
        }
        // The camera first: when the machine stops wanting it, it is off before anything else runs.
        reconcile()
        for effect in effects { perform(effect) }
        if after != before {
            onStateChange?(before, after)
        }
    }

    private func perform(_ effect: FacePresenceMachine.Effect) {
        switch effect {
        case .askCameraConsent:
            consentTask = Task { [weak self] in
                guard let self else { return }
                await environment.permissions.askCamera()
                send(.consentAnswered(granted: environment.permissions.cameraAccess() == .authorized,
                                      enabledFaces: enabledFaceCount, uptime: environment.uptime()))
            }
        case .openCameraSettings:
            environment.permissions.openCameraSettings()
        case .beginEnrollment(let token):
            spoofWindow.reset()
            enrollmentLine = nil
            enrollment = EnrollmentSession(token: token, plan: EnrollmentPlan(revision: environment.featurePrintRevision,
                                                                              startedAt: environment.uptime()))
            watchEnrollmentWindow()
        case .cancelEnrollment(let token):
            guard enrollment?.token == token else { return }
            endEnrollmentSession()
        case .lockNow:
            // The one lock call, asked for once. The result goes back as an event; a failure is never retried.
            send(.lockFinished(ok: environment.lock()))
        }
    }

    /// Keeps the camera and the one second timer in step with the machine.
    private func reconcile() {
        if machine.wantsCamera != cameraRunning {
            cameraRunning = machine.wantsCamera
            cameraRun += 1
            if cameraRunning {
                spoofWindow.reset()
                previousFace = nil
                visionFailures = 0
                let run = cameraRun
                environment.source.start(
                    deliver: { [weak self] frame in Task { @MainActor in await self?.process(frame, run: run) } },
                    report: { [weak self] event in Task { @MainActor in self?.cameraEvent(event, run: run) } })
            } else {
                environment.source.stop()
            }
        }
        setTicking(machine.wantsTicks && environment.usesTimers)
    }

    private func setTicking(_ on: Bool) {
        if on, timer == nil {
            let scheduled = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            scheduled.tolerance = 0.2
            timer = scheduled
        } else if !on, let timer {
            timer.invalidate()
            self.timer = nil
        }
    }

    // MARK: Frames

    /// One admitted frame: analyzed off the main actor, then judged here. A frame that arrives after the camera was
    /// stopped, or after the run it belonged to ended, is dropped without being looked at.
    func process(_ frame: FaceFrame, run: Int) async {
        guard run == cameraRun, machine.wantsCamera else {
            environment.source.analysisFinished()
            return
        }
        let isEnrolling: Bool = if case .enrolling = machine.state { true } else { false }
        let analyze = (isEnrolling ? environment.analyzeForEnrollment : nil) ?? environment.analyze
        let previous = previousFace
        let result = await Task.detached(priority: .utility) { Result { try analyze(frame.image, previous) } }.value
        environment.source.analysisFinished()
        guard run == cameraRun, machine.wantsCamera else { return }

        switch result {
        case .failure:
            visionFailures += 1
            if visionFailures >= Self.visionFailureLimit { send(.cameraFailed) }
        case .success(let analysis):
            visionFailures = 0
            previousFace = analysis.faceBox
            let latched = spoofWindow.observe(analysis.spoofFrame)
            switch machine.state {
            case .enrolling(let token):
                offerToEnrollment(token: token, analysis: analysis, spoofCues: latched, uptime: frame.uptime)
            case .watching, .present, .away:
                let verdict = FacePresenceVerdict.decide(observation: analysis.observation, faces: cachedEnrolledFaces,
                                                         spoofCues: latched)
                send(.observed(verdict, uptime: frame.uptime))
            default:
                break
            }
        }
    }

    // MARK: Enrollment

    private func offerToEnrollment(token: Int, analysis: FaceVision.FrameAnalysis, spoofCues: Set<SpoofCue>, uptime: Double) {
        guard var session = enrollment, session.token == token else { return }
        let candidate = analysis.observation.map {
            EnrollmentCandidate(embedding: $0.embedding, revision: $0.revision, quality: analysis.quality,
                                alignment: analysis.alignment ?? .paddedCrop, spoofCues: spoofCues)
        }
        let outcome = session.plan.offer(candidate, at: uptime)
        enrollment = session
        switch outcome {
        case .completed(let result): finishEnrollment(token: token, result: result)
        case .expired: finishEnrollment(token: token, result: nil)
        case .accepted(let count): enrollmentLine = EnrollmentCoach.progress(accepted: count)
        case .refused(let reason): enrollmentLine = EnrollmentCoach.line(reason)
        case .finished: break
        }
    }

    /// Saves a completed enrollment as the next face, or saves nothing. Either way the machine hears how it ended.
    private func finishEnrollment(token: Int, result: EnrollmentPlan.Result?) {
        var saved = false
        if let result {
            let face = FaceRecord(id: UUID().uuidString, name: nextFaceName(), isEnabled: true, revision: result.revision,
                                  samples: result.samples, threshold: result.threshold)
            if environment.vault.save(faces + [face], presence: environment.presence(.save)) == .saved {
                faces.append(face)
                saved = true
            }
        }
        endEnrollmentSession()
        send(.enrollmentEnded(token: token, saved: saved, enabledFaces: enabledFaceCount, uptime: environment.uptime()))
    }

    private func endEnrollmentSession() {
        enrollment = nil
        enrollmentLine = nil
        enrollmentWatchdog?.cancel()
        enrollmentWatchdog = nil
    }

    /// The lowest "Face N" not in use, so a deleted number is used again.
    private func nextFaceName() -> String {
        let taken = Set(faces.map(\.name))
        var number = 1
        while taken.contains("Face \(number)") { number += 1 }
        return "Face \(number)"
    }

    /// An enrollment whose camera sends no frames still has to end: this closes it when its window has passed.
    func checkEnrollmentWindow() {
        guard var session = enrollment, case .enrolling(let token) = machine.state, session.token == token,
              session.plan.tick(at: environment.uptime()) != nil else { return }
        enrollment = session
        finishEnrollment(token: token, result: nil)
    }

    private func watchEnrollmentWindow() {
        enrollmentWatchdog?.cancel()
        guard environment.usesTimers else { return }
        enrollmentWatchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(EnrollmentPlan.window + 1))
            guard !Task.isCancelled else { return }
            self?.checkEnrollmentWindow()
        }
    }

    // MARK: Vault

    private func loadVault() {
        switch environment.vault.load(presence: environment.presence(.read)) {
        case .empty: faces = []; vaultReadable = true
        case .faces(let stored): faces = stored; vaultReadable = true
        case .unreadable: faces = []; vaultReadable = false
        case .needsPresence: faces = []; vaultReadable = false
        }
    }

    // MARK: System observers

    /// Stops camera, timers, pending tasks, and removes system observers (used on app quit).
    func stop() {
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        timer?.invalidate()
        timer = nil
        enrollmentWatchdog?.cancel()
        enrollmentWatchdog = nil
        consentTask?.cancel()
        consentTask = nil
        if cameraRunning {
            cameraRun &+= 1
            environment.source.stop()
            cameraRunning = false
        }
        started = false
    }

    func cameraAvailabilityReturned() {
        if machine.state == .unavailable(.camera) {
            send(.cameraReturned(uptime: environment.uptime()))
        }
    }

    private func installObservers() {
        func add(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (FacePresenceController) -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    action(self)
                }
            }
            observers.append((center, token))
        }
        let distributed = DistributedNotificationCenter.default()
        let workspace = NSWorkspace.shared.notificationCenter
        let local = NotificationCenter.default
        add(distributed, .init("com.apple.screenIsLocked")) { $0.screenLockedNotice() }
        add(distributed, .init("com.apple.screenIsUnlocked")) { $0.screenUnlockedNotice() }
        add(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.screenLockedNotice() }
        add(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.screenUnlockedNotice() }
        add(workspace, NSWorkspace.screensDidSleepNotification) { $0.willSleepNotice() }
        add(workspace, NSWorkspace.screensDidWakeNotification) { $0.didWakeNotice() }
        add(workspace, NSWorkspace.willSleepNotification) { $0.willSleepNotice() }
        add(workspace, NSWorkspace.didWakeNotification) { $0.didWakeNotice() }
        add(local, AVCaptureSession.interruptionEndedNotification) { $0.cameraAvailabilityReturned() }
        add(local, AVCaptureDevice.wasConnectedNotification) { $0.cameraAvailabilityReturned() }
        add(local, NSApplication.didBecomeActiveNotification) { $0.refreshCameraConsentIfNeeded() }
    }

    /// The session dictionary is the authority on whether the Mac is locked. A session that cannot be read is treated
    /// as locked, and so is one that is not on the console (another user's session is in front).
    static func systemSessionState() -> FacePresenceMachine.SessionLockState {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return .unknown }
        if (session["CGSSessionScreenIsLocked"] as? Bool) == true { return .locked }
        if (session["kCGSSessionOnConsoleKey"] as? Bool) == false { return .locked }
        return .unlocked
    }
}

extension FacePresenceController.Permissions {
    /// The camera permission calls on the app's one `PermissionsModel`. Asking goes through `requestCamera`, which
    /// shares the prompt with every other camera user; denied opens System Settings through `request(.camera)`.
    @MainActor
    static func live(_ model: PermissionsModel) -> Self {
        Self(
            cameraAccess: {
                switch model.cameraPermissionState {
                case .authorized: .authorized
                case .notDetermined: .notDetermined
                case .denied: .denied
                }
            },
            askCamera: { await model.requestCamera() },
            openCameraSettings: { model.request(.camera) })
    }
}

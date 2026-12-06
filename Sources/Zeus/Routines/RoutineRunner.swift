import AppKit
import Intents
import Observation
import SwiftUI
import ZeusCore

/// Runs routines at their time. One NSBackgroundActivityScheduler is armed for the next run
/// only (no polling); the system defers it while the Mac sleeps, and a wake catches up once.
@MainActor
@Observable
final class RoutineRunner {
    static let shared = RoutineRunner()

    private(set) var routines: [Routine] = []
    private(set) var runs: [RoutineRun] = []
    private(set) var running: Set<UUID> = []
    private let store: RoutineStore
    private var scheduler: NSBackgroundActivityScheduler?
    private var wakeObserver: NSObjectProtocol?
    private let card = RoutineCardWindow()
    private var relaunchGuard = RoutineRelaunchGuard()

    /// Shown in the Routines pane: a file that was set aside, or a save that failed.
    private(set) var problem: String?
    /// Set when an unreadable file could not be moved aside; nothing is saved over it.
    private var saveBlocked = false
    /// Pause, stop, and off. A missing entry follows `enabled`: on is scheduled, off is inactive.
    private(set) var controlStatus: [UUID: AssistantRoutineGate.Status] = [:]
    private var controlBlocked = false
    private var jobBoard = AssistantJobBoard(generation: 0, jobs: [], unreadable: false)
    /// Jobs Zeus has queued. A waiting job stays waiting until Resume.
    private(set) var jobs: [AssistantJobLedger.Job] = []
    private(set) var jobsUnreadable = false

    init(store: RoutineStore = .standard) {
        self.store = store
        let loaded = store.loadChecked()
        routines = loaded.contents.routines
        runs = loaded.contents.runs
        if loaded.unreadable {
            do {
                let kept = try store.setAsideUnreadable()
                problem = "Your routines file couldn't be read. It was kept as \(kept.lastPathComponent)."
            } catch {
                saveBlocked = true
                problem = "Your routines file couldn't be read and couldn't be moved aside, so changes won't be saved."
            }
            NSLog("Zeus routines: %@", problem ?? "")
        }
        loadControl()
        repairControl()
        loadJobs()
    }

    private var controlURL: URL {
        store.url.deletingLastPathComponent().appendingPathComponent("routine-control.json")
    }

    private var jobURL: URL {
        store.url.deletingLastPathComponent().appendingPathComponent("assistant-jobs.json")
    }

    func status(for routine: Routine) -> AssistantRoutineGate.Status {
        controlStatus[routine.id] ?? (routine.enabled ? .scheduled : .inactive)
    }

    func routineControls(for routine: Routine) -> AssistantControlBoard.RoutineControls {
        AssistantControlBoard.routineControls(record(for: routine))
    }

    /// Run Now or Running, and whether the result card is up. Names and prompts stay unspoken.
    func buttonFaces() -> (run: String, card: String) {
        let card = card.isShowing ? "Shown" : "Hidden"
        guard !routines.isEmpty else { return ("Away", card) }
        let busy = routines.contains { running.contains($0.id) }
        let ready = routines.contains {
            !running.contains($0.id) && !$0.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let run: String
        if busy && ready { run = "Mix" }
        else if busy { run = "Busy" }
        else if ready { run = "Ready" }
        else { run = "Dim" }
        return (run, card)
    }

    func start() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { RoutineRunner.shared.runDue() }
        }
        runDue()
    }

    // MARK: Editing

    func add() -> Routine {
        let routine = Routine(name: "New routine", prompt: "", schedule: RoutineSchedule(days: .weekdays, hour: 9, minute: 0))
        routines.append(routine)
        persist()
        return routine
    }

    func add(_ routine: Routine) {
        routines.append(routine)
        persist()
    }

    func update(_ routine: Routine) {
        guard let index = routines.firstIndex(where: { $0.id == routine.id }) else { return }
        var updated = routine
        let scheduleChanged = updated.schedule != routines[index].schedule
        // Editing the time never fires a run for a slot that already passed today.
        if scheduleChanged, updated.lastRun == nil { updated.created = Date() }
        routines[index] = updated
        if scheduleChanged {
            // Ask the gate so a time change stays a change. It does not start a run.
            _ = AssistantControlBoard.press(.change(nextRun: nil, frequencySummary: updated.schedule.summary), record: record(for: updated))
        }
        persist()
    }

    func delete(_ id: UUID) {
        routines.removeAll { $0.id == id }
        controlStatus[id] = nil
        persistControl()
        persist()
    }

    func pause(_ routine: Routine) {
        switch AssistantControlBoard.press(.pause, record: record(for: routine)) {
        case .refused(let reason):
            problem = reason
        case .updated:
            setSchedule(false, id: routine.id, status: .paused)
        }
    }

    func resume(_ routine: Routine) {
        switch AssistantControlBoard.press(.resume, record: record(for: routine)) {
        case .refused(let reason):
            problem = reason
        case .updated:
            setSchedule(true, id: routine.id, status: .scheduled)
        }
    }

    func stop(_ routine: Routine) {
        switch AssistantControlBoard.press(.stop, record: record(for: routine)) {
        case .refused(let reason):
            problem = reason
        case .updated:
            setSchedule(false, id: routine.id, status: .stopped)
        }
    }

    /// Turns a stopped or off routine back on. A schedule is not a run.
    func schedule(_ routine: Routine) {
        switch AssistantControlBoard.press(.schedule(nextRun: nil, frequencySummary: routine.schedule.summary), record: record(for: routine)) {
        case .refused(let reason):
            problem = reason
        case .updated:
            setSchedule(true, id: routine.id, status: .scheduled)
        }
    }

    func runNow(_ routine: Routine) {
        guard !routine.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        switch AssistantControlBoard.press(.runNow, record: record(for: routine)) {
        case .refused(let reason):
            problem = reason
        case .updated:
            clearControlProblem()
            run(routine, manual: true)
        }
    }

    func resumeJob(_ id: UUID) {
        guard let job = jobBoard.jobs.first(where: { $0.id == id }) else { return }
        let pressed = AssistantControlBoard.press(.resume, job: job)
        guard pressed.changed else {
            problem = pressed.note
            return
        }
        guard let routineID = Self.routineID(in: job.scope), let routine = routines.first(where: { $0.id == routineID }) else {
            jobBoard.replace(pressed.job)
            jobs = jobBoard.jobs
            persistJobs()
            problem = "No longer waiting. Nothing else is set to run."
            return
        }
        guard !running.contains(routine.id) else {
            problem = "That routine is already running."
            return
        }
        jobBoard.replace(pressed.job)
        jobs = jobBoard.jobs
        persistJobs()
        clearControlProblem()
        run(routine, manual: true, existingJob: id)
    }

    func cancelJob(_ id: UUID) {
        guard let job = jobBoard.jobs.first(where: { $0.id == id }) else { return }
        let pressed = AssistantControlBoard.press(.cancel, job: job)
        guard pressed.changed else {
            problem = pressed.note
            return
        }
        jobBoard.replace(pressed.job)
        jobs = jobBoard.jobs
        persistJobs()
        clearControlProblem()
    }

    // MARK: Running

    /// Runs whatever is due now, then arms the scheduler for the next one.
    /// A paused, stopped, or off routine is not due, even if its enabled bit was left on.
    func runDue() {
        let now = Date()
        for routine in RoutinePlanner.due(routines, now: now) where !running.contains(routine.id) {
            guard AssistantControlBoard.keepsSchedule(status(for: routine)) else { continue }
            guard let slot = routine.schedule.missed(lastRun: routine.lastRun, created: routine.created, now: now),
                  relaunchGuard.shouldRun(routine: routine, scheduled: slot) else { continue }
            relaunchGuard.markRan(routineID: routine.id, scheduled: slot)
            run(routine)
        }
        armScheduler()
    }

    func run(_ routine: Routine, manual: Bool = false, existingJob: UUID? = nil) {
        guard !running.contains(routine.id) else { return }
        running.insert(routine.id)
        mark(routine.id, ranAt: Date())
        let jobID = existingJob ?? beginJob(for: routine)
        Task {
            let result = await Self.execute(routine)
            running.remove(routine.id)
            let run = RoutineRun(routineID: routine.id, routineName: routine.name, date: Date(), engine: result.engine?.rawValue,
                                 output: result.text, failed: result.failed)
            runs.insert(run, at: 0)
            persist()
            if let jobID { finishJob(jobID, name: routine.name, output: run.output, failed: run.failed) }
            showCard(run, manual: manual)
        }
    }

    private static func execute(_ routine: Routine) async -> (text: String, engine: RouterEngine?, failed: Bool) {
        let settings = RouterSettings.shared
        let decision = ModelRouter.route(task: RouterTask.classify(routine.prompt), installed: Set(settings.installed.keys),
                                         usage: ModelRouter.usage(from: UsageModel.shared.providers), choice: routine.engine)
        guard let engine = decision.engine else { return (decision.reason, nil, true) }
        let provider: BrainProvider = if engine == .claude || settings.installed[engine] == nil {
            ClaudeCLIProvider()
        } else {
            CLIEngineProvider(engine: engine, path: settings.installed[engine]!)
        }
        let request = BrainRequest(transcript: routine.prompt, axSummary: VoiceTurnController.context(), systemPrompt: ChatPrompt.system)
        var parser = ZeusTagStreamParser()
        var text = ""
        do {
            for try await event in provider.send(request) {
                guard case .textDelta(let delta) = event else { continue }
                for case .text(let piece) in parser.feed(delta) { text += piece }
            }
            for case .text(let piece) in parser.finish() { text += piece }
            let answer = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return (answer.isEmpty ? "No answer came back." : answer, engine, answer.isEmpty)
        } catch {
            return (VoiceTurnController.spokenError(error), engine, true)
        }
    }

    private func mark(_ id: UUID, ranAt date: Date) {
        guard let index = routines.firstIndex(where: { $0.id == id }) else { return }
        routines[index].lastRun = date
        persist()
    }

    /// A quiet card (no sound). In full screen or Focus the result waits in history.
    private func showCard(_ run: RoutineRun, manual: Bool) {
        let focused = INFocusStatusCenter.default.authorizationStatus == .authorized
            && INFocusStatusCenter.default.focusStatus.isFocused == true
        guard manual || ProactiveQuiet.allowsCard(fullScreen: FullScreenDetector.frontAppIsFullScreen(), focusActive: focused) else { return }
        card.show(run)
    }

    private func armScheduler() {
        scheduler?.invalidate()
        scheduler = nil
        let eligible = routines.filter { AssistantControlBoard.keepsSchedule(status(for: $0)) }
        guard let next = RoutinePlanner.nextWake(eligible, now: Date()) else { return }
        let activity = NSBackgroundActivityScheduler(identifier: "app.zeus.mac.routines")
        activity.repeats = false
        activity.interval = max(next.timeIntervalSinceNow, 60)
        activity.tolerance = 60
        activity.qualityOfService = .utility
        activity.schedule { completion in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { RoutineRunner.shared.runDue() }
                completion(.finished)
            }
        }
        scheduler = activity
    }

    private func persist() {
        if !saveBlocked {
            do {
                try store.save(.init(routines: routines, runs: runs))
                if problem?.hasPrefix("Couldn't save your routines") == true { problem = nil }
            } catch {
                problem = "Couldn't save your routines: \(error.localizedDescription)"
                NSLog("Zeus routines: %@", problem ?? "")
            }
        }
        runs = Array(runs.prefix(RoutineStore.historyLimit))
        armScheduler()
    }

    private func record(for routine: Routine) -> AssistantRoutineGate.Record {
        let status = status(for: routine)
        if routine.enabled, status == .scheduled || status == .running {
            return RoutineControlBridge.record(routine: routine, status: status == .running ? .scheduled : status,
                                               timeZone: .current, now: Date(), ranSlotIDs: [])
        }
        return AssistantRoutineGate.Record(id: routine.id, status: status, timeZoneID: TimeZone.current.identifier,
                                           frequencySummary: routine.schedule.summary)
    }

    private func setSchedule(_ enabled: Bool, id: UUID, status: AssistantRoutineGate.Status) {
        guard let index = routines.firstIndex(where: { $0.id == id }) else { return }
        routines[index].enabled = enabled
        controlStatus[id] = status
        persistControl()
        persist()
        clearControlProblem()
    }

    private func clearControlProblem() {
        guard let problem else { return }
        if problem.hasPrefix("Couldn't save") || problem.hasPrefix("Your routines")
            || problem.hasPrefix("Your jobs") || problem.hasPrefix("Your routine controls") { return }
        self.problem = nil
    }

    private struct RoutineControlFile: Codable {
        var status: [String: String]
    }

    private func loadControl() {
        guard let data = try? Data(contentsOf: controlURL) else { return }
        guard let file = try? JSONDecoder().decode(RoutineControlFile.self, from: data) else {
            controlBlocked = true
            problem = "Your routine controls couldn't be read, so pause and stop were left as they are."
            return
        }
        var parsed: [UUID: AssistantRoutineGate.Status] = [:]
        for (key, raw) in file.status {
            guard let id = UUID(uuidString: key), let status = AssistantRoutineGate.Status(rawValue: raw) else { continue }
            parsed[id] = status
        }
        controlStatus = parsed
    }

    /// A paused routine must not stay enabled, and a scheduled one must not stay off.
    private func repairControl() {
        guard !controlBlocked else { return }
        var changed = false
        for index in routines.indices {
            let id = routines[index].id
            guard var status = controlStatus[id] else { continue }
            if status == .running { status = .scheduled }
            let enabled = AssistantControlBoard.keepsSchedule(status)
            if routines[index].enabled != enabled {
                routines[index].enabled = enabled
                changed = true
            }
            if controlStatus[id] != status {
                controlStatus[id] = status
                changed = true
            }
        }
        guard changed else { return }
        persistControl()
        persist()
    }

    private func persistControl() {
        guard !controlBlocked else { return }
        let file = RoutineControlFile(status: Dictionary(uniqueKeysWithValues: controlStatus.map { ($0.key.uuidString, $0.value.rawValue) }))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(file) else {
            problem = "Couldn't save routine controls."
            return
        }
        do {
            try FileManager.default.createDirectory(at: controlURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: controlURL, options: .atomic)
        } catch {
            problem = "Couldn't save routine controls."
        }
    }

    private func loadJobs() {
        jobBoard = AssistantJobBoard.load(from: jobURL)
        jobsUnreadable = jobBoard.unreadable
        if jobBoard.unreadable {
            problem = "Your jobs file couldn't be read, so it was left alone."
            return
        }
        if jobBoard.recover() { persistJobs() }
        jobs = jobBoard.jobs
    }

    private func persistJobs() {
        guard !jobBoard.unreadable else { return }
        switch jobBoard.saved(to: jobURL) {
        case .success(let saved):
            jobBoard = saved
            jobs = saved.jobs
            jobsUnreadable = false
        case .failure:
            jobsUnreadable = true
            problem = "Couldn't save jobs."
        }
    }

    private func beginJob(for routine: Routine) -> UUID? {
        guard !jobBoard.unreadable else { return nil }
        let jobID = UUID()
        var job = AssistantJobLedger.Job(id: jobID, goal: routine.name, scope: "routine:\(routine.id.uuidString)",
                                         idempotencyKey: "\(routine.id.uuidString.lowercased())-\(jobID.uuidString.lowercased())")
        job = AssistantJobLedger.reduce(job, .queue).job
        job = AssistantJobLedger.reduce(job, .start).job
        jobBoard.replace(job)
        persistJobs()
        return job.id
    }

    private func finishJob(_ id: UUID, name: String, output: String, failed: Bool) {
        guard let current = jobBoard.jobs.first(where: { $0.id == id }) else { return }
        let card = AssistantControlBoard.routineResult(name: name, output: String(output.prefix(2000)), failed: failed)
        let reduced = AssistantJobLedger.reduce(current, .complete(card))
        guard reduced.job.phase == .completed else { return }
        jobBoard.replace(reduced.job)
        persistJobs()
    }

    private static func routineID(in scope: String) -> UUID? {
        let prefix = "routine:"
        guard scope.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(scope.dropFirst(prefix.count)))
    }
}

// MARK: Result card

@MainActor
final class RoutineCardWindow {
    private var panel: BriefPanel?
    private var dismissal: DispatchWorkItem?
    private var visible = false

    func show(_ run: RoutineRun) {
        let panel = self.panel ?? {
            let panel = BriefPanel(contentRect: CGRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
            panel.level = .statusBar
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.onEscape = { [weak self] in self?.hide() }
            return panel
        }()
        panel.contentView = FirstMouseHostingView(rootView: RoutineCardView(run: run, dismiss: { [weak self] in self?.hide() }))
        let size = panel.contentView?.fittingSize ?? CGSize(width: 400, height: 200)
        if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            panel.setFrame(CGRect(x: visible.maxX - size.width - 16, y: visible.maxY - size.height - 12, width: size.width, height: size.height), display: true)
        }
        panel.orderFrontRegardless()
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: "Routine \(run.routineName) finished",
            .priority: NSAccessibilityPriorityLevel.low.rawValue,
        ])
        dismissal?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.hide() } }
        dismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 45, execute: work)
        self.panel = panel
        visible = true
    }

    var isShowing: Bool { visible }

    func hide() {
        dismissal?.cancel()
        dismissal = nil
        panel?.orderOut(nil)
        visible = false
    }
}

struct RoutineCardView: View {
    let run: RoutineRun
    let dismiss: () -> Void

    private var resultFace: AssistantControlBoard.ResultControls {
        AssistantControlBoard.resultControls(AssistantControlBoard.routineResult(name: run.routineName, output: run.output, failed: run.failed))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: run.failed ? "exclamationmark.triangle.fill" : "clock.arrow.circlepath")
                    .foregroundStyle(run.failed ? Theme.ember : Theme.bolt).accessibilityHidden(true)
                Text(run.routineName).font(.system(size: 13.5, weight: .bold, design: .rounded)).foregroundStyle(Theme.cloudPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let engine = run.engine.flatMap(RouterEngine.init(rawValue:)) { RouterEngineBadge(engine: engine, reason: nil) }
                Spacer()
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.cloudQuiet)
                        .frame(width: 22, height: 22).contentShape(Circle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Dismiss")
                .keyboardShortcut(.cancelAction)
            }
            MarkdownBlocksView(text: String(run.output.prefix(600)), size: 12, color: run.failed ? Theme.danger : Theme.cloudPrimary)
                .lineLimit(8)
            Text(resultFace.confirmation)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.cloudSecondary)
                .accessibilityLabel(resultFace.confirmation)
            HStack {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(run.output, forType: .string)
                }
                .accessibilityLabel("Copy")
                Button("Save to Brain…") { BrainCaptureWindow.shared.show(title: run.routineName, body: run.output, source: "routine") }
                    .accessibilityLabel("Save to Brain")
                Spacer()
            }
            .buttonStyle(PlainTextButtonStyle())
            .font(TopBarStyle.label(11, .semibold))
            .foregroundStyle(Theme.cloudSecondary)
        }
        .padding(14)
        .frame(width: 400)
        .background(Theme.storm.opacity(0.96), in: RoundedRectangle(cornerRadius: Theme.panelRadius + 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.panelRadius + 4, style: .continuous).strokeBorder(TopBarStyle.tileStroke))
        .preferredColorScheme(.dark)
    }
}

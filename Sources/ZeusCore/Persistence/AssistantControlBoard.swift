import Foundation

/// Buttons for memory, jobs, routines, and result cards. Each press goes through the
/// existing gate. A schedule change is not a run, a waiting job is not finished, and a
/// draft is not described as a confirmed change. This is not a digest.
public enum AssistantControlBoard {
    public struct MemoryRow: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var text: String
        public var kind: String

        public init(id: UUID, text: String, kind: String) {
            self.id = id
            self.text = text
            self.kind = kind
        }
    }

    public struct MemoryControls: Equatable, Sendable {
        public var enabled: Bool
        public var rows: [MemoryRow]
        public var explanation: String
        /// Remember and edit stay off while memory is off. Delete stays available.
        public var remember: Bool

        public init(enabled: Bool, rows: [MemoryRow], explanation: String, remember: Bool) {
            self.enabled = enabled
            self.rows = rows
            self.explanation = explanation
            self.remember = remember
        }
    }

    public struct JobPressResult: Equatable, Sendable {
        public var job: AssistantJobLedger.Job
        public var note: String
        public var changed: Bool

        public init(job: AssistantJobLedger.Job, note: String, changed: Bool) {
            self.job = job
            self.note = note
            self.changed = changed
        }
    }

    public enum JobPress: Equatable, Sendable {
        case resume, cancel
    }

    public struct JobControls: Equatable, Sendable {
        public var phase: String
        public var goal: String
        public var waiting: String?
        public var resume: Bool
        public var cancel: Bool
        public var result: ResultControls?

        public init(phase: String, goal: String, waiting: String?, resume: Bool, cancel: Bool, result: ResultControls?) {
            self.phase = phase
            self.goal = goal
            self.waiting = waiting
            self.resume = resume
            self.cancel = cancel
            self.result = result
        }
    }

    public struct ResultControls: Equatable, Sendable {
        public var kind: String
        public var title: String
        public var detail: String
        public var confirmation: String
        public var copy: Bool
        public var open: Bool
        public var openDestination: String?

        public init(kind: String, title: String, detail: String, confirmation: String, copy: Bool, open: Bool, openDestination: String?) {
            self.kind = kind
            self.title = title
            self.detail = detail
            self.confirmation = confirmation
            self.copy = copy
            self.open = open
            self.openDestination = openDestination
        }
    }

    public struct RoutineControls: Equatable, Sendable {
        public var status: String
        public var pause: Bool
        public var resume: Bool
        public var stop: Bool
        public var runNow: Bool
        public var change: Bool
        public var detail: String

        public init(status: String, pause: Bool, resume: Bool, stop: Bool, runNow: Bool, change: Bool, detail: String) {
            self.status = status
            self.pause = pause
            self.resume = resume
            self.stop = stop
            self.runNow = runNow
            self.change = change
            self.detail = detail
        }
    }

    public static func memoryControls(_ held: AssistantMemoryGate.Held) -> MemoryControls {
        let rows = held.store.rules.map { MemoryRow(id: $0.id, text: $0.text, kind: "Rule") }
            + held.store.facts.map { MemoryRow(id: $0.id, text: $0.text, kind: "Preference") }
        let retention = AssistantMemoryGate.retention(held)
        return MemoryControls(enabled: held.enabled, rows: rows, explanation: retention.explanation, remember: held.enabled)
    }

    /// The Remember button is the person's approval. Screen text has no button here.
    public static func remember(_ text: String, held: inout AssistantMemoryGate.Held) -> AssistantMemoryGate.Outcome {
        AssistantMemoryGate.remember(text, scope: .preference, userApproved: true, held: &held)
    }

    public static func edit(id: UUID, replacement: String, held: inout AssistantMemoryGate.Held) -> AssistantMemoryGate.Outcome {
        AssistantMemoryGate.editPreference(id: id, replacement: replacement, userApproved: true, held: &held)
    }

    public static func delete(id: UUID, held: inout AssistantMemoryGate.Held) -> AssistantMemoryGate.Outcome {
        AssistantMemoryGate.deletePreference(id: id, held: &held)
    }

    public static func setMemory(enabled: Bool, held: inout AssistantMemoryGate.Held) {
        held.enabled = enabled
    }

    public static func jobControls(_ job: AssistantJobLedger.Job) -> JobControls {
        JobControls(phase: phaseTitle(job.phase), goal: job.goal, waiting: job.waitingCondition,
                    resume: job.phase == .waitingForUser || job.phase == .interrupted,
                    cancel: !terminal(job.phase),
                    result: job.result.map(resultControls))
    }

    /// Resume or cancel. There is no control that completes a job, so a job that is waiting stays waiting.
    public static func press(_ press: JobPress, job: AssistantJobLedger.Job) -> JobPressResult {
        let event: AssistantJobLedger.Event = press == .resume ? .resume : .cancel
        let reduced = AssistantJobLedger.reduce(job, event)
        if let reason = reduced.effects.compactMap({ effect -> String? in
            if case .blocked(let reason) = effect { return reason }
            return nil
        }).first {
            return JobPressResult(job: job, note: reason, changed: false)
        }
        let note = press == .resume ? "Running again." : "Canceled."
        return JobPressResult(job: reduced.job, note: note, changed: true)
    }

    public static func resultControls(_ card: AssistantJobLedger.ResultCard) -> ResultControls {
        let destination = card.openedDestination()
        let words: (kind: String, confirmation: String)
        switch card.kind {
        case .draft:
            words = ("Draft", "Draft. Nothing was sent.")
        case .blocker:
            words = ("Blocked", "Blocked. Nothing was changed.")
        case .confirmedChange:
            words = ("Confirmed change", "Confirmed change.")
        case .finding:
            words = ("Finding", "Finding. Nothing was changed.")
        case .file:
            words = ("File", "File.")
        }
        let detail = card.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        return ResultControls(kind: words.kind, title: card.title, detail: card.detail, confirmation: words.confirmation,
                              copy: !detail.isEmpty, open: destination != nil, openDestination: destination)
    }

    /// A routine result is a finding when it finished and a blocker when it did not. Neither is a confirmed change.
    public static func routineResult(name: String, output: String, failed: Bool) -> AssistantJobLedger.ResultCard {
        AssistantJobLedger.ResultCard(kind: failed ? .blocker : .finding,
                                      title: failed ? "Didn't finish" : "Finished",
                                      detail: output,
                                      destination: nil)
    }

    public static func routineControls(_ record: AssistantRoutineGate.Record) -> RoutineControls {
        let status = record.status
        return RoutineControls(status: statusTitle(status),
                               pause: status == .scheduled,
                               resume: status == .paused || status == .failed,
                               stop: status != .inactive && status != .stopped,
                               runNow: status == .scheduled || status == .paused,
                               change: status == .scheduled || status == .paused,
                               detail: "\(record.frequencySummary). \(record.timeZoneID).")
    }

    /// The button is the person asking. A schedule or a change does not move the routine to running.
    public static func press(_ command: AssistantRoutineGate.Command, record: AssistantRoutineGate.Record) -> AssistantRoutineGate.Decision {
        AssistantRoutineGate.apply(command, intendedID: record.id, userAsked: true, to: record)
    }

    /// Scheduled and running keep the existing planner armed. Paused, stopped, failed, and off do not.
    public static func keepsSchedule(_ status: AssistantRoutineGate.Status) -> Bool {
        switch status {
        case .scheduled, .running: true
        case .inactive, .paused, .failed, .stopped: false
        }
    }

    private static func phaseTitle(_ phase: AssistantJobLedger.Phase) -> String {
        switch phase {
        case .draft: "Draft"
        case .queued: "Queued"
        case .running: "Running"
        case .waitingForUser: "Waiting for you"
        case .completed: "Finished"
        case .failed: "Didn't finish"
        case .canceled: "Canceled"
        case .interrupted: "Interrupted"
        }
    }

    private static func statusTitle(_ status: AssistantRoutineGate.Status) -> String {
        switch status {
        case .inactive: "Off"
        case .scheduled: "Scheduled"
        case .running: "Running"
        case .paused: "Paused"
        case .failed: "Didn't finish"
        case .stopped: "Stopped"
        }
    }

    private static func terminal(_ phase: AssistantJobLedger.Phase) -> Bool {
        switch phase {
        case .completed, .failed, .canceled: true
        case .draft, .queued, .running, .waitingForUser, .interrupted: false
        }
    }
}

/// On-disk job list. A file that cannot be read is left in place.
public struct AssistantJobBoard: Equatable, Sendable {
    public var generation: Int
    public var jobs: [AssistantJobLedger.Job]
    public var unreadable: Bool

    public init(generation: Int, jobs: [AssistantJobLedger.Job], unreadable: Bool) {
        self.generation = generation
        self.jobs = jobs
        self.unreadable = unreadable
    }

    public static func load(from url: URL) -> AssistantJobBoard {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return AssistantJobBoard(generation: 0, jobs: [], unreadable: false)
        }
        switch AssistantJobLedger.load(from: url) {
        case .success(let snapshot):
            return AssistantJobBoard(generation: snapshot.generation, jobs: snapshot.jobs, unreadable: false)
        case .failure:
            return AssistantJobBoard(generation: 0, jobs: [], unreadable: true)
        }
    }

    public func saved(to url: URL) -> Result<AssistantJobBoard, AssistantJobLedger.FileFailure> {
        guard !unreadable else { return .failure(.unreadable) }
        switch AssistantJobLedger.save(jobs, to: url, expecting: generation) {
        case .success(let snapshot):
            return .success(AssistantJobBoard(generation: snapshot.generation, jobs: snapshot.jobs, unreadable: false))
        case .failure(let failure):
            return .failure(failure)
        }
    }

    /// A job that was still running when the app quit becomes interrupted. A job waiting on the person stays waiting.
    public mutating func recover() -> Bool {
        guard !unreadable else { return false }
        var changed = false
        jobs = jobs.map { job in
            let reduced = AssistantJobLedger.reduce(job, .recover)
            if reduced.job != job { changed = true }
            return reduced.job
        }
        return changed
    }

    public mutating func replace(_ job: AssistantJobLedger.Job, limit: Int = 30) {
        guard !unreadable else { return }
        if let index = jobs.firstIndex(where: { $0.id == job.id }) {
            jobs[index] = job
        } else {
            jobs.insert(job, at: 0)
        }
        jobs = Self.trimmed(jobs, limit: limit)
    }

    public static func trimmed(_ jobs: [AssistantJobLedger.Job], limit: Int = 30) -> [AssistantJobLedger.Job] {
        let open = Set<AssistantJobLedger.Phase>([.draft, .queued, .running, .waitingForUser, .interrupted])
        let openJobs = jobs.filter { open.contains($0.phase) }
        if openJobs.count >= limit { return openJobs }
        let closed = jobs.filter { !open.contains($0.phase) }
        return openJobs + Array(closed.prefix(limit - openJobs.count))
    }
}

/// Whether answers may use saved preferences. A missing file stays on, which is how answers worked before the switch.
public enum AssistantMemorySwitch {
    public static func url(beside memory: URL) -> URL {
        memory.deletingLastPathComponent().appendingPathComponent("user-memory-enabled")
    }

    public static func isOn(at url: URL) -> Bool {
        guard let data = GuidanceFile.read(url), let text = String(data: data, encoding: .utf8) else { return true }
        return text.trimmingCharacters(in: .whitespacesAndNewlines) != "off"
    }

    public static func write(_ on: Bool, to url: URL) -> Bool {
        GuidanceFile.write(Data((on ? "on\n" : "off\n").utf8), to: url)
    }
}

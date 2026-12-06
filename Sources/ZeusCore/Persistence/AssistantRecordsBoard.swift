import Foundation

/// Controls for the memory, job, routine, and result-card records.
///
/// Remember, edit, delete, pause, schedule, and open run only when the person uses the
/// control. A keystroke is not a save. A suggestion is not a job. A draft card does not
/// open. Scheduling does not run the routine, and opening a card does not open a file
/// or send anything. This is not a digest.
public struct AssistantRecordsBoard: Equatable, Sendable {
    public struct PreferenceRow: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var text: String
        public var kind: String
        public var voiceOverLabel: String

        public init(id: UUID, text: String, kind: String, voiceOverLabel: String) {
            self.id = id
            self.text = text
            self.kind = kind
            self.voiceOverLabel = voiceOverLabel
        }
    }

    public struct CardFace: Equatable, Sendable {
        public var kind: String
        public var title: String
        public var detail: String
        public var status: String
        public var canOpen: Bool
        public var openLabel: String

        public init(kind: String, title: String, detail: String, status: String, canOpen: Bool, openLabel: String) {
            self.kind = kind
            self.title = title
            self.detail = detail
            self.status = status
            self.canOpen = canOpen
            self.openLabel = openLabel
        }
    }

    public struct JobRow: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var goal: String
        public var scope: String
        public var phase: String
        public var progress: String
        public var waiting: String
        public var statusLine: String
        public var card: CardFace?
        public var voiceOverLabel: String

        public init(id: UUID, goal: String, scope: String, phase: String, progress: String, waiting: String,
                    statusLine: String, card: CardFace?, voiceOverLabel: String) {
            self.id = id
            self.goal = goal
            self.scope = scope
            self.phase = phase
            self.progress = progress
            self.waiting = waiting
            self.statusLine = statusLine
            self.card = card
            self.voiceOverLabel = voiceOverLabel
        }
    }

    public struct SuggestionRow: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var outcome: String
        public var selected: Bool
        public var voiceOverLabel: String

        public init(id: String, title: String, outcome: String, selected: Bool, voiceOverLabel: String) {
            self.id = id
            self.title = title
            self.outcome = outcome
            self.selected = selected
            self.voiceOverLabel = voiceOverLabel
        }
    }

    public struct RoutineRow: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var frequency: String
        public var timeZoneID: String
        public var nextRun: String
        public var status: String
        public var missedPolicy: String
        public var summary: String
        public var primary: String
        public var canCatchUp: Bool
        public var voiceOverLabel: String

        public init(id: UUID, frequency: String, timeZoneID: String, nextRun: String, status: String,
                    missedPolicy: String, summary: String, primary: String, canCatchUp: Bool, voiceOverLabel: String) {
            self.id = id
            self.frequency = frequency
            self.timeZoneID = timeZoneID
            self.nextRun = nextRun
            self.status = status
            self.missedPolicy = missedPolicy
            self.summary = summary
            self.primary = primary
            self.canCatchUp = canCatchUp
            self.voiceOverLabel = voiceOverLabel
        }
    }

    public struct Screen: Equatable, Sendable {
        public var memoryOn: Bool
        public var retention: String
        public var rememberDraft: String
        public var preferences: [PreferenceRow]
        public var preferenceEmpty: String
        public var jobs: [JobRow]
        public var jobEmpty: String
        public var suggestions: [SuggestionRow]
        public var routines: [RoutineRow]
        public var routineEmpty: String
        public var notice: String
        public var focusOrder: [String]
        public var reducedMotion: Bool
        /// "Immediate" when Reduce Motion is on. Otherwise the row is already current and motion only explains it.
        public var motion: String
        public var rowsCommitted: Bool
        public var openedDestination: String?
        public var pendingRequest: String?
        public var editingID: UUID?
        public var revision: Int
        public var textContrast: Double
        public var usesTextNotColorAlone: Bool

        public init(memoryOn: Bool, retention: String, rememberDraft: String, preferences: [PreferenceRow],
                    preferenceEmpty: String, jobs: [JobRow], jobEmpty: String, suggestions: [SuggestionRow],
                    routines: [RoutineRow], routineEmpty: String, notice: String, focusOrder: [String],
                    reducedMotion: Bool, motion: String, rowsCommitted: Bool, openedDestination: String?,
                    pendingRequest: String?, editingID: UUID?, revision: Int, textContrast: Double,
                    usesTextNotColorAlone: Bool) {
            self.memoryOn = memoryOn
            self.retention = retention
            self.rememberDraft = rememberDraft
            self.preferences = preferences
            self.preferenceEmpty = preferenceEmpty
            self.jobs = jobs
            self.jobEmpty = jobEmpty
            self.suggestions = suggestions
            self.routines = routines
            self.routineEmpty = routineEmpty
            self.notice = notice
            self.focusOrder = focusOrder
            self.reducedMotion = reducedMotion
            self.motion = motion
            self.rowsCommitted = rowsCommitted
            self.openedDestination = openedDestination
            self.pendingRequest = pendingRequest
            self.editingID = editingID
            self.revision = revision
            self.textContrast = textContrast
            self.usesTextNotColorAlone = usesTextNotColorAlone
        }
    }

    public static let preferenceEmpty = "Nothing saved. A preference is stored only when you approve it. Screen text is not stored."
    public static let jobEmpty = "No jobs."
    public static let routineEmpty = "No routines. A routine changes only when you ask."

    public var memory: AssistantMemoryGate.Held
    public var jobs: [AssistantJobLedger.Job]
    public var suggestions: [AssistantJobLedger.Suggestion]
    public var routines: [AssistantRoutineGate.Record]
    public var reducedMotion: Bool
    public var macOnline: Bool
    public var notice: String
    public var openedDestination: String?
    public var pendingRequest: String?
    public var draftRemember: String
    public var editingID: UUID?
    public var editDraft: String
    public var routineFrequency: String
    public var routineNextRun: Date?
    public var revision: Int

    private var suggestionOutcomes: [String: String]
    private var selectedSuggestionIDs: [String]

    public init(memory: AssistantMemoryGate.Held = AssistantMemoryGate.Held(),
                jobs: [AssistantJobLedger.Job] = [],
                suggestions: [AssistantJobLedger.Suggestion] = [],
                routines: [AssistantRoutineGate.Record] = []) {
        self.memory = memory
        self.jobs = jobs
        self.suggestions = suggestions
        self.routines = routines
        self.reducedMotion = false
        self.macOnline = true
        self.notice = ""
        self.openedDestination = nil
        self.pendingRequest = nil
        self.draftRemember = ""
        self.editingID = nil
        self.editDraft = ""
        self.routineFrequency = ""
        self.routineNextRun = nil
        self.revision = 0
        self.suggestionOutcomes = [:]
        self.selectedSuggestionIDs = []
    }

    public func screen() -> Screen { screen(reducedMotion: reducedMotion) }

    public func screen(reducedMotion: Bool) -> Screen {
        let preferences = preferenceRows()
        let jobRows = jobs.map(Self.jobRow)
        let suggestionRows = suggestions.compactMap { self.suggestionRow($0) }
        let routineRows = routines.map(Self.routineRow)
        let contrast = GuidancePrivacyLog.contrastRatio(GuidancePrivacyLog.instructionInk, GuidancePrivacyLog.instructionPaper)
        return Screen(memoryOn: memory.enabled, retention: AssistantMemoryGate.retention(memory).explanation,
                      rememberDraft: draftRemember, preferences: preferences,
                      preferenceEmpty: preferences.isEmpty ? Self.preferenceEmpty : "",
                      jobs: jobRows, jobEmpty: jobRows.isEmpty ? Self.jobEmpty : "",
                      suggestions: suggestionRows, routines: routineRows,
                      routineEmpty: routineRows.isEmpty ? Self.routineEmpty : "",
                      notice: notice, focusOrder: controlIDs(), reducedMotion: reducedMotion,
                      motion: reducedMotion ? "Immediate" : "Already shown", rowsCommitted: true,
                      openedDestination: openedDestination, pendingRequest: pendingRequest, editingID: editingID,
                      revision: revision, textContrast: contrast, usesTextNotColorAlone: true)
    }

    /// The field contents. Nothing is stored.
    public mutating func stageRemember(_ text: String) -> Screen {
        draftRemember = text
        notice = ""
        return bump()
    }

    /// The Remember control. The person has approved this text by pressing it.
    @discardableResult
    public mutating func remember(_ text: String) -> Screen {
        draftRemember = text
        return commitRemember()
    }

    @discardableResult
    public mutating func commitRemember() -> Screen {
        let outcome = AssistantMemoryGate.remember(draftRemember, scope: .preference, userApproved: true, held: &memory)
        switch outcome {
        case .kept:
            notice = "Saved."
            draftRemember = ""
        case .refused(let reason):
            notice = reason
            if Self.dropsSecret(reason) { draftRemember = "" }
        }
        return bump()
    }

    public mutating func setMemory(enabled: Bool) -> Screen {
        memory.enabled = enabled
        if !enabled {
            editingID = nil
            editDraft = ""
        }
        notice = enabled ? "Memory is on." : "Memory is off."
        return bump()
    }

    public mutating func beginEdit(_ id: UUID) -> Screen {
        guard memory.enabled else {
            notice = "Memory is off."
            return bump()
        }
        guard let text = preferenceText(id) else {
            notice = "No matching preference."
            return bump()
        }
        editingID = id
        editDraft = text
        notice = ""
        return bump()
    }

    public mutating func commitEdit(_ text: String) -> Screen {
        guard let id = editingID else {
            notice = "Choose a preference to edit."
            return bump()
        }
        let outcome = AssistantMemoryGate.edit(id: id, replacement: text, userApproved: true, held: &memory)
        switch outcome {
        case .kept:
            notice = "Saved."
            editingID = nil
            editDraft = ""
        case .refused(let reason):
            notice = reason
            if Self.dropsSecret(reason) {
                editingID = nil
                editDraft = ""
            } else {
                editDraft = text
            }
        }
        return bump()
    }

    public mutating func cancelEdit() -> Screen {
        editingID = nil
        editDraft = ""
        notice = ""
        return bump()
    }

    public mutating func deletePreference(_ id: UUID) -> Screen {
        if editingID == id {
            editingID = nil
            editDraft = ""
        }
        switch AssistantMemoryGate.deletePreference(id: id, held: &memory) {
        case .kept: notice = "Deleted."
        case .refused(let reason): notice = reason
        }
        return bump()
    }

    /// Screen text cannot become a preference, including when a caller offers it to this list.
    public mutating func offerScreen(_ text: String) -> Screen {
        let outcome = AssistantMemoryGate.learnScreen(text, held: &memory)
        if case .refused(let reason) = outcome { notice = reason }
        return bump()
    }

    /// The transcript text cannot approve itself.
    public mutating func offerTranscript(_ text: String) -> Screen {
        let approved = AssistantMemoryGate.userApproved(fromUntrusted: text)
        let outcome = AssistantMemoryGate.learnTranscript(text, userApproved: approved, held: &memory)
        if case .refused(let reason) = outcome { notice = reason }
        return bump()
    }

    public mutating func resumeJob(_ id: UUID) -> Screen {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else {
            notice = "That job is not on this list."
            return bump()
        }
        let reduced = AssistantJobLedger.reduce(jobs[index], .resume)
        jobs[index] = reduced.job
        notice = jobs[index].phase == .running ? "Running." : Self.effectNotice(reduced.effects)
        return bump()
    }

    public mutating func cancelJob(_ id: UUID) -> Screen {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else {
            notice = "That job is not on this list."
            return bump()
        }
        let reduced = AssistantJobLedger.reduce(jobs[index], .cancel)
        jobs[index] = reduced.job
        openedDestination = nil
        if case .blocked(let reason) = reduced.effects.first {
            notice = reason
        } else if jobs[index].phase == .canceled {
            notice = "Canceled."
        } else {
            notice = Self.effectNotice(reduced.effects)
        }
        return bump()
    }

    /// Records the destination the card is allowed to show. Nothing is opened or sent.
    public mutating func openCard(_ id: UUID) -> Screen {
        guard let job = jobs.first(where: { $0.id == id }) else {
            notice = "That job is not on this list."
            return bump()
        }
        guard let card = job.result, let destination = card.openedDestination() else {
            openedDestination = nil
            notice = Self.openRefusal(job.result)
            return bump()
        }
        openedDestination = destination
        notice = "Shown destination: \(destination). Nothing was opened."
        return bump()
    }

    /// Looking at a suggestion does not select it.
    public func previewSuggestion(_ id: String) -> AssistantJobLedger.SuggestionSelection? {
        guard let suggestion = suggestions.first(where: { $0.id == id }) else { return nil }
        return AssistantJobLedger.select(suggestion, chosen: false)
    }

    public mutating func selectSuggestion(_ id: String) -> Screen {
        guard let suggestion = suggestions.first(where: { $0.id == id }) else {
            notice = "That suggestion is not on this list."
            return bump()
        }
        if !selectedSuggestionIDs.contains(id) { selectedSuggestionIDs.append(id) }
        switch AssistantJobLedger.select(suggestion, chosen: true) {
        case .request(_, let title):
            pendingRequest = title
            suggestionOutcomes[id] = "Ready: \(title). Nothing has run."
            notice = "Ready: \(title). Nothing has run."
        case .blocked(let reason):
            suggestionOutcomes[id] = reason
            notice = reason
        case nil:
            notice = "Does nothing until you choose it."
        }
        return bump()
    }

    public mutating func addRoutine(timeZoneID: String) -> Screen {
        let zone = timeZoneID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !zone.isEmpty else {
            notice = "A routine needs a time zone."
            return bump()
        }
        routines.append(AssistantRoutineGate.Record(id: UUID(), status: .inactive, timeZoneID: zone, frequencySummary: ""))
        notice = "Added. It is not on the schedule."
        return bump()
    }

    /// The frequency field. Nothing is scheduled.
    public mutating func stageRoutineChange(frequency: String, nextRun: Date?) -> Screen {
        routineFrequency = frequency
        routineNextRun = nextRun
        notice = ""
        return bump()
    }

    public mutating func scheduleRoutine(_ id: UUID, frequency: String, nextRun: Date?, asked: Bool) -> Screen {
        routineFrequency = frequency
        routineNextRun = nextRun
        return apply(.schedule(nextRun: nextRun, frequencySummary: frequency), to: id, asked: asked,
                     success: "Scheduled. It has not run.")
    }

    public mutating func changeRoutine(_ id: UUID, frequency: String, nextRun: Date?, asked: Bool) -> Screen {
        routineFrequency = frequency
        routineNextRun = nextRun
        return apply(.change(nextRun: nextRun, frequencySummary: frequency), to: id, asked: asked,
                     success: "Updated. It has not run.")
    }

    public mutating func pauseRoutine(_ id: UUID, asked: Bool) -> Screen {
        apply(.pause, to: id, asked: asked, success: "Paused.")
    }

    public mutating func resumeRoutine(_ id: UUID, asked: Bool) -> Screen {
        apply(.resume, to: id, asked: asked, success: "Scheduled.")
    }

    public mutating func stopRoutine(_ id: UUID, asked: Bool) -> Screen {
        apply(.stop, to: id, asked: asked, success: "Stopped.")
    }

    public mutating func runRoutine(_ id: UUID, asked: Bool) -> Screen {
        apply(.runNow, to: id, asked: asked, success: "Running. Nothing was sent.")
    }

    public mutating func catchUpRoutine(_ id: UUID, asked: Bool) -> Screen {
        guard asked else {
            notice = "A routine changes only when you ask."
            return bump()
        }
        guard let index = routines.firstIndex(where: { $0.id == id }) else {
            notice = "That is a different routine."
            return bump()
        }
        var record = routines[index]
        let before = record.ranSlotIDs.count
        let runID = AssistantRoutineGate.catchUp(&record, macOnline: macOnline)
        routines[index] = record
        if runID != nil {
            notice = "Catching up one missed run."
        } else if !macOnline {
            notice = "An offline Mac does not catch up until it is online."
        } else if record.ranSlotIDs.count == before {
            notice = "There is no missed run to catch up."
        }
        return bump()
    }

    /// The same action as the named control. A control that is not on the screen does nothing.
    public mutating func activate(_ controlID: String) -> Screen {
        guard controlIDs().contains(controlID) else {
            notice = "That control is not on this screen."
            return bump()
        }
        if controlID == "memory-toggle" { return setMemory(enabled: !memory.enabled) }
        if controlID == "memory-remember" { return commitRemember() }
        if controlID == "preference-cancel" { return cancelEdit() }
        if let id = Self.identifier(controlID, kind: "preference", action: "edit") { return beginEdit(id) }
        if let id = Self.identifier(controlID, kind: "preference", action: "delete") { return deletePreference(id) }
        if let id = Self.identifier(controlID, kind: "preference", action: "commit"), id == editingID {
            return commitEdit(editDraft)
        }
        if let id = Self.identifier(controlID, kind: "job", action: "resume") { return resumeJob(id) }
        if let id = Self.identifier(controlID, kind: "job", action: "cancel") { return cancelJob(id) }
        if let id = Self.identifier(controlID, kind: "job", action: "open") { return openCard(id) }
        if controlID.hasPrefix("suggestion-") {
            return selectSuggestion(String(controlID.dropFirst("suggestion-".count)))
        }
        for action in ["catch-up", "schedule", "change", "pause", "resume", "stop", "run"] {
            guard let id = Self.identifier(controlID, kind: "routine", action: action) else { continue }
            switch action {
            case "catch-up": return catchUpRoutine(id, asked: true)
            case "schedule":
                return scheduleRoutine(id, frequency: routineFrequency, nextRun: routineNextRun, asked: true)
            case "change":
                return changeRoutine(id, frequency: routineFrequency, nextRun: routineNextRun, asked: true)
            case "pause": return pauseRoutine(id, asked: true)
            case "resume": return resumeRoutine(id, asked: true)
            case "stop": return stopRoutine(id, asked: true)
            case "run": return runRoutine(id, asked: true)
            default: break
            }
        }
        notice = "That control is not on this screen."
        return bump()
    }

    public static func stamp(_ date: Date?) -> String {
        guard let date else { return "Not scheduled" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    private mutating func bump() -> Screen {
        revision += 1
        return screen()
    }

    private mutating func apply(_ command: AssistantRoutineGate.Command, to id: UUID, asked: Bool, success: String) -> Screen {
        guard let index = routines.firstIndex(where: { $0.id == id }) else {
            notice = "That is a different routine."
            return bump()
        }
        switch AssistantRoutineGate.apply(command, userAsked: asked, to: routines[index]) {
        case .updated(let record):
            routines[index] = record
            notice = success
        case .refused(let reason):
            notice = reason
        }
        return bump()
    }

    private func controlIDs() -> [String] {
        var order = ["memory-toggle", "memory-remember"]
        for row in preferenceRows() {
            let token = row.id.uuidString
            if memory.enabled {
                if editingID == row.id {
                    order.append("preference-\(token)-commit")
                    order.append("preference-cancel")
                } else {
                    order.append("preference-\(token)-edit")
                }
            }
            order.append("preference-\(token)-delete")
        }
        for job in jobs {
            let token = job.id.uuidString
            if job.phase == .waitingForUser || job.phase == .interrupted {
                order.append("job-\(token)-resume")
            }
            if !Self.terminal(job.phase) { order.append("job-\(token)-cancel") }
            if job.result?.openedDestination() != nil { order.append("job-\(token)-open") }
        }
        for suggestion in suggestions where !suggestion.id.isEmpty && !suggestion.title.isEmpty {
            order.append("suggestion-\(suggestion.id)")
        }
        for routine in routines {
            let token = routine.id.uuidString
            if routine.missedSlot != nil && routine.status == .scheduled {
                order.append("routine-\(token)-catch-up")
            }
            switch routine.status {
            case .inactive, .stopped:
                order.append("routine-\(token)-schedule")
            case .scheduled:
                order.append("routine-\(token)-pause")
                order.append("routine-\(token)-change")
                order.append("routine-\(token)-stop")
                order.append("routine-\(token)-run")
            case .paused:
                order.append("routine-\(token)-resume")
                order.append("routine-\(token)-change")
                order.append("routine-\(token)-stop")
                order.append("routine-\(token)-run")
            case .running:
                order.append("routine-\(token)-stop")
            case .failed:
                order.append("routine-\(token)-resume")
                order.append("routine-\(token)-stop")
            }
        }
        return order
    }

    private func preferenceRows() -> [PreferenceRow] {
        let facts = memory.store.facts.map {
            PreferenceRow(id: $0.id, text: $0.text, kind: "Fact", voiceOverLabel: "Fact. \($0.text)")
        }
        let rules = memory.store.rules.map {
            PreferenceRow(id: $0.id, text: $0.text, kind: "Rule", voiceOverLabel: "Rule. \($0.text)")
        }
        return facts + rules
    }

    private func preferenceText(_ id: UUID) -> String? {
        if let fact = memory.store.facts.first(where: { $0.id == id }) { return fact.text }
        return memory.store.rules.first(where: { $0.id == id })?.text
    }

    private func suggestionRow(_ suggestion: AssistantJobLedger.Suggestion) -> SuggestionRow? {
        guard !suggestion.id.isEmpty, !suggestion.title.isEmpty else { return nil }
        let selected = selectedSuggestionIDs.contains(suggestion.id)
        let outcome = suggestionOutcomes[suggestion.id] ?? "Does nothing until you choose it."
        let label = selected ? "\(suggestion.title). \(outcome)" : "\(suggestion.title). Does nothing until you choose it."
        return SuggestionRow(id: suggestion.id, title: suggestion.title, outcome: outcome, selected: selected,
                             voiceOverLabel: label)
    }

    private static func jobRow(_ job: AssistantJobLedger.Job) -> JobRow {
        let phase = phaseLabel(job.phase)
        let waiting = job.waitingCondition ?? ""
        let statusLine: String
        switch job.phase {
        case .waitingForUser:
            statusLine = waiting.isEmpty ? "Waiting for you." : "Waiting for you. \(waiting)"
        case .running:
            statusLine = job.progress.isEmpty ? "Running. \(job.goal)" : "Running. \(job.progress)"
        case .completed:
            statusLine = "Done. \(job.result?.title ?? job.progress)"
        case .failed:
            statusLine = job.progress.isEmpty ? "Failed." : "Failed. \(job.progress)"
        case .canceled:
            statusLine = "Canceled."
        case .interrupted:
            statusLine = "Interrupted."
        case .queued:
            statusLine = "Queued. \(job.goal)"
        case .draft:
            statusLine = "Draft. \(job.goal)"
        }
        let card = job.result.map(cardFace)
        return JobRow(id: job.id, goal: job.goal, scope: job.scope, phase: phase, progress: job.progress,
                      waiting: waiting, statusLine: statusLine, card: card,
                      voiceOverLabel: "\(statusLine) Scope \(job.scope).")
    }

    private static func cardFace(_ card: AssistantJobLedger.ResultCard) -> CardFace {
        let kind: String
        let status: String
        switch card.kind {
        case .confirmedChange:
            kind = "Confirmed change"
            status = "Confirmed change. \(card.title). \(card.detail)"
        case .draft:
            kind = "Draft"
            status = "Draft. Not sent. \(card.title). \(card.detail)"
        case .finding:
            kind = "Finding"
            status = "Finding. \(card.title). \(card.detail)"
        case .blocker:
            kind = "Blocker"
            status = "Blocked. Needs you. \(card.title). \(card.detail)"
        case .file:
            kind = "File"
            status = "File. \(card.title). \(card.detail)"
        }
        let destination = card.openedDestination()
        return CardFace(kind: kind, title: card.title, detail: card.detail, status: status,
                        canOpen: destination != nil, openLabel: destination.map { "Open \($0)" } ?? "")
    }

    private static func routineRow(_ record: AssistantRoutineGate.Record) -> RoutineRow {
        let frequency = record.frequencySummary.isEmpty ? "No frequency yet" : record.frequencySummary
        let next = stamp(record.nextRun)
        let status = statusLabel(record.status)
        let missed = AssistantRoutineGate.missedPolicy
        let summary = "\(frequency). \(record.timeZoneID). Next run \(next). \(status). \(missed)"
        let primary: String
        switch record.status {
        case .inactive, .stopped: primary = "Schedule"
        case .scheduled: primary = "Pause"
        case .paused, .failed: primary = "Resume"
        case .running: primary = "Stop"
        }
        let canCatchUp = record.missedSlot != nil && record.status == .scheduled
        return RoutineRow(id: record.id, frequency: frequency, timeZoneID: record.timeZoneID, nextRun: next,
                          status: status, missedPolicy: missed, summary: summary, primary: primary,
                          canCatchUp: canCatchUp, voiceOverLabel: summary)
    }

    private static func phaseLabel(_ phase: AssistantJobLedger.Phase) -> String {
        switch phase {
        case .draft: "Draft"
        case .queued: "Queued"
        case .running: "Running"
        case .waitingForUser: "Waiting for you"
        case .completed: "Done"
        case .failed: "Failed"
        case .canceled: "Canceled"
        case .interrupted: "Interrupted"
        }
    }

    private static func statusLabel(_ status: AssistantRoutineGate.Status) -> String {
        switch status {
        case .inactive: "Inactive"
        case .scheduled: "Scheduled"
        case .running: "Running"
        case .paused: "Paused"
        case .failed: "Failed"
        case .stopped: "Stopped"
        }
    }

    private static func terminal(_ phase: AssistantJobLedger.Phase) -> Bool {
        switch phase {
        case .completed, .failed, .canceled: true
        case .draft, .queued, .running, .waitingForUser, .interrupted: false
        }
    }

    private static func effectNotice(_ effects: [AssistantJobLedger.Effect]) -> String {
        guard let effect = effects.first else { return "" }
        switch effect {
        case .run: return "Running."
        case .waitForUser(let condition): return "Waiting for you. \(condition)"
        case .sideEffect: return "That step was committed."
        case .doNotRepeat: return "That step already ran."
        case .show(let card): return card.title
        case .blocked(let reason): return reason
        }
    }

    private static func openRefusal(_ card: AssistantJobLedger.ResultCard?) -> String {
        guard let card else { return "There is no result to open." }
        switch card.kind {
        case .draft: return "A draft does not open."
        case .blocker: return "A blocker does not open."
        case .confirmedChange, .finding, .file: return "That destination does not open."
        }
    }

    private static func dropsSecret(_ reason: String) -> Bool {
        let lower = reason.lowercased()
        return lower.contains("password") || lower.contains("code") || lower.contains("payment")
    }

    private static func identifier(_ controlID: String, kind: String, action: String) -> UUID? {
        let prefix = "\(kind)-"
        let suffix = "-\(action)"
        guard controlID.hasPrefix(prefix), controlID.hasSuffix(suffix) else { return nil }
        return UUID(uuidString: String(controlID.dropFirst(prefix.count).dropLast(suffix.count)))
    }
}

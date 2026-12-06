import Foundation

/// Controls for memory, jobs, routines, and result cards.
///
/// Soft Digests are not part of this surface. Menu-bar toolkit item 754 is not implemented.
/// A press is the person's ask. The board does not open a file, send a message, capture
/// the screen, or write a vault. Save to Brain is only a request the person still has to confirm.
public enum AssistantControlBoard {
    public enum Control: Equatable, Sendable {
        case memoryToggle
        case preferenceEdit(UUID)
        case preferenceDelete(UUID)
        case editCommit
        case editCancel
        case jobResume(UUID)
        case jobCancel(UUID)
        case resultCopy(UUID)
        case resultOpen(UUID)
        case resultSave(UUID)
        case resultDismiss(UUID)
        case resultShow(UUID)
        case routinePause(UUID)
        case routineResume(UUID)
        case routineChange(UUID)
        case routineSchedule(UUID)
        case routineChangeCommit
        case routineChangeCancel
        case routineStop(UUID)
        case routineRunNow(UUID)
        case addRoutine
    }

    public enum Effect: Equatable, Sendable {
        case none
        case copy(String)
        case open(String)
        case saveToBrain(title: String, detail: String)
    }

    public struct Button: Equatable, Sendable {
        public var control: Control
        public var label: String
        public var hint: String
        public var enabled: Bool
        public var primary: Bool
        public var destructive: Bool

        public init(control: Control, label: String, hint: String, enabled: Bool, primary: Bool, destructive: Bool) {
            self.control = control
            self.label = label
            self.hint = hint
            self.enabled = enabled
            self.primary = primary
            self.destructive = destructive
        }
    }

    public enum Editor: Equatable, Sendable {
        case preference, schedule
    }

    public struct Row: Equatable, Sendable {
        public var title: String
        public var status: String
        public var detail: String
        public var buttons: [Button]
        public var editor: Editor?

        public init(title: String, status: String, detail: String, buttons: [Button], editor: Editor? = nil) {
            self.title = title
            self.status = status
            self.detail = detail
            self.buttons = buttons
            self.editor = editor
        }
    }

    public struct Section: Equatable, Sendable {
        public var title: String
        public var rows: [Row]

        public init(title: String, rows: [Row]) {
            self.title = title
            self.rows = rows
        }
    }

    public struct Screen: Equatable, Sendable {
        public var sections: [Section]
        public var announcement: String
        public var voiceOverLabel: String
        public var focus: Control?
        public var focusOrder: [Control]
        public var keyboardActions: [String]
        public var usesTextNotColorAlone: Bool
        public var changeIsImmediate: Bool
        public var textContrast: Double
        public var reduceMotion: Bool

        public init(sections: [Section], announcement: String, voiceOverLabel: String, focus: Control?, focusOrder: [Control],
                    keyboardActions: [String], usesTextNotColorAlone: Bool, changeIsImmediate: Bool, textContrast: Double,
                    reduceMotion: Bool) {
            self.sections = sections
            self.announcement = announcement
            self.voiceOverLabel = voiceOverLabel
            self.focus = focus
            self.focusOrder = focusOrder
            self.keyboardActions = keyboardActions
            self.usesTextNotColorAlone = usesTextNotColorAlone
            self.changeIsImmediate = changeIsImmediate
            self.textContrast = textContrast
            self.reduceMotion = reduceMotion
        }
    }

    public struct ResultOffer: Equatable, Sendable {
        public var kindWord: String
        public var spoken: String
        public var copyText: String?
        public var openDestination: String?
        public var saveTitle: String
        public var saveDetail: String?

        public init(kindWord: String, spoken: String, copyText: String?, openDestination: String?, saveTitle: String, saveDetail: String?) {
            self.kindWord = kindWord
            self.spoken = spoken
            self.copyText = copyText
            self.openDestination = openDestination
            self.saveTitle = saveTitle
            self.saveDetail = saveDetail
        }
    }

    public struct Press: Equatable, Sendable {
        public var state: State
        public var announcement: String
        public var effect: Effect

        public init(state: State, announcement: String, effect: Effect) {
            self.state = state
            self.announcement = announcement
            self.effect = effect
        }
    }

    public enum Key: Equatable, Sendable {
        case next, previous, activate, escape
    }

    public struct State: Equatable, Sendable {
        public var memory: AssistantMemoryGate.Held
        public var memoryReadable: Bool
        public var jobs: [AssistantJobLedger.Job]
        public var jobGeneration: Int
        public var routines: [AssistantRoutineGate.Record]
        public var timeZoneID: String
        public var focus: Control?
        public var editingPreference: UUID?
        public var editDraft: String
        public var editingRoutine: UUID?
        public var frequencyDraft: String
        public var hiddenResults: Set<UUID>
        public var announcement: String
        public var reduceMotion: Bool

        public init(memory: AssistantMemoryGate.Held = AssistantMemoryGate.Held(), memoryReadable: Bool = true,
                    jobs: [AssistantJobLedger.Job] = [], jobGeneration: Int = 0,
                    routines: [AssistantRoutineGate.Record] = [], timeZoneID: String = "UTC", reduceMotion: Bool = false) {
            self.memory = memory
            self.memoryReadable = memoryReadable
            self.jobs = jobs
            self.jobGeneration = jobGeneration
            self.routines = routines
            self.timeZoneID = timeZoneID
            self.focus = .memoryToggle
            self.editingPreference = nil
            self.editDraft = ""
            self.editingRoutine = nil
            self.frequencyDraft = ""
            self.hiddenResults = []
            self.announcement = ""
            self.reduceMotion = reduceMotion
        }

        public var screen: Screen {
            let sections = makeSections()
            let order = sections.flatMap { section in section.rows.flatMap { $0.buttons.map(\.control) } }
            let resolved = focus.flatMap { order.contains($0) ? $0 : nil } ?? order.first
            let name = resolved.flatMap { control in
                sections.flatMap(\.rows).flatMap(\.buttons).first { $0.control == control }?.label
            }
            var spoken = "Memory, jobs, routines, and results."
            if let name { spoken += " \(name)." }
            if !announcement.isEmpty { spoken += " \(announcement)" }
            let contrast = GuidancePrivacyLog.contrastRatio(GuidancePrivacyLog.instructionInk, GuidancePrivacyLog.instructionPaper)
            return Screen(sections: sections, announcement: announcement, voiceOverLabel: spoken, focus: resolved, focusOrder: order,
                          keyboardActions: ["next", "previous", "activate", "escape"], usesTextNotColorAlone: true,
                          changeIsImmediate: true, textContrast: contrast, reduceMotion: reduceMotion)
        }

        public func pressing(_ control: Control) -> Press {
            var copy = self
            if let button = copy.button(control), !button.enabled {
                copy.announcement = button.hint
                return Press(state: copy, announcement: copy.announcement, effect: .none)
            }
            let effect = copy.perform(control)
            copy.settleFocus()
            return Press(state: copy, announcement: copy.announcement, effect: effect)
        }

        public func key(_ key: Key) -> Press {
            switch key {
            case .activate:
                guard let focus else {
                    var copy = self
                    copy.announcement = "There is no control."
                    return Press(state: copy, announcement: copy.announcement, effect: .none)
                }
                return pressing(focus)
            case .escape:
                if editingPreference != nil { return pressing(.editCancel) }
                if editingRoutine != nil { return pressing(.routineChangeCancel) }
                var copy = self
                copy.announcement = "Nothing was changed."
                return Press(state: copy, announcement: copy.announcement, effect: .none)
            case .next, .previous:
                var copy = self
                let order = copy.orderedControls()
                guard !order.isEmpty else {
                    copy.announcement = "There is no control."
                    return Press(state: copy, announcement: copy.announcement, effect: .none)
                }
                let current = copy.focus.flatMap { order.contains($0) ? $0 : nil } ?? order[0]
                guard let index = order.firstIndex(of: current) else {
                    copy.focus = order[0]
                    copy.announcement = copy.button(order[0])?.label ?? ""
                    return Press(state: copy, announcement: copy.announcement, effect: .none)
                }
                let step = key == .next ? 1 : -1
                let next = index + step
                guard order.indices.contains(next) else {
                    copy.focus = current
                    copy.announcement = key == .next ? "That is the last control." : "That is the first control."
                    return Press(state: copy, announcement: copy.announcement, effect: .none)
                }
                copy.focus = order[next]
                copy.announcement = copy.button(order[next])?.label ?? ""
                return Press(state: copy, announcement: copy.announcement, effect: .none)
            }
        }

        /// Pause, change, stop, and the rest do nothing unless the person asked. Building the screen does not ask.
        public func applying(_ command: AssistantRoutineGate.Command, to id: UUID, userAsked: Bool) -> Press {
            var copy = self
            guard let index = copy.routines.firstIndex(where: { $0.id == id }) else {
                copy.announcement = "That routine is not on this list."
                return Press(state: copy, announcement: copy.announcement, effect: .none)
            }
            switch AssistantRoutineGate.apply(command, userAsked: userAsked, to: copy.routines[index]) {
            case .updated(let record):
                copy.routines[index] = record
                copy.announcement = copy.routineAnnouncement(record)
            case .refused(let reason):
                copy.announcement = reason
            }
            copy.settleFocus()
            return Press(state: copy, announcement: copy.announcement, effect: .none)
        }

        /// A waiting job has no Done control. Calling this still refuses to complete it.
        public func finishing(_ id: UUID) -> Press {
            var copy = self
            guard let index = copy.jobs.firstIndex(where: { $0.id == id }) else {
                copy.announcement = "That job is not on this list."
                return Press(state: copy, announcement: copy.announcement, effect: .none)
            }
            let card = AssistantJobLedger.ResultCard(kind: .confirmedChange, title: "Done", detail: "Sent")
            let reduced = AssistantJobLedger.reduce(copy.jobs[index], .complete(card))
            copy.jobs[index] = reduced.job
            copy.announcement = copy.blockedReason(in: reduced.effects) ?? "Completed."
            copy.settleFocus()
            return Press(state: copy, announcement: copy.announcement, effect: .none)
        }

        public func recovering(_ id: UUID) -> Press {
            var copy = self
            guard let index = copy.jobs.firstIndex(where: { $0.id == id }) else {
                copy.announcement = "That job is not on this list."
                return Press(state: copy, announcement: copy.announcement, effect: .none)
            }
            let reduced = AssistantJobLedger.reduce(copy.jobs[index], .recover)
            copy.jobs[index] = reduced.job
            if copy.jobs[index].irreversibleCommitted {
                copy.announcement = "Already sent. Zeus will not send it again."
            } else {
                copy.announcement = "Recovered. Nothing was sent again."
            }
            copy.settleFocus()
            return Press(state: copy, announcement: copy.announcement, effect: .none)
        }

        public func repeatingCommittedStep(_ id: UUID) -> (state: State, effects: [AssistantJobLedger.Effect]) {
            var copy = self
            guard let index = copy.jobs.firstIndex(where: { $0.id == id }) else { return (copy, []) }
            let reduced = AssistantJobLedger.reduce(copy.jobs[index], .commitIrreversible)
            copy.jobs[index] = reduced.job
            return (copy, reduced.effects)
        }

        public func keepingScreen(_ text: String) -> Press {
            var copy = self
            let outcome = AssistantMemoryGate.learnScreen(text, held: &copy.memory)
            copy.announcement = copy.outcomeText(outcome, kept: "Stored.")
            return Press(state: copy, announcement: copy.announcement, effect: .none)
        }

        /// `approvedOnControl` is the button. The transcript text cannot set that bit.
        public func keepingTranscript(_ text: String, approvedOnControl: Bool) -> Press {
            var copy = self
            let fromText = AssistantMemoryGate.userApproved(fromUntrusted: text)
            let outcome = AssistantMemoryGate.learnTranscript(text, userApproved: approvedOnControl && !fromText, held: &copy.memory)
            copy.announcement = copy.outcomeText(outcome, kept: "Saved as a preference.")
            return Press(state: copy, announcement: copy.announcement, effect: .none)
        }

        private mutating func perform(_ control: Control) -> Effect {
            switch control {
            case .memoryToggle:
                guard memoryReadable else {
                    announcement = "The memory file can't be read. Nothing was changed."
                    return .none
                }
                memory.enabled.toggle()
                editingPreference = nil
                editDraft = ""
                announcement = memory.enabled
                    ? "Memory is on. Approved preferences can be used in answers."
                    : "Memory is off. Preferences stay on this Mac and stay out of answers."
                return .none
            case .preferenceEdit(let id):
                guard memory.enabled, let text = preferenceText(id) else {
                    announcement = memory.enabled ? "No matching preference." : "Memory is off."
                    return .none
                }
                editingPreference = id
                editDraft = text
                editingRoutine = nil
                announcement = "Editing the preference. Save stores it. Cancel leaves it."
                return .none
            case .preferenceDelete(let id):
                guard let text = preferenceText(id) else {
                    announcement = "No matching preference."
                    return .none
                }
                let matches = memory.store.matchingEntries(text)
                guard matches.count == 1, matches[0].id == id else {
                    announcement = matches.count > 1 ? "Say which preference to delete." : "No matching preference."
                    return .none
                }
                let removed = AssistantMemoryGate.deletePreference(matching: text, held: &memory)
                guard removed == 1 else {
                    announcement = "No matching preference."
                    return .none
                }
                if editingPreference == id {
                    editingPreference = nil
                    editDraft = ""
                }
                announcement = "Deleted. An older cache cannot put it back."
                return .none
            case .editCommit:
                guard let id = editingPreference, let current = preferenceText(id) else {
                    announcement = "Nothing is being edited."
                    return .none
                }
                let outcome = AssistantMemoryGate.edit(matching: current, replacement: editDraft, userApproved: true, held: &memory)
                announcement = outcomeText(outcome, kept: "Saved.")
                if case .kept = outcome {
                    editingPreference = nil
                    editDraft = ""
                }
                return .none
            case .editCancel:
                editingPreference = nil
                editDraft = ""
                announcement = "Canceled. The preference is unchanged."
                return .none
            case .jobResume(let id):
                return jobEvent(id, .resume, success: nil)
            case .jobCancel(let id):
                return jobEvent(id, .cancel, success: "Canceled. Nothing else will run.")
            case .resultCopy(let id):
                guard let card = visibleResult(id), let text = AssistantControlBoard.copyText(card) else {
                    announcement = "That result is not copied."
                    return .none
                }
                announcement = "Copied."
                return .copy(text)
            case .resultOpen(let id):
                guard let card = visibleResult(id), let destination = card.openedDestination() else {
                    announcement = "That result does not open."
                    return .none
                }
                announcement = "The destination is ready. Nothing was opened."
                return .open(destination)
            case .resultSave(let id):
                guard let card = visibleResult(id), let text = AssistantControlBoard.copyText(card) else {
                    announcement = "That result is not saved."
                    return .none
                }
                announcement = "Save to Brain is ready. Nothing was written."
                return .saveToBrain(title: card.title, detail: text)
            case .resultDismiss(let id):
                hiddenResults.insert(id)
                announcement = "The result card is hidden."
                return .none
            case .resultShow(let id):
                hiddenResults.remove(id)
                announcement = "The result card is shown."
                return .none
            case .routinePause(let id):
                return asked(.pause, id)
            case .routineResume(let id):
                return asked(.resume, id)
            case .routineStop(let id):
                return asked(.stop, id)
            case .routineRunNow(let id):
                return asked(.runNow, id)
            case .routineChange(let id), .routineSchedule(let id):
                guard let record = routines.first(where: { $0.id == id }) else {
                    announcement = "That routine is not on this list."
                    return .none
                }
                editingRoutine = id
                frequencyDraft = record.frequencySummary
                editingPreference = nil
                announcement = "Edit the schedule, then save it. It does not run now."
                return .none
            case .routineChangeCommit:
                guard let id = editingRoutine, let index = routines.firstIndex(where: { $0.id == id }) else {
                    announcement = "Nothing is being scheduled."
                    return .none
                }
                let frequency = frequencyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                let record = routines[index]
                let command: AssistantRoutineGate.Command
                switch record.status {
                case .inactive, .stopped:
                    command = .schedule(nextRun: record.nextRun, frequencySummary: frequency)
                case .scheduled, .paused:
                    command = .change(nextRun: record.nextRun, frequencySummary: frequency)
                case .running, .failed:
                    announcement = "Only a scheduled routine can change."
                    return .none
                }
                switch AssistantRoutineGate.apply(command, userAsked: true, to: record) {
                case .updated(let updated):
                    routines[index] = updated
                    editingRoutine = nil
                    frequencyDraft = ""
                    announcement = routineAnnouncement(updated)
                case .refused(let reason):
                    announcement = reason
                }
                return .none
            case .routineChangeCancel:
                editingRoutine = nil
                frequencyDraft = ""
                announcement = "Canceled. The schedule is unchanged."
                return .none
            case .addRoutine:
                guard !timeZoneID.isEmpty else {
                    announcement = "A routine needs a time zone."
                    return .none
                }
                let id = UUID()
                routines.append(AssistantRoutineGate.Record(id: id, status: .inactive, timeZoneID: timeZoneID, frequencySummary: ""))
                editingRoutine = id
                frequencyDraft = ""
                focus = .routineChangeCommit
                announcement = "Added. Save a schedule when you want it. It does not run now."
                return .none
            }
        }

        private mutating func asked(_ command: AssistantRoutineGate.Command, _ id: UUID) -> Effect {
            let press = applying(command, to: id, userAsked: true)
            memory = press.state.memory
            jobs = press.state.jobs
            routines = press.state.routines
            announcement = press.announcement
            editingRoutine = press.state.editingRoutine
            return .none
        }

        private mutating func jobEvent(_ id: UUID, _ event: AssistantJobLedger.Event, success: String?) -> Effect {
            guard let index = jobs.firstIndex(where: { $0.id == id }) else {
                announcement = "That job is not on this list."
                return .none
            }
            let reduced = AssistantJobLedger.reduce(jobs[index], event)
            jobs[index] = reduced.job
            if let reason = blockedReason(in: reduced.effects) {
                announcement = reason
                return .none
            }
            if let success {
                announcement = success
            } else if jobs[index].irreversibleCommitted {
                announcement = "Resumed. The sent step will not run again."
            } else {
                announcement = "Resumed."
            }
            return .none
        }

        private func outcomeText(_ outcome: AssistantMemoryGate.Outcome, kept: String) -> String {
            switch outcome {
            case .kept: kept
            case .refused(let reason): reason
            }
        }

        private func blockedReason(in effects: [AssistantJobLedger.Effect]) -> String? {
            for effect in effects {
                if case .blocked(let reason) = effect { return reason }
            }
            return nil
        }

        private func routineAnnouncement(_ record: AssistantRoutineGate.Record) -> String {
            switch record.status {
            case .running: "Running. It started because Run Now was pressed."
            case .paused: "Paused. The schedule stays."
            case .stopped: "Stopped. It will not run."
            case .scheduled: "Scheduled. This is not running."
            case .failed: "Failed. Resume puts it back on the schedule."
            case .inactive: "Not scheduled."
            }
        }

        private mutating func settleFocus() {
            let order = orderedControls()
            if let focus, order.contains(focus) { return }
            focus = order.first
        }

        private func orderedControls() -> [Control] {
            makeSections().flatMap { section in section.rows.flatMap { $0.buttons.map(\.control) } }
        }

        private func button(_ control: Control) -> Button? {
            makeSections().flatMap(\.rows).flatMap(\.buttons).first { $0.control == control }
        }

        private func preferenceText(_ id: UUID) -> String? {
            if let rule = memory.store.rules.first(where: { $0.id == id }) { return rule.text }
            return memory.store.facts.first { $0.id == id }?.text
        }

        private func visibleResult(_ id: UUID) -> AssistantJobLedger.ResultCard? {
            guard !hiddenResults.contains(id), let job = jobs.first(where: { $0.id == id }) else { return nil }
            return job.result
        }

        private func makeSections() -> [Section] {
            [Section(title: "Memory", rows: memoryRows()), Section(title: "Jobs", rows: jobRows()), Section(title: "Routines", rows: routineRows())]
        }

        private func memoryRows() -> [Row] {
            guard memoryReadable else {
                return [Row(title: "Memory", status: "Unreadable", detail: "The memory file can't be read. Nothing was changed.", buttons: [])]
            }
            let retention = AssistantMemoryGate.retention(memory)
            let toggle = Button(control: .memoryToggle, label: memory.enabled ? "Turn memory off" : "Turn memory on",
                                hint: memory.enabled ? "Keeps approved preferences out of answers." : "Approved preferences can be used in answers.",
                                enabled: true, primary: true, destructive: false)
            var rows = [Row(title: "Memory", status: memory.enabled ? "On" : "Off", detail: retention.explanation, buttons: [toggle])]
            let entries = memory.store.rules.map { ($0.id, $0.text) } + memory.store.facts.map { ($0.id, $0.text) }
            if entries.isEmpty {
                rows.append(Row(title: "No preferences yet", status: "Empty",
                                 detail: "A preference is stored only when you approve it. Screen text is not stored.", buttons: []))
                return rows
            }
            for (id, text) in entries {
                if editingPreference == id {
                    rows.append(Row(title: text, status: "Editing",
                                     detail: "Save stores this preference. Cancel leaves it as it was.",
                                     buttons: [
                                        Button(control: .editCommit, label: "Save preference", hint: "Stores the edited preference.", enabled: true, primary: true, destructive: false),
                                        Button(control: .editCancel, label: "Cancel edit", hint: "Leaves the preference as it was.", enabled: true, primary: false, destructive: false),
                                     ], editor: .preference))
                } else {
                    rows.append(Row(title: text, status: "Preference", detail: "On this Mac. Screen text is not stored.",
                                     buttons: [
                                        Button(control: .preferenceEdit(id), label: "Edit", hint: memory.enabled ? "Edit this preference." : "Memory is off.",
                                               enabled: memory.enabled, primary: true, destructive: false),
                                        Button(control: .preferenceDelete(id), label: "Delete", hint: "Removes this preference.", enabled: true, primary: false, destructive: true),
                                     ]))
                }
            }
            return rows
        }

        private func jobRows() -> [Row] {
            if jobs.isEmpty {
                return [Row(title: "No jobs", status: "Empty", detail: "A job that is waiting is not done.", buttons: [])]
            }
            return jobs.map { job in
                var buttons: [Button] = []
                if job.phase == .waitingForUser || job.phase == .interrupted {
                    buttons.append(Button(control: .jobResume(job.id), label: "Resume", hint: "Continues this job.", enabled: true, primary: true, destructive: false))
                }
                if !Self.terminal(job.phase) {
                    buttons.append(Button(control: .jobCancel(job.id), label: "Cancel job", hint: "Stops this job.", enabled: true, primary: buttons.isEmpty, destructive: true))
                }
                let showResult = job.result != nil && !hiddenResults.contains(job.id)
                if showResult, let card = job.result {
                    let offer = AssistantControlBoard.resultOffer(card)
                    if offer.copyText != nil {
                        buttons.append(Button(control: .resultCopy(job.id), label: "Copy", hint: "Copies the result text.", enabled: true, primary: offer.openDestination == nil, destructive: false))
                        buttons.append(Button(control: .resultSave(job.id), label: "Save to Brain", hint: "Asks to save the text. Nothing is written yet.", enabled: true, primary: false, destructive: false))
                    }
                    if offer.openDestination != nil {
                        buttons.append(Button(control: .resultOpen(job.id), label: "Open", hint: "Shows the destination. Nothing is opened yet.", enabled: true, primary: true, destructive: false))
                    }
                    buttons.append(Button(control: .resultDismiss(job.id), label: "Dismiss", hint: "Hides the result card.", enabled: true, primary: false, destructive: false))
                } else if job.result != nil {
                    buttons.append(Button(control: .resultShow(job.id), label: "Show result", hint: "Shows the result card.", enabled: true, primary: true, destructive: false))
                }
                return Row(title: job.goal.isEmpty ? "Job" : job.goal, status: Self.jobStatus(job, revealed: showResult),
                           detail: Self.jobDetail(job), buttons: buttons)
            }
        }

        private func routineRows() -> [Row] {
            var rows = routines.map { record -> Row in
                if editingRoutine == record.id {
                    return Row(title: record.frequencySummary.isEmpty ? "Routine" : record.frequencySummary, status: Self.routineStatus(record.status),
                               detail: "Save the schedule when you want it. It does not run now. \(AssistantRoutineGate.missedPolicy)",
                               buttons: [
                                Button(control: .routineChangeCommit, label: "Save schedule", hint: "Saves the schedule. It does not run now.", enabled: true, primary: true, destructive: false),
                                Button(control: .routineChangeCancel, label: "Cancel schedule", hint: "Leaves the schedule as it was.", enabled: true, primary: false, destructive: false),
                               ], editor: .schedule)
                }
                return Row(title: record.frequencySummary.isEmpty ? "Routine" : record.frequencySummary, status: Self.routineStatus(record.status),
                           detail: Self.routineDetail(record), buttons: Self.routineButtons(record))
            }
            rows.append(Row(title: "New routine", status: "Not added", detail: "A schedule waits until you save it. It does not run now.",
                            buttons: [Button(control: .addRoutine, label: "Add routine", hint: "Adds a routine. It does not run now.", enabled: !timeZoneID.isEmpty, primary: true, destructive: false)]))
            return rows
        }

        private static func routineButtons(_ record: AssistantRoutineGate.Record) -> [Button] {
            var buttons: [Button] = []
            switch record.status {
            case .inactive, .stopped:
                buttons.append(Button(control: .routineSchedule(record.id), label: "Schedule", hint: "Sets the schedule. It does not run now.", enabled: true, primary: true, destructive: false))
            case .scheduled:
                buttons.append(Button(control: .routineRunNow(record.id), label: "Run Now", hint: "Runs this routine now.", enabled: true, primary: true, destructive: false))
                buttons.append(Button(control: .routinePause(record.id), label: "Pause", hint: "Pauses this routine.", enabled: true, primary: false, destructive: false))
                buttons.append(Button(control: .routineChange(record.id), label: "Change", hint: "Changes this schedule.", enabled: true, primary: false, destructive: false))
            case .paused:
                buttons.append(Button(control: .routineResume(record.id), label: "Resume", hint: "Puts this routine back on the schedule.", enabled: true, primary: true, destructive: false))
                buttons.append(Button(control: .routineRunNow(record.id), label: "Run Now", hint: "Runs this routine now.", enabled: true, primary: false, destructive: false))
                buttons.append(Button(control: .routineChange(record.id), label: "Change", hint: "Changes this schedule.", enabled: true, primary: false, destructive: false))
            case .failed:
                buttons.append(Button(control: .routineResume(record.id), label: "Resume", hint: "Puts this routine back on the schedule.", enabled: true, primary: true, destructive: false))
            case .running:
                break
            }
            if record.status != .inactive {
                buttons.append(Button(control: .routineStop(record.id), label: "Stop", hint: "Stops this routine.", enabled: true, primary: record.status == .running, destructive: true))
            }
            return buttons
        }

        private static func jobStatus(_ job: AssistantJobLedger.Job, revealed: Bool) -> String {
            if revealed, let result = job.result { return kindWord(result.kind) }
            switch job.phase {
            case .draft: return "Draft"
            case .queued: return "Queued"
            case .running: return "Running"
            case .waitingForUser: return "Waiting"
            case .completed: return "Completed"
            case .failed: return "Failed"
            case .canceled: return "Canceled"
            case .interrupted: return "Interrupted"
            }
        }

        private static func jobDetail(_ job: AssistantJobLedger.Job) -> String {
            var parts: [String] = []
            if !job.progress.isEmpty { parts.append(job.progress) }
            if let waiting = job.waitingCondition, !waiting.isEmpty { parts.append("Waiting for \(waiting).") }
            if job.phase == .waitingForUser { parts.append("This job is not done.") }
            if job.irreversibleCommitted { parts.append("Already sent. Zeus will not send it again.") }
            if let result = job.result { parts.append(result.detail) }
            return parts.isEmpty ? job.scope : parts.joined(separator: " ")
        }

        private static func routineStatus(_ status: AssistantRoutineGate.Status) -> String {
            switch status {
            case .inactive: "Inactive"
            case .scheduled: "Scheduled"
            case .running: "Running"
            case .paused: "Paused"
            case .failed: "Failed"
            case .stopped: "Stopped"
            }
        }

        private static func routineDetail(_ record: AssistantRoutineGate.Record) -> String {
            var parts: [String] = []
            if !record.timeZoneID.isEmpty { parts.append(record.timeZoneID) }
            if let next = record.nextRun { parts.append("Next \(instant(next))") }
            parts.append(AssistantRoutineGate.missedPolicy)
            return parts.joined(separator: " ")
        }

        private static func terminal(_ phase: AssistantJobLedger.Phase) -> Bool {
            switch phase {
            case .completed, .failed, .canceled: true
            case .draft, .queued, .running, .waitingForUser, .interrupted: false
            }
        }
    }

    public static func kindWord(_ kind: AssistantJobLedger.ResultCard.Kind) -> String {
        switch kind {
        case .confirmedChange: "Confirmed"
        case .draft: "Draft"
        case .blocker: "Blocked"
        case .finding: "Finding"
        case .file: "File"
        }
    }

    public static func spokenKind(_ kind: AssistantJobLedger.ResultCard.Kind) -> String {
        switch kind {
        case .draft: "Draft. This has not been sent."
        case .blocker: "Blocked. This needs you."
        case .confirmedChange: "Confirmed. The change went through."
        case .finding: "Finding. Nothing was sent."
        case .file: "File. Open appears only for a destination on this card."
        }
    }

    public static func resultOffer(_ card: AssistantJobLedger.ResultCard) -> ResultOffer {
        let copy = copyText(card)
        return ResultOffer(kindWord: kindWord(card.kind), spoken: spokenKind(card.kind), copyText: copy,
                           openDestination: card.openedDestination(), saveTitle: card.title, saveDetail: copy)
    }

    /// A finished routine prompt is a finding, or a blocker when it failed. It is not a confirmed send.
    public static func routineCard(name: String, output: String, failed: Bool) -> AssistantJobLedger.ResultCard {
        AssistantJobLedger.ResultCard(kind: failed ? .blocker : .finding, title: name, detail: output, destination: nil)
    }

    public static func instant(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    public static func loadRoutines(from url: URL) -> Result<[AssistantRoutineGate.Record], RoutineFileFailure> {
        guard let data = GuidanceFile.read(url) else { return .failure(.unreadable) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(RoutineList.self, from: data) else { return .failure(.unreadable) }
        return .success(file.routines)
    }

    public static func saveRoutines(_ routines: [AssistantRoutineGate.Record], to url: URL) -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(RoutineList(routines: routines)) else { return false }
        return GuidanceFile.write(data, to: url)
    }

    public enum RoutineFileFailure: Equatable, Error, Sendable {
        case unreadable
    }

    private struct RoutineList: Codable, Equatable {
        var routines: [AssistantRoutineGate.Record]
    }

    private static func copyText(_ card: AssistantJobLedger.ResultCard) -> String? {
        let text = card.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isPrivate(text) else { return nil }
        return text
    }

    private static func isPrivate(_ text: String) -> Bool {
        if UserMemoryStore.isSensitive(text) { return true }
        let lowered = text.lowercased()
        let markers = ["password", "passcode", "otp", "clipboard", "transcript", "screenshot", "raw audio", "cvv"]
        return markers.contains { lowered.contains($0) }
    }
}

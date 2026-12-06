import Combine
import SwiftUI
import ZeusCore

/// Settings controls for preferences, jobs, routines, and result cards.
///
/// The buttons call `AssistantRecordsBoard`. Typing in a field does not store, schedule, or run.
/// Open shows the destination the card allows and does not open a file or send a message.
@MainActor
final class AssistantRecordsBoardModel: ObservableObject {
    @Published private(set) var board = AssistantRecordsBoard()
    @Published var rememberDraft = ""
    @Published var editDraft = ""
    @Published var frequencyDraft = ""
    @Published var nextRun = Date()

    private func update(_ body: (inout AssistantRecordsBoard) -> Void) {
        var copy = board
        body(&copy)
        board = copy
    }

    func screen(reducedMotion: Bool) -> AssistantRecordsBoard.Screen {
        board.screen(reducedMotion: reducedMotion)
    }

    func setMemory(_ enabled: Bool) {
        update { $0.setMemory(enabled: enabled) }
    }

    func remember() {
        update { $0.remember(rememberDraft) }
        rememberDraft = board.draftRemember
    }

    func beginEdit(_ id: UUID, text: String) {
        update { $0.beginEdit(id) }
        editDraft = board.editDraft.isEmpty ? text : board.editDraft
    }

    func commitEdit() {
        update { $0.commitEdit(editDraft) }
        editDraft = board.editDraft
    }

    func cancelEdit() {
        update { $0.cancelEdit() }
        editDraft = ""
    }

    func deletePreference(_ id: UUID) {
        update { $0.deletePreference(id) }
    }

    func resumeJob(_ id: UUID) { update { $0.resumeJob(id) } }
    func cancelJob(_ id: UUID) { update { $0.cancelJob(id) } }
    func openCard(_ id: UUID) { update { $0.openCard(id) } }
    func selectSuggestion(_ id: String) { update { $0.selectSuggestion(id) } }

    func addRoutine() {
        update { $0.addRoutine(timeZoneID: TimeZone.current.identifier) }
    }

    func schedule(_ id: UUID) {
        update { $0.scheduleRoutine(id, frequency: frequencyDraft, nextRun: nextRun, asked: true) }
    }

    func change(_ id: UUID) {
        update { $0.changeRoutine(id, frequency: frequencyDraft, nextRun: nextRun, asked: true) }
    }

    func pause(_ id: UUID) { update { $0.pauseRoutine(id, asked: true) } }
    func resumeRoutine(_ id: UUID) { update { $0.resumeRoutine(id, asked: true) } }
    func stop(_ id: UUID) { update { $0.stopRoutine(id, asked: true) } }
    func run(_ id: UUID) { update { $0.runRoutine(id, asked: true) } }
    func catchUp(_ id: UUID) { update { $0.catchUpRoutine(id, asked: true) } }
}

struct AssistantRecordsBoardView: View {
    @StateObject private var model = AssistantRecordsBoardModel()

    var body: some View {
        let reduced = Motion.reduced
        let screen = model.screen(reducedMotion: reduced)
        VStack(alignment: .leading, spacing: Glass.gap) {
            memoryCard(screen)
            jobsCard(screen)
            routinesCard(screen)
            if !screen.notice.isEmpty {
                Text(screen.notice)
                    .font(Glass.caption)
                    .foregroundStyle(Glass.secondary)
                    .accessibilityLabel(screen.notice)
            }
        }
        .animation(Motion.reducible(.easeOut(duration: Motion.feedbackDuration)), value: screen.revision)
    }

    private func memoryCard(_ screen: AssistantRecordsBoard.Screen) -> some View {
        GlassCard(title: "Preferences") {
            GlassRow(title: "Use memory in answers", note: screen.retention) {
                GlassToggle(isOn: Binding(get: { screen.memoryOn }, set: { model.setMemory($0) }), label: "Use memory in answers")
            }
            GlassDivider()
            GlassRow(title: "Remember", note: "Stored only when you press Remember. Screen text is not stored.") {
                HStack(spacing: 8) {
                    TextField("A preference you approve", text: $model.rememberDraft)
                        .textFieldStyle(.plain)
                        .frame(minWidth: 180)
                        .accessibilityLabel("Preference")
                    Button("Remember") { model.remember() }
                        .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
                        .disabled(!screen.memoryOn)
                }
            }
            if screen.preferences.isEmpty {
                Text(screen.preferenceEmpty)
                    .font(Glass.caption)
                    .foregroundStyle(Glass.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(screen.preferences) { row in
                GlassDivider()
                preferenceRow(row, editing: screen.editingID == row.id, memoryOn: screen.memoryOn)
            }
        }
    }

    private func preferenceRow(_ row: AssistantRecordsBoard.PreferenceRow, editing: Bool, memoryOn: Bool) -> some View {
        GlassRow(title: row.kind, note: editing ? nil : row.text) {
            HStack(spacing: 8) {
                if editing {
                    TextField("Preference", text: $model.editDraft)
                        .textFieldStyle(.plain)
                        .frame(minWidth: 160)
                        .accessibilityLabel("Edit \(row.kind)")
                        .onSubmit { model.commitEdit() }
                    Button("Save") { model.commitEdit() }
                        .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
                    Button("Cancel") { model.cancelEdit() }
                        .buttonStyle(GlassButtonStyle(kind: .quiet, compact: true))
                } else {
                    Button("Edit") { model.beginEdit(row.id, text: row.text) }
                        .buttonStyle(GlassButtonStyle(kind: .quiet, compact: true))
                        .disabled(!memoryOn)
                }
                Button("Delete") { model.deletePreference(row.id) }
                    .buttonStyle(GlassButtonStyle(kind: .danger, compact: true))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.voiceOverLabel)
    }

    private func jobsCard(_ screen: AssistantRecordsBoard.Screen) -> some View {
        GlassCard(title: "Jobs") {
            if screen.jobs.isEmpty {
                Text(screen.jobEmpty).font(Glass.caption).foregroundStyle(Glass.secondary)
            }
            ForEach(screen.jobs) { job in
                VStack(alignment: .leading, spacing: 8) {
                    GlassRow(title: job.goal, note: "\(job.statusLine) \(job.scope)") {
                        HStack(spacing: 8) {
                            if job.phase == "Waiting for you" || job.phase == "Interrupted" {
                                Button("Resume") { model.resumeJob(job.id) }
                                    .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
                            }
                            if job.phase != "Done" && job.phase != "Failed" && job.phase != "Canceled" {
                                Button("Cancel") { model.cancelJob(job.id) }
                                    .buttonStyle(GlassButtonStyle(kind: .quiet, compact: true))
                            }
                        }
                    }
                    .accessibilityLabel(job.voiceOverLabel)
                    if let card = job.card {
                        GlassRow(title: card.kind, note: card.status) {
                            if card.canOpen {
                                Button("Open") { model.openCard(job.id) }
                                    .buttonStyle(GlassButtonStyle(kind: .secondary, compact: true))
                                    .accessibilityLabel(card.openLabel)
                            }
                        }
                    }
                }
            }
            if !screen.suggestions.isEmpty {
                GlassDivider()
                Text("Suggestions do nothing until you choose one.")
                    .font(Glass.caption)
                    .foregroundStyle(Glass.secondary)
                ForEach(screen.suggestions) { suggestion in
                    GlassRow(title: suggestion.title, note: suggestion.outcome) {
                        Button(suggestion.selected ? "Chosen" : "Choose") { model.selectSuggestion(suggestion.id) }
                            .buttonStyle(GlassButtonStyle(kind: .quiet, compact: true))
                            .disabled(suggestion.selected)
                    }
                    .accessibilityLabel(suggestion.voiceOverLabel)
                }
            }
        }
    }

    private func routinesCard(_ screen: AssistantRecordsBoard.Screen) -> some View {
        GlassCard(title: "Routines") {
            GlassRow(title: "Next run", note: "Scheduling sets the next run. It does not run now.") {
                DatePicker("Next run", selection: $model.nextRun, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .accessibilityLabel("Next run")
            }
            GlassDivider()
            GlassRow(title: "Frequency", note: "Used when you schedule or change the routine you name.") {
                TextField("Weekdays at 9", text: $model.frequencyDraft)
                    .textFieldStyle(.plain)
                    .frame(minWidth: 160)
                    .accessibilityLabel("Frequency")
            }
            GlassDivider()
            GlassRow(title: "Add a routine", note: "Added off the schedule, in this Mac's time zone.") {
                Button("Add") { model.addRoutine() }
                    .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
            }
            if screen.routines.isEmpty {
                Text(screen.routineEmpty)
                    .font(Glass.caption)
                    .foregroundStyle(Glass.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(screen.routines) { routine in
                GlassDivider()
                VStack(alignment: .leading, spacing: 8) {
                    GlassRow(title: routine.status, note: routine.summary) {
                        routineControls(routine)
                    }
                    .accessibilityLabel(routine.voiceOverLabel)
                }
            }
        }
    }

    private func routineControls(_ routine: AssistantRecordsBoard.RoutineRow) -> some View {
        HStack(spacing: 8) {
            switch routine.primary {
            case "Schedule":
                Button("Schedule") { model.schedule(routine.id) }
                    .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
            case "Pause":
                Button("Pause") { model.pause(routine.id) }
                    .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
            case "Resume":
                Button("Resume") { model.resumeRoutine(routine.id) }
                    .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
            default:
                Button("Stop") { model.stop(routine.id) }
                    .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
            }
            if routine.primary == "Pause" || routine.primary == "Resume" {
                Button("Change") { model.change(routine.id) }
                    .buttonStyle(GlassButtonStyle(kind: .quiet, compact: true))
                Button("Run now") { model.run(routine.id) }
                    .buttonStyle(GlassButtonStyle(kind: .quiet, compact: true))
                    .accessibilityLabel("Run now. Nothing is sent.")
            }
            if routine.primary != "Stop" && routine.status != "Inactive" && routine.status != "Stopped" {
                Button("Stop") { model.stop(routine.id) }
                    .buttonStyle(GlassButtonStyle(kind: .quiet, compact: true))
            }
            if routine.canCatchUp {
                Button("Catch up") { model.catchUp(routine.id) }
                    .buttonStyle(GlassButtonStyle(kind: .quiet, compact: true))
                    .accessibilityLabel("Catch up the latest missed run")
            }
        }
    }
}

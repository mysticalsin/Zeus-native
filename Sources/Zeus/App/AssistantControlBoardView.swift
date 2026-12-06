import AppKit
import SwiftUI
import ZeusCore

/// Memory, jobs, routines, and result cards. A press is saved on this Mac.
/// Open reports a destination and does not launch it. Save to Brain opens the existing
/// confirmation sheet and does not write the vault by itself.
struct AssistantControlBoardView: View {
    @State private var state: AssistantControlBoard.State
    private let memoryURL: URL
    private let jobsURL: URL
    private let routinesURL: URL
    private let jobsWritable: Bool
    private let routinesWritable: Bool

    init() {
        let loaded = Self.load()
        memoryURL = loaded.memoryURL
        jobsURL = loaded.jobsURL
        routinesURL = loaded.routinesURL
        jobsWritable = loaded.jobsWritable
        routinesWritable = loaded.routinesWritable
        _state = State(initialValue: loaded.state)
    }

    var body: some View {
        let screen = state.screen
        VStack(alignment: .leading, spacing: Glass.gap) {
            ForEach(Array(screen.sections.enumerated()), id: \.offset) { _, section in
                GlassCard(title: section.title) {
                    ForEach(Array(section.rows.enumerated()), id: \.offset) { index, row in
                        if index > 0 { GlassDivider() }
                        controlRow(row)
                    }
                }
                .accessibilityElement(children: .contain)
            }
            if !screen.announcement.isEmpty {
                Text(screen.announcement)
                    .font(Glass.caption)
                    .foregroundStyle(Glass.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(screen.announcement)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(screen.voiceOverLabel)
    }

    private func controlRow(_ row: AssistantControlBoard.Row) -> some View {
        GlassRow(title: row.title, note: "\(row.status). \(row.detail)") {
            VStack(alignment: .trailing, spacing: 6) {
                if row.editor == .preference {
                    GlassField(placeholder: "Preference", text: Binding(
                        get: { state.editDraft },
                        set: { state.editDraft = $0 }
                    ), width: 220, onSubmit: { apply(state.pressing(.editCommit)) })
                    .onExitCommand { apply(state.pressing(.editCancel)) }
                }
                if row.editor == .schedule {
                    GlassField(placeholder: "Weekdays at 09:00", text: Binding(
                        get: { state.frequencyDraft },
                        set: { state.frequencyDraft = $0 }
                    ), width: 220, onSubmit: { apply(state.pressing(.routineChangeCommit)) })
                    .onExitCommand { apply(state.pressing(.routineChangeCancel)) }
                }
                if !row.buttons.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(Array(row.buttons.enumerated()), id: \.offset) { _, button in
                            Button(button.label) { apply(state.pressing(button.control)) }
                                .buttonStyle(GlassButtonStyle(kind: button.destructive ? .danger : (button.primary ? .primary : .quiet), compact: true))
                                .disabled(!button.enabled)
                                .accessibilityLabel(button.label)
                                .accessibilityHint(button.hint)
                        }
                    }
                }
            }
        }
    }

    private func apply(_ press: AssistantControlBoard.Press) {
        var next = press.state
        let saved = persist(from: state, to: next)
        guard saved.ok else {
            var reverted = state
            reverted.jobGeneration = saved.generation
            reverted.announcement = "That could not be saved, so nothing changed."
            state = reverted
            return
        }
        next.jobGeneration = saved.generation
        state = next
        switch press.effect {
        case .none:
            break
        case .copy(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case .open:
            break
        case .saveToBrain(let title, let detail):
            BrainCaptureWindow.shared.show(title: title, body: detail, source: "result")
        }
    }

    /// Writes the stores that changed. A failed later write puts the earlier file back.
    /// The returned generation matches the job file after this attempt, including a rollback.
    private func persist(from old: AssistantControlBoard.State, to new: AssistantControlBoard.State) -> (ok: Bool, generation: Int) {
        let memoryChanged = old.memory.store != new.memory.store
        let switchChanged = old.memory.enabled != new.memory.enabled
        let jobsChanged = old.jobs != new.jobs
        let routinesChanged = old.routines != new.routines
        var generation = old.jobGeneration
        if !old.memoryReadable && (memoryChanged || switchChanged) { return (false, generation) }
        if memoryChanged {
            do { try UserMemoryPersistence(url: memoryURL).save(new.memory.store) } catch { return (false, generation) }
        }
        if switchChanged {
            guard AssistantMemoryGate.setSwitch(on: new.memory.enabled, beside: memoryURL) else {
                if memoryChanged { try? UserMemoryPersistence(url: memoryURL).save(old.memory.store) }
                return (false, generation)
            }
        }
        if jobsChanged {
            guard jobsWritable else {
                restoreMemory(old, memoryChanged: memoryChanged, switchChanged: switchChanged)
                return (false, generation)
            }
            switch AssistantJobLedger.save(new.jobs, to: jobsURL, expecting: old.jobGeneration) {
            case .success(let snapshot):
                generation = snapshot.generation
            case .failure:
                restoreMemory(old, memoryChanged: memoryChanged, switchChanged: switchChanged)
                return (false, generation)
            }
        }
        if routinesChanged {
            guard routinesWritable, AssistantControlBoard.saveRoutines(new.routines, to: routinesURL) else {
                if jobsChanged, case .success(let snapshot) = AssistantJobLedger.save(old.jobs, to: jobsURL, expecting: generation) {
                    generation = snapshot.generation
                }
                restoreMemory(old, memoryChanged: memoryChanged, switchChanged: switchChanged)
                return (false, generation)
            }
        }
        return (true, generation)
    }

    private func restoreMemory(_ old: AssistantControlBoard.State, memoryChanged: Bool, switchChanged: Bool) {
        if memoryChanged { try? UserMemoryPersistence(url: memoryURL).save(old.memory.store) }
        if switchChanged { _ = AssistantMemoryGate.setSwitch(on: old.memory.enabled, beside: memoryURL) }
    }

    private static func load() -> (state: AssistantControlBoard.State, memoryURL: URL, jobsURL: URL, routinesURL: URL, jobsWritable: Bool, routinesWritable: Bool) {
        let memoryURL = UserMemoryPersistence.shared.url
        let support = ZeusPaths.supportDirectory
        let jobsURL = support.appendingPathComponent("assistant-jobs.json")
        let routinesURL = support.appendingPathComponent("assistant-routines.json")
        let store: UserMemoryStore
        let readable: Bool
        do {
            store = try UserMemoryPersistence(url: memoryURL).loadChecked()
            readable = true
        } catch {
            store = UserMemoryStore()
            readable = false
        }
        var state = AssistantControlBoard.State(
            memory: AssistantMemoryGate.Held(enabled: AssistantMemoryGate.switchIsOn(beside: memoryURL), store: store),
            memoryReadable: readable,
            timeZoneID: TimeZone.current.identifier.isEmpty ? "UTC" : TimeZone.current.identifier)
        var jobsWritable = true
        if FileManager.default.fileExists(atPath: jobsURL.path) {
            switch AssistantJobLedger.load(from: jobsURL) {
            case .success(let snapshot):
                state.jobs = snapshot.jobs
                state.jobGeneration = snapshot.generation
                let before = state.jobs
                for job in before where job.phase == .running || job.phase == .queued {
                    state = state.recovering(job.id).state
                }
                if state.jobs != before {
                    switch AssistantJobLedger.save(state.jobs, to: jobsURL, expecting: snapshot.generation) {
                    case .success(let saved):
                        state.jobGeneration = saved.generation
                    case .failure:
                        state.jobs = before
                        state.jobGeneration = snapshot.generation
                    }
                }
            case .failure:
                jobsWritable = false
            }
        }
        var routinesWritable = true
        if FileManager.default.fileExists(atPath: routinesURL.path) {
            switch AssistantControlBoard.loadRoutines(from: routinesURL) {
            case .success(let records):
                state.routines = records
            case .failure:
                routinesWritable = false
            }
        }
        return (state, memoryURL, jobsURL, routinesURL, jobsWritable, routinesWritable)
    }
}

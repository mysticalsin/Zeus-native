import SwiftUI
import ZeusCore

/// The routine buttons speak Run Now or Running, and whether the result card says Copy.
/// Names and prompts stay unspoken. Nothing is run.
enum RunButtonVoice {
    @MainActor static var speakRun: () -> Void = {}
}

/// Saved routines speak how many are saved and how many are on. Names and prompts stay unspoken, and nothing is run.
enum RoutineListVoice {
    @MainActor static var speakList: () -> Void = {}
}

/// Routine history speaks how many runs are kept and how many of the visible ones failed. Nothing is run.
enum RoutineHistoryVoice {
    @MainActor static var speakHistory: () -> Void = {}
}

/// The routine schedule speaks whether days are every day, weekdays, or mixed, and whether the times share a part of the day.
/// Names, prompts, and clock times stay unspoken. Nothing is added or run.
enum RoutineWhenVoice {
    @MainActor static var speakWhen: () -> Void = {}
}

/// The routine engines speak whether Zeus chooses, the work stays on this Mac, or the choices are mixed.
/// Names and prompts stay unspoken. Nothing is run.
enum RoutineEngineVoice {
    @MainActor static var speakEngine: () -> Void = {}
}

/// Add Routine and Delete speak which list buttons are up. Nothing is added or deleted.
enum AddRoutineVoice {
    @MainActor static var speakAdd: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var add = "Ready"
    @MainActor static var drop = "Hidden"

    @MainActor static func sync(saved: Bool) {
        onPage = true
        add = "Ready"
        drop = saved ? "Shown" : "Hidden"
    }

    @MainActor static func close() {
        onPage = false
        add = "Ready"
        drop = "Hidden"
    }
}

/// Settings › Routines: saved prompts that run on a schedule through the model router.
struct RoutinesSettingsView: View {
    let runner = RoutineRunner.shared

    var body: some View {
        Form {
            if let problem = runner.problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Routines problem: \(problem)")
                }
            }
            Section {
                if runner.routines.isEmpty {
                    Text("No routines yet. A routine is a prompt Zeus runs for you, for example a weekday morning summary.")
                        .foregroundStyle(.secondary)
                }
                ForEach(runner.routines) { routine in
                    RoutineEditor(routine: routine, runner: runner)
                }
                HStack(spacing: 8) {
                    Button("Add Routine") { _ = runner.add() }
                }
            } header: {
                Text("Routines")
            } footer: {
                Text("Runs at the set time while the Mac is awake; if it was asleep, a missed routine runs once when it wakes. Pause keeps the time and does not run it. Stop takes it off the schedule. Changing the time does not run it. Results appear as a quiet card and stay in History.")
            }
            Section {
                if runner.jobsUnreadable {
                    Text("Jobs couldn't be read, so they were left alone.")
                        .foregroundStyle(.secondary)
                } else if runner.jobs.isEmpty {
                    Text("No jobs yet. A job that is waiting stays waiting until you resume it.")
                        .foregroundStyle(.secondary)
                }
                ForEach(runner.jobs, id: \.id) { job in
                    JobControlRow(job: job, runner: runner)
                }
            } header: {
                Text("Jobs")
            } footer: {
                Text("Resume continues a job that is waiting or was interrupted. Cancel stops it. A waiting job is not marked finished.")
            }
            Section("History") {
                if runner.runs.isEmpty {
                    Text("Nothing has run yet.").foregroundStyle(.secondary)
                }
                ForEach(runner.runs.prefix(15)) { run in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(run.routineName).fontWeight(.semibold)
                            if let engine = run.engine.flatMap(RouterEngine.init(rawValue:)) {
                                Text(engine.title).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(run.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(run.failed ? "Didn't finish" : "Finished")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(run.failed ? .red : .secondary)
                        Text(run.output).lineLimit(3).foregroundStyle(run.failed ? .red : .secondary).textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { AddRoutineVoice.sync(saved: !runner.routines.isEmpty) }
        .onDisappear { AddRoutineVoice.close() }
        .onChange(of: runner.routines.count) { AddRoutineVoice.sync(saved: !runner.routines.isEmpty) }
    }
}

private struct RoutineEditor: View {
    let routine: Routine
    let runner: RoutineRunner

    private var controls: AssistantControlBoard.RoutineControls {
        runner.routineControls(for: routine)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<Routine, T>) -> Binding<T> {
        Binding(get: { routine[keyPath: keyPath] }, set: { value in
            var copy = routine
            copy[keyPath: keyPath] = value
            runner.update(copy)
        })
    }

    var body: some View {
        DisclosureGroup {
            TextField("Name", text: binding(\.name))
            TextField("Prompt", text: binding(\.prompt), prompt: Text("e.g. Summarize what changed in my repos since yesterday"), axis: .vertical)
                .lineLimit(2...5)
            Picker("Days", selection: binding(\.schedule.days)) {
                ForEach(RoutineSchedule.Days.allCases) { days in Text(days.title).tag(days) }
            }
            Text(controls.status)
                .font(.caption.weight(.semibold))
                .accessibilityLabel("Status, \(controls.status)")
            Text(controls.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
            DatePicker("Time", selection: Binding(get: {
                Calendar.current.date(bySettingHour: routine.schedule.hour, minute: routine.schedule.minute, second: 0, of: Date()) ?? Date()
            }, set: { date in
                var copy = routine
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                copy.schedule = RoutineSchedule(days: routine.schedule.days, hour: parts.hour ?? 9, minute: parts.minute ?? 0)
                runner.update(copy)
            }), displayedComponents: .hourAndMinute)
            Picker("Engine", selection: binding(\.engine)) {
                Text("Auto").tag(RouterChoice.auto)
                ForEach(RouterEngine.allCases) { engine in Text(engine.title).tag(RouterChoice.engine(engine)) }
            }
            HStack {
                if controls.pause {
                    Button("Pause") { runner.pause(routine) }
                        .accessibilityLabel("Pause \(routine.name)")
                }
                if controls.resume {
                    Button("Resume") { runner.resume(routine) }
                        .accessibilityLabel("Resume \(routine.name)")
                }
                if controls.stop {
                    Button("Stop", role: .destructive) { runner.stop(routine) }
                        .accessibilityLabel("Stop \(routine.name)")
                }
            }
            HStack {
                Button(runner.running.contains(routine.id) ? "Running…" : "Run Now") { runner.runNow(routine) }
                    .disabled(runner.running.contains(routine.id) || routine.prompt.trimmingCharacters(in: .whitespaces).isEmpty || !controls.runNow)
                    .accessibilityLabel(runner.running.contains(routine.id) ? "Running" : "Run Now")
                Spacer()
                Button("Delete", role: .destructive) { runner.delete(routine.id) }
                    .accessibilityLabel("Delete \(routine.name)")
            }
        } label: {
            Toggle(isOn: Binding(get: {
                let status = runner.routineControls(for: routine).status
                return status == "Scheduled" || status == "Running"
            }, set: { on in
                let controls = runner.routineControls(for: routine)
                if on {
                    if controls.resume { runner.resume(routine) } else { runner.schedule(routine) }
                } else if controls.pause {
                    runner.pause(routine)
                }
            })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(routine.name)
                    Text(routine.schedule.summary).font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityLabel("\(routine.name), \(runner.routineControls(for: routine).status), \(routine.schedule.summary)")
        }
    }
}

private struct JobControlRow: View {
    let job: AssistantJobLedger.Job
    let runner: RoutineRunner

    private var face: AssistantControlBoard.JobControls {
        AssistantControlBoard.jobControls(job)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(face.phase).fontWeight(.semibold)
                Spacer()
                Text(face.goal).foregroundStyle(.secondary).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(face.phase), \(face.goal)")
            if let waiting = face.waiting, !waiting.isEmpty {
                Text(waiting).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if face.resume {
                    Button("Resume") { runner.resumeJob(job.id) }
                        .accessibilityLabel("Resume \(face.goal)")
                }
                if face.cancel {
                    Button("Cancel") { runner.cancelJob(job.id) }
                        .accessibilityLabel("Cancel \(face.goal)")
                }
            }
            if let result = face.result {
                AssistantResultActions(face: result)
            }
        }
    }
}

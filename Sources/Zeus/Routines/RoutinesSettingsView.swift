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
/// The page uses the same glass cards as Memory. Run now is the primary. Delete is the danger control.
/// A running routine stays Running and does not offer Done.
struct RoutinesSettingsView: View {
    let runner = RoutineRunner.shared

    var body: some View {
        VStack(alignment: .leading, spacing: Glass.gap) {
            if let problem = runner.problem {
                GlassCard(title: "Routines need attention") {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Glass.warn)
                            .accessibilityHidden(true)
                        Text(problem)
                            .font(Glass.body)
                            .foregroundStyle(Glass.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Routines problem: \(problem)")
                }
            }
            if runner.routines.isEmpty {
                GlassCard(title: "Saved prompts") {
                    Text("No routines yet. A routine is a prompt ZEUS runs for you, for example a weekday morning summary.")
                        .font(Glass.body)
                        .foregroundStyle(Glass.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Add Routine") { _ = runner.add() }
                        .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
                        .frame(minHeight: CGFloat(MemoryJobRoutinePolish.actionHeight))
                        .accessibilityHint("Adds a weekday routine at 9:00. It does not run until you press Run now.")
                }
            } else {
                ForEach(runner.routines) { routine in
                    RoutineEditor(routine: routine, runner: runner)
                }
                Button("Add Routine") { _ = runner.add() }
                    .buttonStyle(GlassButtonStyle(kind: .secondary, compact: true))
                    .frame(minHeight: CGFloat(MemoryJobRoutinePolish.actionHeight))
                    .accessibilityHint("Adds another routine. It does not run until you press Run now.")
            }
            Text("Runs at the set time while the Mac is awake. If it was asleep, a missed routine runs once when it wakes. Results appear as a quiet card and stay in History.")
                .font(Glass.caption)
                .foregroundStyle(Glass.secondary)
                .fixedSize(horizontal: false, vertical: true)
            GlassCard(title: "History") {
                if runner.runs.isEmpty {
                    Text("Nothing has run yet.")
                        .font(Glass.body)
                        .foregroundStyle(Glass.secondary)
                }
                ForEach(Array(runner.runs.prefix(15))) { run in
                    HistoryRow(run: run)
                }
                if runner.runs.count > 15 {
                    Text("Showing the latest 15.")
                        .font(Glass.caption)
                        .foregroundStyle(Glass.tertiary)
                }
            }
        }
        .onAppear { AddRoutineVoice.sync(saved: !runner.routines.isEmpty) }
        .onDisappear { AddRoutineVoice.close() }
        .onChange(of: runner.routines.count) { AddRoutineVoice.sync(saved: !runner.routines.isEmpty) }
    }
}

private struct HistoryRow: View {
    let run: RoutineRun

    var body: some View {
        let engine = run.engine.flatMap(RouterEngine.init(rawValue:))?.title
        let when = run.date.formatted(date: .abbreviated, time: .shortened)
        let chrome = MemoryJobRoutinePolish.history(name: run.routineName, failed: run.failed, when: when, engine: engine)
        VStack(alignment: .leading, spacing: 4) {
            GlassDivider()
            Text(chrome.title)
                .font(Glass.bodyStrong)
                .foregroundStyle(Glass.text)
                .lineLimit(1)
            Text(chrome.note)
                .font(Glass.caption)
                .foregroundStyle(run.failed ? Glass.bad : Glass.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(run.output)
                .font(Glass.caption)
                .foregroundStyle(Glass.secondary)
                .lineLimit(4)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RoutineEditor: View {
    let routine: Routine
    let runner: RoutineRunner

    private func binding<T>(_ keyPath: WritableKeyPath<Routine, T>) -> Binding<T> {
        Binding(get: { routine[keyPath: keyPath] }, set: { value in
            var copy = routine
            copy[keyPath: keyPath] = value
            runner.update(copy)
        })
    }

    var body: some View {
        let running = runner.running.contains(routine.id)
        let chrome = MemoryJobRoutinePolish.routine(name: routine.name, schedule: routine.schedule.summary,
                                                     enabled: routine.enabled, running: running, prompt: routine.prompt,
                                                     reducedMotion: Motion.reduced)
        let waiting = MemoryJobRoutinePolish.job(phase: .running, goal: chrome.title, waiting: nil, irreversibleCommitted: false,
                                                  reducedMotion: Motion.reduced)
        GlassCard {
            GlassRow(title: chrome.title, note: chrome.note) {
                GlassToggle(isOn: binding(\.enabled), label: "\(chrome.title), \(chrome.status)")
            }
            .accessibilityLabel(chrome.voiceOver)
            GlassDivider()
            RoutineGlassField(placeholder: "Name", text: binding(\.name), multiline: false)
                .accessibilityLabel("Name")
            RoutineGlassField(placeholder: "e.g. Summarize what changed in my repos since yesterday",
                              text: binding(\.prompt), multiline: true)
                .accessibilityLabel("Prompt")
            GlassRow(title: "Days") {
                GlassSegmented(options: RoutineSchedule.Days.allCases.map { ($0, $0.title) },
                               selection: binding(\.schedule.days))
                    .accessibilityLabel("Days")
            }
            GlassRow(title: "Time", note: "Local time on this Mac.") {
                if TopBarStyle.isSnapshot {
                    Text(String(format: "%02d:%02d", routine.schedule.hour, routine.schedule.minute))
                        .font(Glass.font(12, .semibold).monospacedDigit())
                        .foregroundStyle(Glass.text)
                        .accessibilityLabel("Time")
                } else {
                    DatePicker("Time", selection: Binding(get: {
                        Calendar.current.date(bySettingHour: routine.schedule.hour, minute: routine.schedule.minute, second: 0, of: Date()) ?? Date()
                    }, set: { date in
                        var copy = routine
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                        copy.schedule = RoutineSchedule(days: routine.schedule.days, hour: parts.hour ?? 9, minute: parts.minute ?? 0)
                        runner.update(copy)
                    }), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .accessibilityLabel("Time")
                }
            }
            GlassRow(title: "Engine", note: "Auto lets ZEUS choose.") {
                GlassMenu(options: engineOptions, selection: binding(\.engine))
                    .accessibilityLabel("Engine")
            }
            GlassDivider()
            HStack(spacing: 8) {
                Button(chrome.runTitle) { runner.run(routine, manual: true) }
                    .buttonStyle(GlassButtonStyle(kind: .primary, compact: true))
                    .frame(minHeight: CGFloat(MemoryJobRoutinePolish.actionHeight))
                    .disabled(!chrome.runEnabled)
                    .accessibilityHint(running && !waiting.showsDone
                        ? "Still running. This is not finished."
                        : "Runs this prompt now. The schedule stays as it is.")
                Spacer(minLength: 12)
                Button(chrome.deleteTitle, role: .destructive) { runner.delete(routine.id) }
                    .buttonStyle(GlassButtonStyle(kind: .danger, compact: true))
                    .frame(minHeight: CGFloat(MemoryJobRoutinePolish.actionHeight))
                    .accessibilityLabel("Delete \(chrome.title)")
            }
        }
    }

    private var engineOptions: [(RouterChoice, String)] {
        [(.auto, "Auto")] + RouterEngine.allCases.map { (.engine($0), $0.title) }
    }
}

/// A full-width glass field. Snapshots draw the text, the same way GlassField does.
private struct RoutineGlassField: View {
    let placeholder: String
    let text: Binding<String>
    var multiline: Bool

    var body: some View {
        Group {
            if TopBarStyle.isSnapshot {
                Text(text.wrappedValue.isEmpty ? placeholder : text.wrappedValue)
                    .foregroundStyle(text.wrappedValue.isEmpty ? Glass.tertiary : Glass.text)
                    .frame(maxWidth: .infinity, alignment: multiline ? .topLeading : .leading)
            } else if multiline {
                TextField(placeholder, text: text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Glass.text)
                    .lineLimit(2...5)
            } else {
                TextField(placeholder, text: text)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Glass.text)
            }
        }
        .font(Glass.body)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: CGFloat(MemoryJobRoutinePolish.actionHeight), alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Glass.hairline, lineWidth: 1))
    }
}

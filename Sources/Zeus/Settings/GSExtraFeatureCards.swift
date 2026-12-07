import AppKit
import SwiftUI
import ZeusCore

/// Native Glance cards restoring active subsystems (Routines, Proactive Briefs, To-do Settings,
/// Model Router, Agent Behavior, and Stickies) into the live Settings window.

@MainActor
struct GSRoutinesCard: View {
    private var runner: RoutineRunner { RoutineRunner.shared }

    var body: some View {
        GSCard("Routines") {
            if let problem = runner.problem, !problem.isEmpty {
                GSInfo(text: problem)
            }
            if runner.routines.isEmpty {
                GSEmptyState(
                    symbol: "clock.arrow.2.circlepath",
                    title: "No routines yet",
                    text: "Saved prompts that run on a schedule while your Mac is awake."
                )
            } else {
                ForEach(Array(runner.routines.enumerated()), id: \.element.id) { index, routine in
                    if index > 0 { GSDivider() }
                    GSRoutineRow(routine: routine, runner: runner)
                }
            }
            GSDivider()
            GSRow(symbol: "plus.circle", title: "Scheduled routines", text: "Runs through your model router and saves results in history.") {
                Button("Add Routine") { _ = runner.add() }
                    .buttonStyle(GSButtonStyle(prominent: true))
                    .accessibilityLabel("Add scheduled routine")
            }
            if !runner.runs.isEmpty {
                GSDivider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recent runs")
                        .font(OB.font(12, .semibold))
                        .foregroundStyle(GS.secondary)
                    ForEach(runner.runs.prefix(5)) { run in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(run.routineName)
                                    .font(OB.font(12.5, .semibold))
                                    .foregroundStyle(GS.text)
                                if let engine = run.engine.flatMap(RouterEngine.init(rawValue:)) {
                                    Text(engine.title)
                                        .font(OB.font(11.5))
                                        .foregroundStyle(GS.secondary)
                                }
                                Spacer()
                                Text(run.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(OB.font(11.5))
                                    .foregroundStyle(GS.secondary)
                            }
                            Text(run.output)
                                .font(GS.rowText)
                                .foregroundStyle(run.failed ? Theme.danger : GS.secondary)
                                .lineLimit(2)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .onAppear { AddRoutineVoice.sync(saved: !runner.routines.isEmpty) }
        .onDisappear { AddRoutineVoice.close() }
        .onChange(of: runner.routines.count) { AddRoutineVoice.sync(saved: !runner.routines.isEmpty) }
    }
}

@MainActor
private struct GSRoutineRow: View {
    let routine: Routine
    let runner: RoutineRunner
    @State private var expanded = false

    private func binding<T>(_ keyPath: WritableKeyPath<Routine, T>) -> Binding<T> {
        Binding(
            get: { routine[keyPath: keyPath] },
            set: { value in
                var copy = routine
                copy[keyPath: keyPath] = value
                runner.update(copy)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GSRow(symbol: "clock.badge.checkmark", title: routine.name, text: routine.schedule.summary) {
                HStack(spacing: 8) {
                    Button(expanded ? "Done" : "Edit") { expanded.toggle() }
                        .buttonStyle(GSButtonStyle())
                        .accessibilityLabel("\(expanded ? "Done editing" : "Edit") routine \(routine.name)")
                    Toggle(routine.name, isOn: binding(\.enabled))
                        .toggleStyle(GSToggleStyle())
                        .labelsHidden()
                        .accessibilityLabel("Enable routine \(routine.name)")
                }
            }
            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    GSRow(title: "Name") {
                        GSTextInput(text: binding(\.name), placeholder: "Morning summary", label: "Routine name")
                    }
                    GSRow(title: "Prompt") {
                        GSTextInput(text: binding(\.prompt), placeholder: "Summarize what changed in my repos", label: "Routine prompt")
                    }
                    GSRow(title: "Days") {
                        GSPopup(
                            selection: Binding(
                                get: { routine.schedule.days.title },
                                set: { title in
                                    var copy = routine
                                    let days = RoutineSchedule.Days.allCases.first { $0.title == title } ?? .weekdays
                                    copy.schedule = RoutineSchedule(days: days, hour: copy.schedule.hour, minute: copy.schedule.minute)
                                    runner.update(copy)
                                }
                            ),
                            options: RoutineSchedule.Days.allCases.map(\.title),
                            label: "Routine days"
                        )
                    }
                    GSRow(title: "Time") {
                        DatePicker(
                            "Routine time",
                            selection: Binding(
                                get: {
                                    Calendar.current.date(bySettingHour: routine.schedule.hour, minute: routine.schedule.minute, second: 0, of: Date()) ?? Date()
                                },
                                set: { date in
                                    var copy = routine
                                    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                                    copy.schedule = RoutineSchedule(days: copy.schedule.days, hour: parts.hour ?? 9, minute: parts.minute ?? 0)
                                    runner.update(copy)
                                }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                        .accessibilityLabel("Routine time")
                    }
                    GSRow(title: "Engine") {
                        let engineTitle: String = switch routine.engine {
                        case .auto: "Auto"
                        case .engine(let e): e.title
                        }
                        GSPopup(
                            selection: Binding(
                                get: { engineTitle },
                                set: { title in
                                    var copy = routine
                                    if title == "Auto" {
                                        copy.engine = .auto
                                    } else if let e = RouterEngine.allCases.first(where: { $0.title == title }) {
                                        copy.engine = .engine(e)
                                    }
                                    runner.update(copy)
                                }
                            ),
                            options: ["Auto"] + RouterEngine.allCases.map(\.title),
                            label: "Routine engine"
                        )
                    }
                    HStack(spacing: 8) {
                        Button(runner.running.contains(routine.id) ? "Running…" : "Run Now") {
                            runner.run(routine, manual: true)
                        }
                        .buttonStyle(GSButtonStyle(prominent: true))
                        .disabled(runner.running.contains(routine.id) || routine.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Spacer()
                        Button("Delete") { runner.delete(routine.id) }
                            .buttonStyle(GSButtonStyle(destructive: true))
                            .accessibilityLabel("Delete routine \(routine.name)")
                    }
                }
                .padding(.bottom, 6)
            }
        }
    }
}

@MainActor
struct GSProactiveCard: View {
    private var settings: ProactiveSettings { ProactiveSettings.shared }

    var body: some View {
        GSCard("Proactive briefs & nudges") {
            GSToggleRow(
                symbol: "sunrise",
                title: "Morning brief at first unlock",
                text: "Shows your calendar and to-dos once each morning on unlock.",
                isOn: Binding(get: { settings.morningBrief }, set: { ProactiveController.shared.setMorningBrief($0) })
            )
            GSDivider()
            GSToggleRow(
                symbol: "bell.badge",
                title: "Notify when a to-do is due",
                text: "Quietly nudges you when a scheduled to-do becomes due.",
                isOn: Binding(get: { settings.dueNudges }, set: { ProactiveController.shared.setDueNudges($0) })
            )
            GSDivider()
            GSRow(symbol: "sun.max", title: "Preview today\u{2019}s brief", text: "Stays quiet while full screen or during Focus.") {
                Button("Show Today\u{2019}s Brief") { ProactiveController.shared.previewBrief() }
                    .buttonStyle(GSButtonStyle())
            }
            if let problem = settings.problem, !problem.isEmpty {
                GSInfo(text: problem)
            }
        }
        .onAppear { ProactiveController.shared.refreshProblem() }
    }
}

@MainActor
struct GSTodoSettingsCard: View {
    private var todos: TodoController { TodoController.shared }

    var body: some View {
        GSCard("To-do & reminders") {
            GSToggleRow(
                symbol: "checklist",
                title: "Mirror into Apple Reminders",
                text: todos.remindersMirror && !todos.remindersAllowed
                    ? "Reminders access is off. Allow it in Settings \u{203A} Permissions."
                    : "Only reminders Zeus creates. Needs Reminders access.",
                isOn: Binding(get: { todos.remindersMirror }, set: { todos.remindersMirror = $0 })
            )
            GSDivider()
            GSToggleRow(
                symbol: "sparkles",
                title: "Learn from how you use to-dos",
                text: "Remembers recurring tasks and usual times on this Mac.",
                isOn: Binding(get: { todos.learningEnabled }, set: { todos.learningEnabled = $0 })
            )
            GSDivider()
            GSRow(symbol: "trash", title: "Clear what Zeus learned", text: "Wipes learned patterns. Your to-dos stay.") {
                Button("Clear learning") { todos.clearLearning() }
                    .buttonStyle(GSButtonStyle())
            }
        }
    }
}

@MainActor
struct GSAgentBehaviorCard: View {
    private var settings: AgentSettings { AgentSettings.shared }
    private var answers: QuestionAnswers { QuestionAnswers.shared }

    var body: some View {
        GSCard("Agent behavior") {
            GSToggleRow(
                symbol: "checkmark.rectangle",
                title: "Show a card when an agent finishes",
                text: "Displays a quiet summary card when a coding agent completes.",
                isOn: Binding(get: { settings.completionCards }, set: { settings.completionCards = $0 })
            )
            GSDivider()
            GSToggleRow(
                symbol: "speaker.wave.2",
                title: "Play a sound when an agent finishes",
                text: "Plays the completion chime when a run ends.",
                isOn: Binding(get: { settings.completionSound }, set: { settings.completionSound = $0 })
            )
            GSDivider()
            GSToggleRow(
                symbol: "rectangle.inset.filled",
                title: "Stay quiet while an app is full screen",
                text: "Holds completion cards and sounds in full-screen apps.",
                isOn: Binding(get: { settings.quietInFullScreen }, set: { settings.quietInFullScreen = $0 })
            )
            GSDivider()
            GSToggleRow(
                symbol: "mic.slash",
                title: "Stop agents by voice",
                text: "Saying stop all agents halts runs Zeus started or hooked.",
                isOn: Binding(get: { settings.voiceStop }, set: { settings.voiceStop = $0 })
            )
            GSDivider()
            GSRow(
                symbol: "questionmark.bubble",
                title: "Question answers",
                text: answers.tracker.path == .allowWithAnswers ? "Filled directly into the agent prompt." : "Sent as a follow-up message."
            ) {
                if answers.tracker.path == .denyWithAnswer {
                    Button("Try Again") { answers.reset() }
                        .buttonStyle(GSButtonStyle())
                        .accessibilityLabel("Retry direct question answers")
                }
            }
        }
    }
}

@MainActor
struct GSModelRouterCard: View {
    private var settings: RouterSettings { RouterSettings.shared }

    var body: some View {
        GSCard("Task routing") {
            ForEach(Array(RouterTask.allCases.enumerated()), id: \.element) { index, task in
                if index > 0 { GSDivider() }
                let choice = settings.choices[task] ?? .auto
                let currentTitle: String = switch choice {
                case .auto: "Auto"
                case .engine(let e): e.title
                }
                GSRow(symbol: "arrow.triangle.branch", title: task.title, text: settings.decide(task).reason) {
                    GSPopup(
                        selection: Binding(
                            get: { currentTitle },
                            set: { title in
                                if title == "Auto" {
                                    settings.set(.auto, for: task)
                                } else if let engine = task.ranking.first(where: { $0.title == title }) {
                                    settings.set(.engine(engine), for: task)
                                }
                            }
                        ),
                        options: ["Auto"] + task.ranking.map(\.title),
                        label: "\(task.title) model router"
                    )
                }
            }
            GSDivider()
            GSRow(symbol: "arrow.clockwise", title: "Installed AI tools", text: "Rescan CLI tools and local model servers.") {
                Button("Look Again") { settings.refresh() }
                    .buttonStyle(GSButtonStyle())
            }
        }
        .onAppear { settings.refresh() }
    }
}

@MainActor
struct GSStickiesQuickCard: View {
    var body: some View {
        GSCard("Stickies") {
            GSRow(symbol: "note.text.badge.plus", title: "Floating stickies", text: "Quick notes that stay on your desktop and can save to your Memory vault.") {
                HStack(spacing: 8) {
                    GSStatus(
                        ok: TodoController.shared.connection != nil,
                        text: TodoController.shared.connection == nil ? "Local only" : "Vault ready"
                    )
                    Button("New sticky") { _ = StickiesController.shared.new() }
                        .buttonStyle(GSButtonStyle(prominent: true))
                }
            }
        }
        .onAppear { NoteButtonVoice.open() }
        .onDisappear { NoteButtonVoice.close() }
    }
}

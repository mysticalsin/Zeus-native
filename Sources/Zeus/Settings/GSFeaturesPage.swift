import AppKit
import SwiftUI
import ZeusCore

/// The fast path speaks whether simple commands run at once. It does not run a command or change the switch.
enum FastPathVoice {
    @MainActor static var speakPath: () -> Void = {}
}

/// The Teleprompter card speaks which of its five switches are on. It does not change them.
enum PrompterSetupVoice {
    @MainActor static var speakSetup: () -> Void = {}
}

/// The Browser agent card speaks whether it may work, the step limit, and which browser. It does not start a task.
enum BrowserAgentVoice {
    @MainActor static var speakAgent: () -> Void = {}
}

/// The extra ask-words speak the count and the built-in list. The words stay unspoken, and no task starts.
enum AskWordsVoice {
    @MainActor static var speakAsk: () -> Void = {}
}

/// The Coding in the terminal card speaks the agent and the terminal. It does not start a session.
enum CodingSetupVoice {
    @MainActor static var speakSetup: () -> Void = {}
}

/// The Research card speaks the depth and whether reports use the default folder. It does not start research.
enum ResearchSetupVoice {
    @MainActor static var speakSetup: () -> Void = {}
}

/// The Scribe card speaks when a meeting starts and what holds an automatic start. It does not start a meeting.
enum ScribeSetupVoice {
    @MainActor static var speakSetup: () -> Void = {}
}

/// The model cap speaks the Sonnet ceiling and whether a pin is saved. The pin text stays unspoken.
enum ModelCapVoice {
    @MainActor static var speakCap: () -> Void = {}
}

/// Settings › Features: a switch and the options for the things Zeus does on its own.
@MainActor
struct FeaturesSettingsPage: View {
    private var store: SettingsStore { .shared }
    @AppStorage(CodingTool.preferenceKey) private var codingTool = ""
    @AppStorage(TerminalApp.preferenceKey) private var terminal = ""
    @AppStorage("prompter.followPresentation") private var followPresentation = false
    @AppStorage("prompter.followAdvances") private var advanceSlides = false
    @AppStorage("prompterWindow.private") private var hideFromSharing = true
    @AppStorage("prompterWindow.mirror") private var mirror = false
    @AppStorage("prompterWindow.countdown") private var countdown = true
    @State private var heyClickyRevision = 0
    @State private var browserWorkflowRevision = 0
    @State private var browserWorkflowNote: String?
    @State private var installedVoices: [(id: String, label: String)] = []
    @State private var explanationVoiceID = UserDefaults.standard.string(forKey: ExplanationSystemVoices.preferenceKey) ?? ""

    var body: some View {
        GSPageHeading(section: .features, subtitle: "What Zeus does on its own, and how far it may go.")
            .padding(.bottom, -GS.cardGap)
        GSCard("Instant commands") {
            GSToggleRow(symbol: "bolt", title: "Fast path", text: "Simple commands (open an app, volume, timers, to-dos, Beamer) run the moment you finish speaking. Off sends every command to the AI.",
                        isOn: store.boolBinding("fastPath.enabled"))
            GSInfo(text: "Which engine understands you, and its monthly cost cap, are on the Engine page.")
        }
        GSCard("Teleprompter") {
            GSToggleRow(symbol: "play.rectangle", title: "Follow my presentation", text: "Opens the prompter on its own when a Keynote or PowerPoint slideshow starts, with each slide\u{2019}s notes.",
                        isOn: prompter($followPresentation))
            GSDivider()
            GSToggleRow(symbol: "forward.end", title: "Advance slides when I finish their notes", text: "Voice-follow moves to the next slide. Off while you use a clicker.", isOn: prompter($advanceSlides))
            GSDivider()
            GSToggleRow(symbol: "eye.slash", title: "Hide the prompter from screen sharing", text: "You see it; shares and recordings don\u{2019}t.", isOn: prompter($hideFromSharing))
            GSDivider()
            GSToggleRow(symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right", title: "Mirror the text", text: "For a prompter glass.", isOn: prompter($mirror))
            GSDivider()
            GSToggleRow(symbol: "timer", title: "Count down before rolling", text: "A short countdown before the text starts scrolling, so you can get ready.", isOn: prompter($countdown))
        }
        GSCard("Browser agent") {
            GSToggleRow(symbol: "globe", title: "Let Zeus work in Chrome", text: "Web tasks you ask for, step by step, with a card you can stop. Passwords and card fields are always left to you.",
                        isOn: store.boolBinding("browserAgent.enabled"))
            GSDivider()
            GSRow(symbol: "slider.horizontal.3", title: "Mode", text: "Auto uses read-only Ask mode for questions and Act mode for actions. Prefix a goal with /ask, /act, /dev or /plan to override one run.") {
                GSPopup(selection: store.stringBinding("browserAgent.mode"), options: FeatureSettings.browserModeChoices, label: "Browser agent mode")
            }
            GSDivider()
            GSToggleRow(symbol: "checklist", title: "Plan before acting", text: "Drafts a short step plan and waits for your approval card before clicking or typing.",
                        isOn: store.boolBinding("browserAgent.planBeforeAct"))
            GSDivider()
            GSRow(symbol: "list.number", title: "Most steps per task", text: "It stops and tells you when it runs out. Say \u{201C}continue\u{201D} or run zeus browse --continue to keep going.") {
                GSPopup(selection: store.stringBinding("browserAgent.maxSteps"), options: FeatureSettings.browserStepChoices.map(String.init), label: "Most steps per task")
            }
            GSDivider()
            GSRow(symbol: "hand.raised", title: "Always ask before", text: "Words on a button or link, separated by commas. Buying, sending, deleting and posting always ask already.") {
                GSTextInput(text: store.stringBinding("browserAgent.alwaysAsk"), placeholder: "e.g. apply, invite", label: "Always ask before")
            }
            GSDivider()
            browserWorkflowsRow
            GSDivider()
            GSToggleRow(symbol: "bell.badge", title: "Scheduled page watches", text: "Opt-in HTTPS checks on saved pages, alerting in the notch when a condition matches. Off by default and never turned on by import.",
                        isOn: store.boolBinding("browserAgent.watchesEnabled"))
            GSDivider()
            GSRow(symbol: "macwindow", title: "Browser for the agent", text: "Your Chrome uses the Zeus extension and your own logins. A separate browser has its own profile and never touches your Chrome.") {
                HStack(spacing: 8) {
                    GSPopup(selection: store.stringBinding("browserAgent.backend"), options: FeatureSettings.browserBackendChoices, label: "Browser for the agent")
                }
            }
            GSDivider()
            if BrowserAgentBackendKind.resolve(setting: store.string("browserAgent.backend")) == .separate {
                GSBrowserUseRows()
            } else {
                GSInfo(text: "Choose the separate browser to set it up. You can also run one task in it with: zeus browse --separate \"<goal>\".")
            }
        }
        GSCard("Coding in the terminal") {
            GSRow(symbol: "chevron.left.forwardslash.chevron.right", title: "Default coding agent", text: "Used when you say \u{201C}fix the login bug in zeus\u{201D} without naming one.") {
                GSPopup(selection: Binding(get: { CodingTool(rawValue: codingTool)?.title ?? CodingTool.claude.title },
                                           set: { title in codingTool = (CodingTool.allCases.first { $0.title == title } ?? .claude).rawValue }),
                        options: CodingTool.allCases.map(\.title), label: "Default coding agent")
            }
            GSDivider()
            GSRow(symbol: "terminal", title: "Terminal app", text: "Automatic uses the one you have open, then Ghostty, iTerm, Warp, then Terminal.") {
                GSPopup(selection: Binding(get: { TerminalApp(rawValue: terminal)?.title ?? "Automatic" },
                                           set: { title in terminal = TerminalApp.allCases.first { $0.title == title }?.rawValue ?? "" }),
                        options: ["Automatic"] + TerminalApp.allCases.map(\.title), label: "Terminal app")
            }
        }
        scribeCard
        SpeakerRecognitionCard()
        GSCard("Research") {
            GSRow(symbol: "magnifyingglass", title: "Depth", text: "Quick takes a few searches. Deep reads many sources and takes minutes. You can always say \u{201C}deep research\u{201D}.") {
                GSPopup(selection: store.stringBinding("research.depth"), options: FeatureSettings.researchDepthChoices, label: "Research depth")
            }
            GSDivider()
            GSRow(symbol: "folder", title: "Save reports in", text: folderText) {
                HStack(spacing: 8) {
                    Button("Choose") { chooseFolder() }.buttonStyle(GSButtonStyle())
                    if !store.string("research.folder").isEmpty { Button("Default") { store.set("research.folder", "") }.buttonStyle(GSButtonStyle()) }
                }
            }
        }
        Group {
            desktopPointingCard
            GSDesktopCopilotCard()
            GSZeusLiveCard()
            visualExplanationCard
            GSCard("Models Zeus uses") {
                ForEach(Array(RouterEngine.allCases.enumerated()), id: \.element) { index, engine in
                    if index > 0 { GSDivider() }
                    HStack(spacing: 0) {
                        EngineBrandLogo(agentLabel: engine.title, size: 20, tint: GS.text)
                            .frame(width: 42, alignment: .leading).accessibilityHidden(true)
                        GSRow(title: engine.title, text: "Uses a quick model for simple asks and a deeper one for harder ones.")
                    }
                }
                GSInfo(text: "Zeus acts with Haiku, or Sonnet at most, and the same size on every other engine. Your own coding sessions keep their own models.")
                GSDetails(text: modelDetails)
            }
            GSModelRouterCard()
            GSRoutinesCard()
            GSProactiveCard()
            GSTodoSettingsCard()
            GSStickiesQuickCard()
            GSUtilitiesCards()
        }
    }

    private var browserWorkflowsRow: some View {
        let _ = browserWorkflowRevision
        let workflows: [BrowserAgentWorkflow] = TopBarStyle.isSnapshot ? [] : BrowserAgentRunner.shared.workflowStore.load()
        let hasLastRun = !TopBarStyle.isSnapshot && BrowserAgentRunner.shared.lastCompletedRun != nil
        let subtitle: String = {
            if let note = browserWorkflowNote, !note.isEmpty { return note }
            if workflows.isEmpty {
                return "No saved workflows yet. Run a task with --save-workflow <name>, or save the last run as a value-free template."
            }
            let preview = workflows.prefix(3).map(\.name).joined(separator: ", ")
            let suffix = workflows.count > 3 ? " +\(workflows.count - 3) more" : ""
            return "\(workflows.count) saved (\(preview)\(suffix)). Typed inputs are scrubbed to placeholders."
        }()
        return GSRow(symbol: "arrow.triangle.2.circlepath", title: "Saved workflows", text: subtitle) {
            HStack(spacing: 8) {
                Button("Save last run") {
                    guard let last = BrowserAgentRunner.shared.lastCompletedRun else { return }
                    let defaultName = String(last.goal.prefix(40))
                    switch BrowserAgentRunner.shared.saveLastRunAsWorkflow(name: defaultName) {
                    case .success(let saved):
                        browserWorkflowNote = "Saved “\(saved.name)” (\(saved.steps.count) scrubbed steps)."
                    case .failure(let error):
                        browserWorkflowNote = error.localizedDescription
                    }
                    browserWorkflowRevision += 1
                }
                .buttonStyle(GSButtonStyle())
                .disabled(!hasLastRun)
                if !workflows.isEmpty {
                    Button("Clear") {
                        try? BrowserAgentRunner.shared.workflowStore.clear()
                        browserWorkflowNote = "Cleared saved workflows."
                        browserWorkflowRevision += 1
                    }
                    .buttonStyle(GSButtonStyle())
                }
            }
        }
    }

    private var desktopPointingCard: some View {
        let pointingOn = store.bool("pointing.enabled")
        let warnings = pointingShortcutWarnings
        return GSCard("Desktop pointing") {
            GSToggleRow(symbol: "hand.point.up.left", title: "Enable desktop pointing",
                        text: "Hold the pointing keys, ask about what is under your pointer, and Zeus rings it and answers aloud. Nothing is captured until you hold the keys.",
                        isOn: store.boolBinding("pointing.enabled"))
            GSDivider()
            GSRow(symbol: "keyboard", title: "Pointing keys",
                  text: "Control-Option is also Talk to Zeus. Pick Right Option or Fn for a separate pointing turn.") {
                GSPopup(selection: store.stringBinding("pointing.shortcut"),
                        options: SettingsCatalog.option("pointing.shortcut")?.choices ?? ["Control-Option", "Right Option", "Fn (Globe)"],
                        label: "Pointing keys")
            }
            .disabled(!pointingOn)
            .opacity(pointingOn ? 1 : 0.5)
            if pointingOn, !warnings.isEmpty {
                ForEach(warnings, id: \.self) { warning in
                    GSInfo(text: warning)
                }
            }
            GSDivider()
            GSToggleRow(symbol: "scribble.variable", title: "Draw while held",
                        text: "Leaves a trail on the screen while you hold the pointing keys. Clicks still reach your apps.",
                        isOn: store.boolBinding("pointing.drawWhileHeld"))
                .disabled(!pointingOn)
                .opacity(pointingOn ? 1 : 0.5)
            GSDivider()
            GSToggleRow(symbol: "camera.viewfinder", title: "Send a screenshot with each question",
                        text: "Off asks using only what is under your pointer. On sends the display under your pointer once per question, never saved.",
                        isOn: store.boolBinding("pointing.sendScreenshot"))
                .disabled(!pointingOn)
                .opacity(pointingOn ? 1 : 0.5)
            GSDivider()
            GSRow(symbol: "sparkles", title: "Provider",
                  text: "Auto uses the first provider with a saved key that responds.") {
                GSPopup(selection: store.stringBinding("pointing.provider"),
                        options: SettingsCatalog.option("pointing.provider")?.choices ?? ["Auto", "Anthropic + ElevenLabs", "OpenAI", "Zeus setup"],
                        label: "Desktop pointing provider")
            }
            .disabled(!pointingOn)
            .opacity(pointingOn ? 1 : 0.5)
            GSDivider()
            GSToggleRow(symbol: "text.cursor", title: "Double-tap Control to type a question",
                        text: "Two quick taps on Control open a small box to type a question about what is under your pointer.",
                        isOn: store.boolBinding("pointing.textEntry"))
                .disabled(!pointingOn)
                .opacity(pointingOn ? 1 : 0.5)
            GSDivider()
            GSToggleRow(symbol: "globe", title: "Use Fn+Control for dictation",
                        text: "Sets the dictation key to Fn+Control. Turning it off puts your previous dictation key back.",
                        isOn: store.boolBinding("pointing.dictationFnControl"))
            GSDivider()
            GSToggleRow(symbol: "cursorarrow.motionlines", title: "Show Zeus next to cursor",
                        text: "Anchors summoned presence panels near the pointer instead of the notch.",
                        isOn: store.boolBinding("presence.nearCursor"))
            GSDivider()
            GSToggleRow(symbol: "pencil.tip.crop.circle", title: "Screen annotation overlay",
                        text: "Allows temporary callout annotations on screen when you ask.",
                        isOn: store.boolBinding("annotate.enabled"))
            GSDivider()
            GSToggleRow(symbol: "memorychip", title: "Keep pointing snapshots in memory",
                        text: "Keeps up to three pointing snapshots in RAM for ten minutes.",
                        isOn: store.boolBinding("pointing.memory.enabled"))
                .disabled(!pointingOn)
                .opacity(pointingOn ? 1 : 0.5)
            if store.bool("pointing.memory.enabled") {
                let _ = heyClickyRevision
                GSDivider()
                GSRow(symbol: "trash", title: "Pointing memory", text: PointingSessionMemoryBridge.summary()) {
                    Button("Clear") {
                        PointingSessionMemoryBridge.clear()
                        heyClickyRevision += 1
                    }
                    .buttonStyle(GSButtonStyle())
                }
            }
            GSDivider()
            GSRow(symbol: "rectangle.and.pencil.and.ellipsis", title: "Whiteboard glass",
                  text: "Transparent click-through drawing glass over the active display.") {
                let _ = heyClickyRevision
                HStack(spacing: 8) {
                    Button(WhiteboardGlassOverlay.shared.isVisible ? "Hide glass" : "Open glass") {
                        WhiteboardGlassOverlay.shared.toggle()
                        heyClickyRevision += 1
                    }
                    .buttonStyle(GSButtonStyle())
                    Button("Clear turn marks") {
                        WhiteboardGlassOverlay.shared.clearTurnMarks()
                        heyClickyRevision += 1
                    }
                    .buttonStyle(GSButtonStyle())
                }
            }
        }
    }

    private var pointingShortcutWarnings: [String] {
        ShortcutConflicts.pointingWarnings(
            pointing: PointingSettings.shortcut,
            talk: Preferences.shared.pushToTalk,
            dictation: DictationSettings.shared.enabled ? DictationSettings.shared.key : nil,
            chat: ChatHotkeyMonitor.shared.hotkey,
            doubleControlTextEntry: store.bool("pointing.textEntry"),
            voiceOverOn: NSWorkspace.shared.isVoiceOverEnabled
        )
    }

    private var visualExplanationCard: some View {
        let visualOn = store.bool("explanation.enabled")
        return GSCard("Visual explanations") {
            GSToggleRow(symbol: "rectangle.on.rectangle.angled", title: "Enable visual explanations",
                        text: "Explain and edit diagrams in Chat with optional on-device narration. No capture starts automatically.",
                        isOn: store.boolBinding("explanation.enabled"))
            GSDivider()
            GSRow(symbol: "mic.badge.plus", title: "Spoken request shortcut",
                  text: "Active only inside the visual explanation window.") {
                GSPopup(selection: store.stringBinding("explanation.shortcut"),
                        options: SettingsCatalog.option("explanation.shortcut")?.choices ?? ["Command-Shift-Space", "Command-Shift-V"],
                        label: "Spoken request shortcut")
            }
            .disabled(!visualOn)
            .opacity(visualOn ? 1 : 0.5)
            GSDivider()
            GSToggleRow(symbol: "lock.shield", title: "Local-only mode",
                        text: "Allows only local loopback endpoints for visual explanations and pointing.",
                        isOn: store.boolBinding("explanation.localOnly"))
            GSDivider()
            GSRow(symbol: "waveform", title: "Explanation narration voice",
                  text: "Installed Mac voice used for visual explanation narration.") {
                GSPopup(selection: explanationVoiceBinding, options: explanationVoiceOptions, label: "Explanation narration voice")
            }
        }
        .onAppear {
            if installedVoices.isEmpty {
                installedVoices = Self.buildInstalledVoiceChoices()
            }
            explanationVoiceID = UserDefaults.standard.string(forKey: ExplanationSystemVoices.preferenceKey) ?? ""
        }
    }

    private static func buildInstalledVoiceChoices() -> [(id: String, label: String)] {
        let raw = ExplanationSystemVoices.installed()
        var baseCounts: [String: Int] = [:]
        for choice in raw {
            let base = "\(choice.name) (\(choice.language))"
            baseCounts[base, default: 0] += 1
        }
        var usedLabels: Set<String> = []
        return raw.map { choice in
            let base = "\(choice.name) (\(choice.language))"
            var label = base
            if (baseCounts[base] ?? 0) > 1 {
                let suffix = choice.id.split(separator: ".").last.map(String.init) ?? choice.id
                label = "\(base) · \(suffix)"
                if usedLabels.contains(label) {
                    label = "\(base) · \(choice.id)"
                }
            }
            usedLabels.insert(label)
            return (id: choice.id, label: label)
        }
    }

    private var explanationVoiceOptions: [String] {
        ["System default"] + installedVoices.map(\.label)
    }

    private var explanationVoiceBinding: Binding<String> {
        let choices = installedVoices
        return Binding(
            get: {
                guard !explanationVoiceID.isEmpty,
                      let match = choices.first(where: { $0.id == explanationVoiceID }) else { return "System default" }
                return match.label
            },
            set: { selected in
                guard !TopBarStyle.isSnapshot else { return }
                if let match = choices.first(where: { $0.label == selected }) {
                    explanationVoiceID = match.id
                    UserDefaults.standard.set(match.id, forKey: ExplanationSystemVoices.preferenceKey)
                } else {
                    explanationVoiceID = ""
                    UserDefaults.standard.removeObject(forKey: ExplanationSystemVoices.preferenceKey)
                }
            }
        )
    }

    private var scribeCard: some View {
        ScribeAutoStartCard(
            selection: store.stringBinding(ScribeAutoStartMode.settingID),
            block: store.autoStartBlock(),
            allow: { block in
                if block == .microphoneDenied { ScribeSettingsLink.open(pane: "Privacy_Microphone") } else { store.askForMicrophone() }
            })
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Coming back from System Settings after Allow: read the microphone again.
            store.microphoneMayHaveChanged()
        }
    }

    /// The exact model names and the pin override: useful to a person debugging, not part of the normal page.
    private var modelDetails: String {
        let lines = RouterEngine.allCases.map { engine -> String in
            let models = ModelCap.describe(engine)
            return "\(engine.title): quick \(models.fast), deep \(models.deep)"
        }
        return lines.joined(separator: "\n") + "\n\nA provider that renames models can be pinned with a modelCap.<engine>.<fast|deep> default. Anything larger than Sonnet is refused."
    }

    private var folderText: String {
        let path = store.string("research.folder")
        return path.isEmpty ? "Your second brain\u{2019}s ZEUS/Research, else Documents/Zeus Research." : ProjectIndex.tilde(path)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save here"
        if panel.runModal() == .OK, let url = panel.url { store.set("research.folder", url.path) }
    }

    /// A prompter switch: written, then an open prompter and the slideshow watcher pick it up.
    private func prompter(_ binding: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { binding.wrappedValue }, set: { binding.wrappedValue = $0; PrompterHub.shared.settingsChanged() })
    }
}

/// The text box the Settings pages share.
struct GSTextInput: View {
    @Binding var text: String
    var placeholder = ""
    let label: String

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .snapshotSafeText(text, placeholder: placeholder)
            .font(OB.font(13.5)).foregroundStyle(GS.text)
            .padding(.horizontal, 10).frame(width: 260, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
            .accessibilityLabel(label)
    }
}

/// The research buttons speak Choose, and whether Default is beside it. Allow on the Scribe card stays in that answer.
/// A folder path stays unspoken. Nothing is chosen or requested.
enum FolderButtonVoice {
    @MainActor static var speakFolder: () -> Void = {}
}

/// Scribe's one row, "When a meeting starts", and the row that names what blocks an automatic start, if anything.
/// It draws what it is given: the page supplies the choice, the block and the Allow action.
struct ScribeAutoStartCard: View {
    let selection: Binding<String>
    let block: ScribeAutoStartBlock?
    let allow: (ScribeAutoStartBlock) -> Void

    var body: some View {
        let mode = ScribeAutoStartMode.parse(selection.wrappedValue)
        GSCard("Scribe") {
            GSRow(symbol: "calendar.badge.clock", title: "When a meeting starts") {
                GSSegmentedChoice(
                    label: "When a meeting starts",
                    options: ScribeAutoStartMode.allCases.map { ($0.title, $0.title) },
                    selection: mode.title,
                    onSelect: { selection.wrappedValue = $0 }
                )
                .padding(.trailing, 13.5)
                .accessibilityValue(mode.title)
            }
            if mode == .automatic, let block, let words = ScribeMeetingCardText.reason(block) {
                GSDivider()
                GSRow(symbol: block == .firstRecordingOwed ? "record.circle" : "mic.slash", title: words) {
                    if block == .microphoneNotAsked || block == .microphoneDenied {
                        HStack(spacing: 8) {
                            Button("Allow") { allow(block) }
                                .buttonStyle(GSButtonStyle())
                                .accessibilityLabel("Allow microphone")
                        }
                        .padding(.trailing, 13.5)
                    }
                }
            }
        }
    }
}

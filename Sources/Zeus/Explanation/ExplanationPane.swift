import AppKit
import SwiftUI
import ZeusCore

/// Visual explanation speaks the spoken-request shortcut and whether requests stay on this Mac. It does not start one.
enum ExplainSetupVoice {
    @MainActor static var speakSetup: () -> Void = {}
}

/// The explanation retry buttons speak Retry opening this conversation, and Retry save.
/// Nothing is opened or saved.
enum RetryButtonVoice {
    @MainActor static var speakRetry: () -> Void = {}
    @MainActor static var read: () -> (open: String, save: String) = { ("Hidden", "Hidden") }
}

/// The explanation playback buttons speak Next caption, Pause, or Resume, and Stop, Return to scene, or Replay.
/// Nothing is played or stopped.
enum BeatButtonVoice {
    @MainActor static var speakBeat: () -> Void = {}
    @MainActor static var read: () -> (lead: String, tail: String) = { ("Away", "Away") }
}

/// Speak and Hold to talk. Nothing is spoken or started.
enum TalkButtonVoice {
    @MainActor static var speakTalk: () -> Void = {}
    @MainActor static var onPane = false
    @MainActor static var speak = "Away"
    @MainActor static var talk = "Away"

    @MainActor static func sync(speak: String, talk: String) {
        onPane = true
        self.speak = speak
        self.talk = talk
    }

    @MainActor static func close() {
        onPane = false
        speak = "Away"
        talk = "Away"
    }
}

/// Undo and Redo speak ready or dim while the visual explanation pane is up.
/// Nothing is undone or redone.
enum UndoButtonVoice {
    @MainActor static var speakUndo: () -> Void = {}
    /// The chat window is on screen. Hiding it does not close the pane's last reading.
    @MainActor static var windowUp = false
    /// The visual explanation pane is in the window.
    @MainActor static var pane = false
    @MainActor static var undo = false
    @MainActor static var redo = false

    @MainActor static func sync(_ controller: ExplanationController) {
        pane = true
        undo = controller.canUndo
        redo = controller.canRedo
    }

    @MainActor static func closePane() {
        pane = false
        undo = false
        redo = false
    }
}

/// The empty-scene prompts and Cancel speak whether each is on the pane. Nothing is typed or stopped.
enum LoopButtonVoice {
    @MainActor static var speakLoop: () -> Void = {}
    @MainActor static var prompts = false
    @MainActor static var cancel = false

    @MainActor static func sync(_ controller: ExplanationController) {
        if let scene = controller.scene {
            prompts = scene.objects.isEmpty && !scene.hasModel3D
        } else {
            prompts = false
        }
        cancel = controller.microphone.state != .idle
    }

    @MainActor static func close() {
        prompts = false
        cancel = false
    }
}

/// Capture selected display and Copy measurements speak ready or dim. Nothing is captured or copied.
enum ShotButtonVoice {
    @MainActor static var speakShot: () -> Void = {}
    @MainActor static var options = false
    @MainActor static var measures = false
    @MainActor static var shotReady = false
    @MainActor static var copyReady = false

    @MainActor static func sync(options: Bool, measures: Bool, shotReady: Bool, copyReady: Bool) {
        self.options = options
        self.measures = measures
        self.shotReady = shotReady
        self.copyReady = copyReady
    }

    @MainActor static func close() {
        options = false
        measures = false
        shotReady = false
        copyReady = false
    }
}

/// The scene send button speaks ready or dim, and whether Remove snapshot is on the page.
/// Nothing is sent or removed.
enum SceneButtonVoice {
    @MainActor static var speakScene: () -> Void = {}
    @MainActor static var sendReady = false
    @MainActor static var snap = false

    @MainActor static func sync(_ controller: ExplanationController) {
        let draft = !controller.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        sendReady = draft && controller.history != nil
        snap = controller.screenContext.snapshot != nil
    }

    @MainActor static func close() {
        sendReady = false
        snap = false
    }
}

/// Narration voice, the explanation microphone, caption mode, and Whisper. Names stay unspoken. Nothing starts.
enum ExplainHearVoice {
    @MainActor static var speakHear: () -> Void = {}
    /// Caption mode while an explanation is open. Closed means off. Reading it does not stop narration.
    @MainActor static var captionOn: () -> Bool = { false }
    /// The chosen explanation microphone, or nil for the system default. Reading it does not open the mic.
    @MainActor static var microphoneUID: () -> String? = { nil }
    /// Whether a model already loaded by Zeus is used. Reading it does not download one.
    @MainActor static var whisperOn: () -> Bool = { false }
}

/// The real Chat surface. Controls call the production controller; no canned scene
/// or simulated narration is substituted when a provider/permission is missing.
@MainActor
struct ExplanationPane: View {
    @Bindable var controller: ExplanationController
    let conversationID: UUID
    let submit: () -> Void
    private var reduceMotion: Bool { Motion.reduced }
    @AppStorage("opt.explanation.shortcut") private var shortcut = "Command-Shift-Space"
    @AppStorage("opt.explanation.localOnly") private var localOnly = "false"
    @AppStorage("opt.explanation.voice") private var voiceIdentifier = ""
    @State private var showing3D = false
    @State private var settingsOpen = false
    @State private var measuresOpen = false
    @State private var installedVoices: [ExplanationSystemVoices.Choice] = []
    @State private var visible = false
    @State private var selectedDisplay: UInt32 = 0
    @State private var snapshotImage: NSImage?
    @State private var diagnosticsJSON: String?

    var body: some View {
        watchDrawing(watchCapture(watchVoice(chrome)))
            .task(id: conversationID) { await controller.open(conversationID: conversationID) }
            .disabled(controller.isClosing)
    }

    private var chrome: some View {
        VStack(spacing: 0) {
            header
            ScrollView { column }
            Divider()
            composer.disabled(!controller.canInteract)
        }
    }

    /// The scroll column, kept off the modifier chain so the type checker can finish it.
    private var column: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let scene = controller.scene {
                if scene.objects.isEmpty && !scene.hasModel3D { emptyState }
                else {
                    if scene.hasModel3D || hasWorldSpace(scene) {
                        Picker("View", selection: $showing3D) {
                            Text("Diagram").tag(false); Text("3D illustration").tag(true)
                        }.pickerStyle(.segmented)
                    }
                    DisplaySynchronizedView(paused: !controller.wantsDisplayClock) { tick in
                        Group {
                            if showing3D {
                                ExplanationSceneView(scene: scene, selection: $controller.selection,
                                    isActive: visible, isInteractive: controller.canInteract && !controller.isBusy && !controller.isReplaying, onEdit: controller.edit)
                            } else {
                                ExplanationCanvas(scene: scene, selection: $controller.selection,
                                    captureContext: controller.screenContext.snapshot?.frozenCanvasContext,
                                    isInteractive: controller.canInteract && !controller.isBusy && !controller.isReplaying,
                                    snapshotImage: snapshotImage,
                                    onEdit: controller.edit)
                            }
                        }
                        .onChange(of: tick.date) { controller.sampleAudioClock() }
                    }
                }
            } else if controller.phase == .loading { ProgressView("Opening explanation…") }
            if !controller.caption.isEmpty {
                Text(controller.caption).font(.system(size: 14, weight: .medium))
                    .lineSpacing(4).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).background(TopBarStyle.tile, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Narration: \(controller.caption)")
            }
            if controller.isBusy || controller.canReplay || controller.isReplaying { playbackControls.disabled(!controller.canInteract) }
            if let problem = controller.problem { notice(problem, symbol: "exclamationmark.triangle") }
            if !controller.canInteract, controller.phase != .loading, !controller.isClosing {
                notice("This conversation is not ready. Any earlier scene shown here is retained for recovery; sending is disabled.", symbol: "lock")
                HStack(spacing: 8) {
                    GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the explanation retry button says") { RetryButtonVoice.speakRetry() }
                    Button("Retry opening this conversation") { Task { await controller.open(conversationID: conversationID) } }.buttonStyle(.borderless)
                }
            }
            if let problem = controller.saveProblem {
                notice(problem, symbol: "externaldrive.badge.exclamationmark")
                HStack(spacing: 8) {
                    GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the explanation retry button says") { RetryButtonVoice.speakRetry() }
                    Button("Retry save") {
                        Task { await controller.flushPendingSaves(); await controller.open(conversationID: conversationID) }
                    }.buttonStyle(.borderless)
                }
            }
            if controller.screenContext.snapshot != nil {
                if let image = snapshotImage {
                    Image(nsImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("Selected display snapshot")
                }
                Text("Frozen snapshot. Desktop annotations expire after five seconds and disappear when context changes.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Some page changes cannot be detected. Marks refer to the snapshot, not verified live content.")
                    .font(.caption2).foregroundStyle(.secondary)
                Toggle("Include this snapshot in my next request", isOn: $controller.includeSnapshot)
                    .font(.caption)
                Text("When included, these pixels are sent to your configured model. Image support depends on that endpoint.")
                    .font(.caption2).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the scene send button says") { SceneButtonVoice.speakScene() }
                    Button("Remove snapshot") { controller.clearSnapshot() }.buttonStyle(.borderless)
                }
            }
            if settingsOpen { inputSettings }
            if let history = controller.history, !history.messages.isEmpty {
                DisclosureGroup("Conversation") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(history.messages) { message in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(message.role == .user ? "You" : "Zeus").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                Text(message.text).font(.callout).textSelection(.enabled)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }.font(.caption)
            }
        }.padding(14)
    }

    private func watchVoice<Content: View>(_ content: Content) -> some View {
        content
            .onAppear { noteAppear() }
            .onDisappear { noteDisappear() }
            .onChange(of: controller.microphone.state) { noteVoice() }
            .onChange(of: sceneObjectsAreEmpty) { LoopButtonVoice.sync(controller) }
            .onChange(of: sceneHasModel) { LoopButtonVoice.sync(controller) }
            .onChange(of: settingsOpen) { syncShot() }
            .onChange(of: measuresOpen) { syncShot() }
            .onChange(of: selectedDisplay) { syncShot() }
    }

    private func watchCapture<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: controller.canInteract) { syncShot(); publishTalk() }
            .onChange(of: controller.screenContext.isCapturing) { syncShot() }
            .onChange(of: diagnosticsArePresent) { syncShot() }
            .onChange(of: controller.canUndo) { UndoButtonVoice.sync(controller) }
            .onChange(of: controller.canRedo) { UndoButtonVoice.sync(controller) }
            .onChange(of: controller.draft) { SceneButtonVoice.sync(controller) }
            .onChange(of: historyIsPresent) { SceneButtonVoice.sync(controller) }
    }

    private func watchDrawing<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: reduceMotion) { controller.reduceMotion = reduceMotion; updateClock() }
            .onChange(of: sceneModelTurnedOn) { _, has in if has { showing3D = true } }
            .onChange(of: controller.wantsDisplayClock) { updateClock() }
            .onChange(of: snapshotCaptureID) { cacheSnapshot(); SceneButtonVoice.sync(controller) }
            .onChange(of: sceneHasWorldSpace) { _, hasWorld in showing3D = hasWorld }
    }

    private var sceneObjectsAreEmpty: Bool? { controller.scene?.objects.isEmpty }
    private var sceneHasModel: Bool? { controller.scene?.hasModel3D }
    private var diagnosticsArePresent: Bool { diagnosticsJSON != nil }
    private var historyIsPresent: Bool { controller.history != nil }
    private var sceneModelTurnedOn: Bool { controller.scene?.hasModel3D == true }
    private var snapshotCaptureID: UUID? { controller.screenContext.snapshot?.geometry.captureID }
    private var sceneHasWorldSpace: Bool {
        guard let scene = controller.scene else { return false }
        return hasWorldSpace(scene)
    }

    private func hasWorldSpace(_ scene: ExplanationScene) -> Bool {
        scene.objects.values.contains { $0.space == .world }
    }

    private func noteAppear() {
        visible = true
        controller.reduceMotion = reduceMotion
        updateClock()
        cacheSnapshot()
        UndoButtonVoice.sync(controller)
        SceneButtonVoice.sync(controller)
        syncShot()
        LoopButtonVoice.sync(controller)
        publishTalk()
    }

    private func noteDisappear() {
        visible = false
        controller.displayClockActive(false)
        controller.stop()
        UndoButtonVoice.closePane()
        SceneButtonVoice.close()
        ShotButtonVoice.close()
        LoopButtonVoice.close()
        TalkButtonVoice.close()
        OrbitButtonVoice.close()
    }

    private func noteVoice() {
        LoopButtonVoice.sync(controller)
        publishTalk()
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.on.circle").foregroundStyle(Theme.bolt)
            VStack(alignment: .leading, spacing: 2) {
                Text("Explain it visually").font(TopBarStyle.label(14, .semibold))
                Text(status).font(TopBarStyle.label(10)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the explanation playback button says") { BeatButtonVoice.speakBeat() }
            GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the explanation retry button says") { RetryButtonVoice.speakRetry() }
            GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the undo button says") { UndoButtonVoice.speakUndo() }
            GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the capture display button says") { ShotButtonVoice.speakShot() }
            GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the explanation prompt button says") { LoopButtonVoice.speakLoop() }
            Button {
                if !settingsOpen { installedVoices = ExplanationSystemVoices.installed() }
                settingsOpen.toggle()
            } label: { Image(systemName: "slider.horizontal.3") }
                .buttonStyle(.borderless).accessibilityLabel("Explanation options")
        }.padding(.horizontal, 14).padding(.vertical, 12)
    }
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Make an idea visible.").font(.system(size: 24, weight: .semibold, design: .rounded))
            Text("Ask Zeus to explain a process, compare two ideas, or build a simple 3D illustration. Then refine it by speaking or typing.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the explanation prompt button says") { LoopButtonVoice.speakLoop() }
                Button("Explain a feedback loop") { controller.draft = "Explain a feedback loop with a simple diagram." }
                Button("Show an orbit in 3D") { controller.draft = "Explain an orbit using a simple illustrative 3D scene." }
            }.buttonStyle(.borderless).font(.caption)
            Text("Connect your model in Settings → Connections → Any LLM. Your microphone stays off until you press Speak.")
                .font(.caption2).foregroundStyle(.secondary)
        }.padding(.vertical, 20).frame(maxWidth: .infinity, alignment: .leading)
    }
    private var playbackControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the explanation playback button says") { BeatButtonVoice.speakBeat() }
                if controller.muted {
                    Button("Next caption", systemImage: "forward.end.fill", action: controller.advanceCaption)
                        .disabled(controller.phase != .captions)
                } else if controller.isBusy {
                    Button(controller.phase == .paused ? "Resume" : "Pause",
                           systemImage: controller.phase == .paused ? "play.fill" : "pause.fill", action: controller.pauseOrResume)
                        .disabled(controller.phase != .paused && controller.phase != .speaking)
                }
                if controller.isReplaying { Button("Return to scene", action: controller.stop) }
                else if controller.isBusy { Button("Stop", systemImage: "stop.fill", action: controller.stop).keyboardShortcut(.escape, modifiers: []) }
                else { Button("Replay completed beats", systemImage: "arrow.counterclockwise", action: controller.replay).disabled(!controller.canReplay) }
                Spacer(minLength: 0)
                Picker("Speed", selection: Binding(get: { controller.rate }, set: { controller.changeRate($0) })) {
                    Text("0.75×").tag(0.75); Text("1×").tag(1.0); Text("1.25×").tag(1.25); Text("1.5×").tag(1.5)
                }.labelsHidden().frame(width: 75)
            }.buttonStyle(.borderless).font(.caption)
            if controller.currentDuration > 0, !controller.muted {
                Slider(value: Binding(get: { min(controller.position, max(0, controller.currentDuration - 0.01)) },
                                      set: { controller.seek($0) }), in: 0...max(0.01, controller.currentDuration - 0.01))
                    .accessibilityLabel("Preview current narration beat")
            }
        }
    }
    private var composer: some View {
        VStack(spacing: 8) {
            if controller.microphone.state != .idle {
                HStack {
                    GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the explanation prompt button says") { LoopButtonVoice.speakLoop() }
                    Image(systemName: "mic.fill").foregroundStyle(Theme.bolt)
                    Text(controller.microphone.partial.isEmpty ? status : controller.microphone.partial).font(.caption).lineLimit(3)
                    Spacer()
                    Button("Cancel", action: controller.stop).buttonStyle(.borderless)
                }.accessibilityElement(children: .combine)
            }
            TextField("Ask, or refine the current scene…", text: $controller.draft, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(1...4).font(.system(size: 13))
                .onSubmit(submit).accessibilityIdentifier("explanation.prompt")
            Text(modelDestination).font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                ExplanationTalkButton(attemptID: controller.microphone.state == .transcribing ? nil : controller.inputAttemptID,
                    isListening: controller.microphone.state == .listening,
                    isEnabled: controller.history != nil && controller.microphone.state != .transcribing,
                    begin: controller.beginListening, finish: controller.finishListening, cancel: controller.cancelListening)
                    .frame(width: 112, height: 28)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the explanation talk button says") { TalkButtonVoice.speakTalk() }
                Button("Speak") {
                    if controller.microphone.state == .listening { controller.finishListening() }
                    else { controller.beginListening() }
                }.keyboardShortcut(shortcut == "Command-Shift-V" ? "v" : " ", modifiers: [.command, .shift])
                    .accessibilityLabel("Start or finish spoken request").buttonStyle(.borderless)
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the undo button says") { UndoButtonVoice.speakUndo() }
                Button { controller.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!controller.canUndo).accessibilityLabel("Undo scene change")
                Button { controller.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!controller.canRedo).accessibilityLabel("Redo scene change")
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the scene send button says") { SceneButtonVoice.speakScene() }
                Button(action: submit) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 23)).foregroundStyle(Theme.bolt) }
                    .disabled(controller.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || controller.history == nil)
                    .accessibilityLabel("Send visual explanation request").accessibilityIdentifier("explanation.send")
            }.buttonStyle(.borderless)
        }.padding(12).background(TopBarStyle.tile)
    }
    private var inputSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say how visual explanation is set") { ExplainSetupVoice.speakSetup() }
            }
            Text(modelDestination).font(.caption.weight(.medium))
            Toggle("Local-only model requests", isOn: Binding(get: { localOnly == "true" }, set: { controller.stop(); localOnly = $0 ? "true" : "false" }))
            Text("Local-only mode refuses remote endpoints. It never substitutes another provider.")
                .font(.caption2).foregroundStyle(.secondary)
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say how narration is set") { ExplainHearVoice.speakHear() }
            }
            Toggle("Caption mode", isOn: Binding(get: { controller.muted }, set: { controller.setMuted($0) }))
            Text("Caption mode never synthesizes audio. Advance each beat yourself.").font(.caption2).foregroundStyle(.secondary)
            Picker("Narration voice", selection: Binding(get: { voiceIdentifier }, set: {
                controller.stop()
                voiceIdentifier = $0
            })) {
                Text("System default").tag("")
                ForEach(installedVoices) { voice in
                    Text("\(voice.name) · \(voice.language)").tag(voice.id)
                }
                if !voiceIdentifier.isEmpty, !installedVoices.contains(where: { $0.id == voiceIdentifier }) {
                    Text("Unavailable voice").tag(voiceIdentifier)
                }
            }.accessibilityIdentifier("explanation.voice")
            if !voiceIdentifier.isEmpty, !installedVoices.contains(where: { $0.id == voiceIdentifier }) {
                Text("This voice is no longer installed. Choose another installed voice or System default.")
                    .foregroundStyle(.secondary)
            }
            Text("Installed voices only. Changing voice stops this explanation and applies to the next narration.")
                .font(.caption2).foregroundStyle(.secondary)
            Picker("Microphone", selection: Binding(get: { controller.deviceUID ?? "" }, set: {
                controller.stop(); controller.deviceUID = $0.isEmpty ? nil : $0
            })) {
                Text("System default").tag("")
                ForEach(MicrophoneListModel.shared.devices, id: \.uid) { device in Text(device.name).tag(device.uid) }
            }
            Toggle("Use already-loaded WhisperKit", isOn: Binding(get: { controller.useInstalledWhisper }, set: {
                controller.stop(); controller.useInstalledWhisper = $0
            }))
            Text("Requires a verified model already loaded by Zeus. Otherwise use Apple on-device recognition; no model downloads start here.")
                .font(.caption2).foregroundStyle(.secondary)
            Picker("In-app shortcut", selection: $shortcut) {
                Text("⌘⇧Space").tag("Command-Shift-Space"); Text("⌘⇧V").tag("Command-Shift-V")
            }
            Picker("Display for snapshot", selection: $selectedDisplay) {
                Text("Choose display").tag(UInt32(0))
                ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { _, screen in
                    Text(screen.localizedName).tag((screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0)
                }
            }
            HStack(spacing: 8) {
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the capture display button says") { ShotButtonVoice.speakShot() }
                Button("Capture selected display") { controller.captureDisplay(selectedDisplay) }
                    .disabled(!controller.canInteract || selectedDisplay == 0 || controller.screenContext.isCapturing)
            }
            Text("macOS Screen Recording permission must already be granted by you. This captures one display once.")
                .font(.caption2).foregroundStyle(.secondary)
            DisclosureGroup("Performance diagnostics", isExpanded: $measuresOpen) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Timing and counts only, kept in memory. No speech, prompts, images, credentials or conversation identifiers.")
                    Text("Audio timing starts at the player callback. Visual timing measures submitted scene state, not display presentation. Cue lateness uses media time; process CPU and physical memory footprint include all of Zeus. Cancellation measures synchronous cleanup only.")
                        .foregroundStyle(.secondary)
                    Text("Failure counts cover model-provider, narration and response-validation failures after sending. Microphone, renderer and storage failures are not included in these counts.")
                        .foregroundStyle(.secondary)
                    HStack {
                        GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the capture display button says") { ShotButtonVoice.speakShot() }
                        Button("Refresh measurements", action: refreshDiagnostics)
                        Button("Copy measurements") {
                            guard let diagnosticsJSON else { return }
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(diagnosticsJSON, forType: .string)
                        }.disabled(diagnosticsJSON == nil)
                    }.buttonStyle(.borderless)
                    if let diagnosticsJSON {
                        Text(diagnosticsJSON).font(.system(size: 10, design: .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(.top, 6)
            }
        }.font(.caption).padding(12).background(TopBarStyle.tile, in: RoundedRectangle(cornerRadius: 12))
    }
    private func syncShot() {
        ShotButtonVoice.sync(
            options: settingsOpen,
            measures: measuresOpen,
            shotReady: controller.canInteract && selectedDisplay != 0 && !controller.screenContext.isCapturing,
            copyReady: diagnosticsJSON != nil)
    }

    /// Speak and Hold to talk as the composer draws them. Reading this does not start listening.
    private func publishTalk() {
        guard visible else { TalkButtonVoice.close(); return }
        let listening = controller.microphone.state == .listening
        let pressable = controller.canInteract && controller.microphone.state != .transcribing
        let talk = listening ? "Stop" : (pressable ? "Hold" : "Soft")
        TalkButtonVoice.sync(speak: controller.canInteract ? "Ready" : "Dim", talk: talk)
    }

    private func refreshDiagnostics() {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        diagnosticsJSON = (try? encoder.encode(controller.diagnosticsReport()))
            .map { String(decoding: $0, as: UTF8.self) }
    }
    private func notice(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("explanation.notice")
    }
    private var status: String {
        switch controller.microphone.state {
        case .requestingPermission: return "Waiting for your macOS permission"
        case .listening: return "Listening · release to send"
        case .transcribing: return "Transcribing on this Mac"
        case .idle: break
        }
        if controller.isReplaying { return "Playback preview · your saved scene is preserved" }
        return switch controller.phase {
        case .idle: "Ready · microphone off"
        case .loading: "Opening local history"
        case .thinking: "Building an explanation"
        case .preparingSpeech: "Preparing on-device narration"
        case .speaking: "Speaking · visual cues follow playback"
        case .paused: "Paused"
        case .captions: "Captions · advance when ready"
        case .completed: "Complete"
        }
    }
    private var modelDestination: String {
        guard let host = AIConnections.shared.anyLLM.chatURL?.host else { return "Model endpoint is not configured" }
        return AnyLLMEndpointPolicy.isLoopback(host) ? "Model requests stay on this Mac: \(host)" : "Model requests are sent to \(host)"
    }
    private func updateClock() { controller.displayClockActive(visible && controller.wantsDisplayClock) }
    private func cacheSnapshot() { snapshotImage = controller.screenContext.snapshot.flatMap { NSImage(data: $0.jpegData) } }
}

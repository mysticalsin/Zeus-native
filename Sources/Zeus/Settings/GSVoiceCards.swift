import SwiftUI
import ZeusCore

/// The voice style rows speak replies, personality, the orb, and the effect. They do not change the voice.
enum VoiceStyleVoice {
    @MainActor static var speakStyle: () -> Void = {}
}

/// The cloud voice keys speak whether ElevenLabs, OpenAI, and Gemini are saved. The keys stay unspoken.
enum VoiceKeyVoice {
    @MainActor static var speakKeys: () -> Void = {}
}

/// Voice tuning speaks quality, effect strength, and Kokoro pace. It does not play a voice.
enum VoiceTuneVoice {
    @MainActor static var speakTune: () -> Void = {}
}

/// Kokoro speaks whether the model is on this Mac and which of the nine voices is chosen. It does not download or play.
enum KokoroSetupVoice {
    @MainActor static var speakKokoro: () -> Void = {}
}

/// Set up Kokoro, and the voice menu that replaces it. Nothing is downloaded.
enum KokoroButtonVoice {
    @MainActor static var speakButton: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var row = "Away"
    @MainActor static var menu = "Away"

    @MainActor static func sync(row: String, menu: String) {
        onPage = true
        self.row = row
        self.menu = menu
    }

    @MainActor static func close() {
        onPage = false
        row = "Away"
        menu = "Away"
    }
}

/// The named OpenAI and Gemini voices. A missing key stays none. Nothing is played or saved.
enum CloudVoiceVoice {
    @MainActor static var speakCloud: () -> Void = {}
}

/// The voice design buttons speak Create, Design, or Again, and whether Play or Stop is on a preview.
/// Nothing is designed or played.
enum VoiceDesignVoice {
    @MainActor static var speakDesign: () -> Void = {}
}

/// The test voice and answer voice buttons speak Test voice or Speaking, and Preview or Playing.
/// Nothing is played.
enum VoiceTryVoice {
    @MainActor static var speakTry: () -> Void = {}
}

/// The OpenAI and Gemini key buttons speak Save key or Clear. Nothing is saved or cleared.
enum CloudKeyVoice {
    @MainActor static var speakKeys: () -> Void = {}
}

/// The ElevenLabs key buttons speak Save key, and Get a key or Remove.
/// Nothing is saved, removed, or opened.
enum LabsButtonVoice {
    @MainActor static var speakLabs: () -> Void = {}
}

/// The Mac voice buttons speak Open Spoken Content and Dismiss, or that the note is hidden.
/// Nothing is opened or dismissed.
enum HintButtonVoice {
    @MainActor static var speakHint: () -> Void = {}
}

/// The voice catalog buttons speak Load voices, and Preview, Loading, or Stop.
/// Nothing is loaded or played.
enum CatalogButtonVoice {
    @MainActor static var speakCatalog: () -> Void = {}
}

/// Use speaks whether a designed preview can be kept, and whether Play or Stop is beside it.
/// Nothing is used or played.
enum UseButtonVoice {
    @MainActor static var speakUse: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var use = "Hidden"
    @MainActor static var hear = "Hidden"

    @MainActor static func sync(use: String, hear: String) {
        onPage = true
        self.use = use
        self.hear = hear
    }

    @MainActor static func close() {
        onPage = false
        use = "Hidden"
        hear = "Hidden"
    }
}

/// Settings > Voice: one voice section (QA19 simplicity), with takeover TTS provider chain inline.
struct ZeusVoiceCards: View {
    let navigation: GSNavigation
    private var voice: VoiceSettings { VoiceSettings.shared }
    private var settings: DictationSettings { DictationSettings.shared }
    private var designer: VoiceDesignModel { VoiceDesignModel.shared }
    private var testModel: VoiceTestModel { VoiceTestModel.shared }
    private var preview: VoicePreviewModel { VoicePreviewModel.shared }
    private var geminiStudio: GeminiVoiceStudio { GeminiVoiceStudio.shared }
    private var openAILive: OpenAILiveController { OpenAILiveController.shared }
    private var geminiLive: GeminiLiveController { GeminiLiveController.shared }
    static let automaticTitle = VoiceChoiceAsk.automatic
    /// Re-read every 30 seconds and on appear, so the OpenAI note and picker flip at the shutdown instant with the window open.
    @State private var now = Date()
    @State private var geminiStudioExpanded = false
    @State private var hasGeminiDotEnv = false
    private var openAINote: String? { OpenAISpeechRetirement.settingsNote(model: voice.openAIModel, baseURL: voice.openAIBaseURL, at: now) }

    var body: some View {
        GSCard {
            GSRow(symbol: "key", title: "ElevenLabs key", text: voice.elevenKeySaved ? "Saved in Keychain." : "Stored only in your Keychain.") {
                HStack(spacing: 10) {
                    SecureField(voice.elevenKeySaved ? "Saved" : "Paste a key", text: Binding(get: { voice.elevenKeyDraft }, set: { voice.elevenKeyDraft = $0 }))
                        .textFieldStyle(.plain)
                        .snapshotSafeText(voice.elevenKeyDraft, placeholder: voice.elevenKeySaved ? "Saved" : "Paste a key", secure: true)
                        .font(OB.font(13.5)).foregroundStyle(GS.text)
                        .padding(.horizontal, 10).frame(width: 200, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                        .accessibilityLabel("ElevenLabs key")
                        .onSubmit { voice.saveElevenKey() }
                    Button("Save key") { voice.saveElevenKey() }.buttonStyle(GSButtonStyle()).disabled(voice.elevenKeyDraft.isEmpty)
                    if !voice.elevenKeySaved {
                        Button("Get a key") { NSWorkspace.shared.open(URL(string: "https://elevenlabs.io")!) }.buttonStyle(GSButtonStyle())
                    }
                    if voice.elevenKeySaved { Button("Remove") { voice.removeElevenKey() }.buttonStyle(GSButtonStyle()) }
                }
            }
            if let line = voice.keyCheckMessage {
                GSInfo(text: line)
            }
            GSDivider()
            GSRow(symbol: "waveform", title: UltronVoicePlan.presetTitle, text: "The voice Zeus answers with unless you pick another below.")
            GSDivider()
            GSToggleRow(symbol: "speaker.wave.2.fill", title: "Speak replies", text: "Zeus reads its answers aloud instead of only showing them.", isOn: SettingsStore.shared.boolBinding("voice.speakReplies"))
            GSDivider()
            GSRow(symbol: "theatermasks", title: "Personality") {
                HStack(spacing: 8) {
                    GSPopup(selection: Binding(get: { voice.personality.title }, set: { title in
                        if let choice = ZeusPersonality.allCases.first(where: { $0.title == title }) { voice.personality = choice }
                    }), options: ZeusPersonality.allCases.map(\.title), label: "Personality")
                }
            }
            GSDivider()
            GSRow(symbol: "circle.dashed", title: "Voice orb style") {
                GSPopup(selection: Binding(get: { VoiceOrbStyleStore.shared.style.title }, set: { title in
                    if let choice = VoiceOrbStyle.allCases.first(where: { $0.title == title }) { VoiceOrbStyleStore.shared.style = choice }
                }), options: VoiceOrbStyle.allCases.map(\.title), label: "Voice orb style")
            }
            GSDivider()
            GSToggleRow(symbol: "waveform.badge.plus", title: "Ultron effect", text: "Adds a layered, robotic edge to the spoken voice.",
                        isOn: Binding(get: { UltronVoiceEffect.enabled }, set: { UltronVoiceEffect.enabled = $0 }))
            GSDivider()
            GSRow(symbol: "slider.horizontal.3", title: "Effect intensity", text: String(format: "%.0f%%", UltronVoiceEffect.intensity * 100)) {
                Slider(value: Binding(get: { Double(UltronVoiceEffect.intensity) }, set: { UltronVoiceEffect.intensity = Float($0) }),
                       in: 0...1, step: 0.05)
                    .frame(width: 160)
                    .accessibilityLabel("Effect intensity")
                    .accessibilityValue(String(format: "%.0f percent", UltronVoiceEffect.intensity * 100))
            }
            GSDivider()
            VoiceProvidersCard(embedded: true)
            GSDivider()
            GSRow(symbol: "waveform.path", title: "Speaks with") {
                HStack(spacing: 8) {
                    GSPopup(selection: Binding(get: { voice.engineAuto ? Self.automaticTitle : voice.ttsProvider.title }, set: { title in
                        if title == Self.automaticTitle { voice.engineAuto = true }
                        else if let p = VoiceTTSProvider.allCases.first(where: { $0.title == title }) { voice.ttsProvider = p }
                    }), options: [Self.automaticTitle] + VoiceTTSProvider.allCases.map(\.title), label: "Speaks with")
                }
            }
            if let line = OpenAISpeechRetirement.endedChoiceLine(choice: voice.engineChoice, retired: voice.openAIRetired(now: now),
                                                                 effective: voice.routeDecisions().first?.engine.label ?? UltronEngine.system.label) {
                GSInfo(text: line)
            }
            GSDivider()
            GSRow(symbol: "sparkles", title: "Voice quality", text: voice.elevenQuality.detail) {
                GSPopup(selection: Binding(get: { voice.elevenQuality.title }, set: { title in
                    if let choice = ElevenLabsQuality.allCases.first(where: { $0.title == title }) { voice.elevenQuality = choice }
                }), options: ElevenLabsQuality.allCases.map(\.title), label: "Voice quality")
            }
            if !voice.macVoiceHintDismissed, Self.macVoiceHintNeeded {
                GSDivider()
                GSRow(symbol: "person.badge.plus", title: "A better Mac voice",
                      text: "Only the basic Mac voices are installed. Without a cloud key Zeus sounds best with an Enhanced or Premium voice. Nothing is downloaded until you choose one.") {
                    HStack(spacing: 10) {
                        Button("Open Spoken Content") { Self.openSpokenContent(); voice.macVoiceHintDismissed = true }
                            .buttonStyle(GSButtonStyle(prominent: true))
                        Button("Dismiss") { voice.macVoiceHintDismissed = true }.buttonStyle(GSButtonStyle())
                    }
                }
            }
            GSDivider()
            GSRow(symbol: "waveform.badge.mic", title: "Test voice", text: "Speaks a short line in English and in French and times the first sound.") {
                HStack(spacing: 8) {
                    Button(testModel.running ? "Speaking" : "Test voice") { testModel.run(speaker: Self.previewSpeaker) }
                        .buttonStyle(GSButtonStyle(prominent: true)).disabled(testModel.running)
                }
            }
            ForEach(testModel.rows) { row in
                GSInfo(text: row.summary)
            }
            GSDivider()
            GSRow(symbol: "waveform.badge.mic", title: "Answer voice") {
                HStack(spacing: 8) {
                    Button(voice.testing ? "Playing" : "Preview") { voice.test(with: Self.previewSpeaker) }
                        .buttonStyle(GSButtonStyle(prominent: true)).disabled(voice.testing)
                }
            }
            if let line = voice.previewMessage {
                GSDivider()
                GSInfo(text: line)
            }
            if let line = voice.lastProviderFallbackMessage {
                GSDivider()
                GSInfo(text: line)
            } else if isElevenLabsPaused {
                GSDivider()
                GSInfo(text: "ElevenLabs is paused for a few minutes. Using the next voice.")
            }
            if let line = voice.keyMessage {
                GSDivider()
                GSInfo(text: line)
            }
            GSDivider()
            GSRow(symbol: "key", title: "OpenAI TTS key", text: openAINote ?? (voice.openAIKeySaved ? "Saved in Keychain." : "Backup voice. Create a key at platform.openai.com, then paste it here. Stored only in your Keychain.")) {
                HStack(spacing: 10) {
                    SecureField(voice.openAIKeySaved ? "Saved" : "Paste a key", text: Binding(get: { voice.openAIKeyDraft }, set: { voice.openAIKeyDraft = $0 }))
                        .textFieldStyle(.plain)
                        .snapshotSafeText(voice.openAIKeyDraft, placeholder: voice.openAIKeySaved ? "Saved" : "Paste a key", secure: true)
                        .font(OB.font(13.5)).foregroundStyle(GS.text)
                        .padding(.horizontal, 10).frame(width: 200, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                        .accessibilityLabel("OpenAI TTS key")
                        .onSubmit { voice.saveOpenAIKey() }
                    Button("Save key") { voice.saveOpenAIKey() }.buttonStyle(GSButtonStyle()).disabled(voice.openAIKeyDraft.isEmpty)
                    if voice.openAIKeySaved { Button("Clear") { voice.removeOpenAIKey() }.buttonStyle(GSButtonStyle()) }
                }
            }
            if voice.openAIKeySaved {
                GSDivider()
                GSRow(symbol: "person.wave.2", title: "OpenAI voice",
                      text: openAINote
                          ?? "Used when OpenAI speaks. Marin and Cedar need the gpt-4o-mini-tts model.") {
                    if voice.openAIRetired(now: now) {
                        Text(OpenAISpeechRetirement.endedNote).font(OB.font(13.5)).foregroundStyle(GS.text.opacity(0.5))
                            .accessibilityLabel("OpenAI voice, ended")
                    } else {
                        voicePicker(provider: .openAICompatible, voices: OpenAIVoiceCatalog.voices(forModel: voice.openAIModel, baseURL: voice.openAIBaseURL, at: now),
                                    selected: voice.openAIVoice, label: "OpenAI voice") { voice.openAIVoice = $0 }
                    }
                }
            }
            GSDivider()
            GSRow(symbol: "key", title: "Gemini Audio key", text: voice.geminiKeySaved ? "Saved in Keychain." : "Stored only in your Keychain.") {
                HStack(spacing: 10) {
                    SecureField(voice.geminiKeySaved ? "Saved" : "Paste a key", text: Binding(get: { voice.geminiKeyDraft }, set: { voice.geminiKeyDraft = $0 }))
                        .textFieldStyle(.plain)
                        .snapshotSafeText(voice.geminiKeyDraft, placeholder: voice.geminiKeySaved ? "Saved" : "Paste a key", secure: true)
                        .font(OB.font(13.5)).foregroundStyle(GS.text)
                        .padding(.horizontal, 10).frame(width: 200, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                        .accessibilityLabel("Gemini Audio key")
                        .onSubmit { voice.saveGeminiKey() }
                    Button("Save key") { voice.saveGeminiKey() }.buttonStyle(GSButtonStyle()).disabled(voice.geminiKeyDraft.isEmpty)
                    if !voice.geminiKeySaved && hasGeminiDotEnv {
                        Button("Use ~/.gemini/.env") { _ = GeminiTTSVoice.importKeyFromGeminiDotEnv() }
                            .buttonStyle(GSButtonStyle())
                    }
                    if voice.geminiKeySaved { Button("Clear") { voice.removeGeminiKey() }.buttonStyle(GSButtonStyle()) }
                }
            }
            if voice.geminiKeySaved {
                geminiAudioRows
            }
            GSDivider()
            GSRow(symbol: "key", title: "Google Cloud TTS key", text: voice.googleCloudKeySaved ? "Saved in Keychain." : "Stored only in your Keychain.") {
                HStack(spacing: 10) {
                    SecureField(voice.googleCloudKeySaved ? "Saved" : "Paste a key", text: Binding(get: { voice.googleCloudKeyDraft }, set: { voice.googleCloudKeyDraft = $0 }))
                        .textFieldStyle(.plain)
                        .snapshotSafeText(voice.googleCloudKeyDraft, placeholder: voice.googleCloudKeySaved ? "Saved" : "Paste a key", secure: true)
                        .font(OB.font(13.5)).foregroundStyle(GS.text)
                        .padding(.horizontal, 10).frame(width: 200, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                        .accessibilityLabel("Google Cloud TTS key")
                        .onSubmit { voice.saveGoogleCloudKey() }
                    Button("Save key") { voice.saveGoogleCloudKey() }.buttonStyle(GSButtonStyle()).disabled(voice.googleCloudKeyDraft.isEmpty)
                    if voice.googleCloudKeySaved { Button("Clear") { voice.removeGoogleCloudKey() }.buttonStyle(GSButtonStyle()) }
                }
            }
            if voice.googleCloudKeySaved {
                GSDivider()
                GSRow(symbol: "person.wave.2", title: "Google Cloud voice") {
                    let options = voice.googleCloudVoiceOptions
                    HStack(spacing: 8) {
                        GSPopup(
                            selection: Binding(
                                get: { options.first { $0.id == voice.googleCloudVoice }?.name ?? voice.googleCloudVoice },
                                set: { name in
                                    if let item = options.first(where: { $0.name == name }) {
                                        voice.googleCloudVoice = item.id
                                    }
                                }
                            ),
                            options: options.map(\.name),
                            label: "Google Cloud voice"
                        )
                        Button(preview.isActive(.googleCloud, voice.googleCloudVoice) ? (preview.loading ? "Loading" : "Stop") : "Preview") {
                            preview.toggle(.googleCloud, voice: voice.googleCloudVoice)
                        }
                        .buttonStyle(GSButtonStyle())
                        .accessibilityLabel("Google Cloud voice preview")
                        if voice.loadingGoogleCloudLibrary {
                            ProgressView().controlSize(.small)
                        } else {
                            Button("Load voices") { Task { await voice.loadGoogleCloudLibrary() } }
                                .buttonStyle(GSButtonStyle())
                        }
                    }
                }
                if let line = voice.googleCloudLibraryMessage {
                    GSInfo(text: line)
                }
            }
            if let line = preview.message {
                GSInfo(text: line)
            }
            if voice.elevenKeySaved || ElevenLabsVoice.hasWorkerRoute {
                GSDivider()
                GSRow(symbol: "person.badge.key", title: "ElevenLabs voice ID") {
                    HStack(spacing: 8) {
                        TextField("Paste Ultron or custom voice ID", text: Binding(get: { voice.elevenVoiceDraft }, set: { voice.elevenVoiceDraft = $0 }))
                            .textFieldStyle(.plain)
                            .snapshotSafeText(voice.elevenVoiceDraft, placeholder: "Paste Ultron or custom voice ID")
                            .font(OB.font(13.5)).foregroundStyle(GS.text)
                            .padding(.horizontal, 10).frame(width: 210, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                            .accessibilityIdentifier("settings.voice.elevenLabsVoiceID")
                            .accessibilityLabel("ElevenLabs voice ID")
                            .onSubmit { voice.saveElevenVoiceDraft() }
                        Button("Save") { voice.saveElevenVoiceDraft() }
                            .buttonStyle(GSButtonStyle())
                            .disabled(voice.elevenVoiceDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if voice.hasDesignedVoice {
                            Button("Reset") { voice.resetElevenVoiceToDefault() }
                                .buttonStyle(GSButtonStyle())
                        }
                    }
                }
                GSDivider()
                GSRow(symbol: "person.wave.2", title: "ElevenLabs voice") {
                    let options = voice.elevenVoiceOptions
                    HStack(spacing: 8) {
                        GSPopup(
                            selection: Binding(
                                get: { options.first { $0.id == voice.elevenVoiceID }?.name ?? voice.elevenVoiceID },
                                set: { name in
                                    if let item = options.first(where: { $0.name == name }) {
                                        voice.setElevenVoice(item.id)
                                    }
                                }
                            ),
                            options: options.map(\.name),
                            label: "ElevenLabs voice"
                        )
                        Button(preview.isActive(.elevenLabs, voice.elevenVoiceID) ? (preview.loading ? "Loading" : "Stop") : "Preview") {
                            preview.toggle(.elevenLabs, voice: voice.elevenVoiceID)
                        }
                        .buttonStyle(GSButtonStyle())
                        .accessibilityLabel("ElevenLabs voice preview")
                        if voice.elevenKeySaved {
                            if voice.loadingLibrary {
                                ProgressView().controlSize(.small)
                            } else {
                                Button("Load voices") { Task { await voice.loadLibrary() } }
                                    .buttonStyle(GSButtonStyle())
                            }
                        }
                    }
                }
                if let line = voice.libraryMessage {
                    GSInfo(text: line)
                }
            }
            if let line = voice.elevenLabsStatusMessage {
                GSInfo(text: line)
            }
            if kokoroShown {
                GSDivider()
                GSRow(symbol: "waveform.circle", title: "Kokoro on this Mac", text: kokoroText) {
                    if voice.settingUpKokoro { ProgressView().controlSize(.small) }
                    else if voice.kokoroReady { GSStatus(ok: true, text: "Ready") }
                    else { Button("Set up Kokoro") { voice.setUpKokoro() }.buttonStyle(GSButtonStyle(prominent: true)) }
                }
                if voice.kokoroReady {
                    GSDivider()
                    GSRow(symbol: "person.crop.circle", title: "Kokoro voice") {
                        GSPopup(selection: Binding(get: {
                            let id = voice.kokoroVoice
                            let long = VoiceSettings.kokoroVoices.first { $0.id == id }?.name ?? id
                            return KokoroVoiceLabels.pickerTitle(voiceID: id, longName: long)
                        }, set: { title in
                            if let item = VoiceSettings.kokoroVoices.first(where: {
                                KokoroVoiceLabels.pickerTitle(voiceID: $0.id, longName: $0.name) == title
                            }) { voice.kokoroVoice = item.id }
                        }), options: VoiceSettings.kokoroVoices.map { KokoroVoiceLabels.pickerTitle(voiceID: $0.id, longName: $0.name) },
                                label: "Kokoro voice")
                    }
                    GSDivider()
                    GSRow(symbol: "speedometer", title: "Pace", text: String(format: "%.2fx", voice.kokoroSpeed)) {
                        Slider(value: Binding(get: { voice.kokoroSpeed }, set: { voice.kokoroSpeed = $0 }), in: 0.7...1.3, step: 0.05)
                            .snapshotSafeSlider(value: voice.kokoroSpeed, in: 0.7...1.3)
                            .frame(width: 160)
                            .accessibilityLabel("Kokoro pace")
                            .accessibilityValue(String(format: "%.2f times", voice.kokoroSpeed))
                    }
                }
            }
            designRows
        }
        .onAppear {
            now = Date()
            hasGeminiDotEnv = GeminiTTSVoice.dotEnvFileExists()
            publishUseButtons()
            publishKokoroButtons()
        }
        .onDisappear {
            UseButtonVoice.close()
            KokoroButtonVoice.close()
            GeminiVoiceStudio.shared.stopAudio()
        }
        .onChange(of: useToken) { publishUseButtons() }
        .onChange(of: kokoroToken) { publishKokoroButtons() }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { now = $0 }
        openAILiveCard
        GSCard("Speech to text") {
            GSRow(symbol: "waveform.and.mic", title: "Hears you with", text: settings.engine.detail) {
                GSPopup(selection: Binding(get: { SpeechEngineBoard.shared.pickerTitle(settings.engine) },
                                           set: { title in SpeechEngineBoard.shared.choose(pickerTitle: title) }),
                        options: TranscriptionEngineKind.allCases.map { SpeechEngineBoard.shared.pickerTitle($0) }, label: "Speech to text engine")
            }
            if settings.engine == .gemini {
                GSDivider()
                GSToggleRow(symbol: "wand.and.stars", title: "Smart cleanup",
                            isOn: Binding(get: { voice.geminiSmartTranscribe }, set: { voice.geminiSmartTranscribe = $0 }))
            }
            GSDivider()
            GSLinkRow(symbol: "waveform", title: "Use for voice commands too", destination: .dictation, navigation: navigation)
            if let message = SpeechEngineBoard.shared.message { GSInfo(text: message) }
        }
        .task { await SpeechEngineBoard.shared.refresh() }
    }

    private var openAILiveCard: some View {
        GSCard("OpenAI Live") {
            GSRow(
                symbol: "bolt.horizontal.circle",
                title: "Realtime session",
                text: openAILive.state == .idle
                    ? (voice.hasOpenAILiveKey ? "Ready" : "Save an OpenAI key above to start.")
                    : openAILive.statusMessage
            ) {
                HStack(spacing: 8) {
                    GSPopup(
                        selection: Binding(
                            get: { voice.openAILiveModel.title },
                            set: { title in
                                if let pick = OpenAILiveProtocol.Model.allCases.first(where: { $0.title == title }) {
                                    voice.openAILiveModel = pick
                                }
                            }
                        ),
                        options: OpenAILiveProtocol.Model.allCases.map(\.title),
                        label: "OpenAI Live model"
                    )
                    Button(openAILive.isRunning ? "Stop Live" : "Start Live") {
                        if openAILive.isRunning {
                            openAILive.stop()
                        } else {
                            Task { @MainActor in
                                _ = await VoicePermissions.ensure(explicit: true)
                                _ = openAILive.start(
                                    model: voice.openAILiveModel,
                                    voice: voice.openAILiveVoice,
                                    outputMode: voice.openAILiveSpeakWithKokoro ? .kokoro : .nativeAudio
                                )
                            }
                        }
                    }
                    .buttonStyle(GSButtonStyle(prominent: !openAILive.isRunning))
                    .disabled(!voice.hasOpenAILiveKey && !openAILive.isRunning)
                }
            }
            if !voice.openAILiveSpeakWithKokoro {
                GSDivider()
                GSRow(symbol: "person.wave.2", title: "Live voice") {
                    let options = OpenAILiveProtocol.voices
                    GSPopup(
                        selection: Binding(
                            get: { options.first(where: { $0.id == voice.openAILiveVoice })?.title ?? "Marin" },
                            set: { title in
                                if let pick = options.first(where: { $0.title == title }) {
                                    voice.openAILiveVoice = pick.id
                                }
                            }
                        ),
                        options: options.map(\.title),
                        label: "OpenAI Live voice"
                    )
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "waveform.circle",
                title: "Speak Live replies with Kokoro",
                isOn: Binding(
                    get: { voice.openAILiveSpeakWithKokoro },
                    set: { voice.openAILiveSpeakWithKokoro = $0 }
                )
            )
        }
    }

    private var kokoroShown: Bool {
        voice.engineAuto || voice.ttsProvider == .kokoro || voice.kokoroReady || voice.settingUpKokoro
    }

    /// Use is dim while a design is working. Play or Stop needs a preview. Reading them does not use or play one.
    private var useToken: String {
        let parts = useParts()
        return "\(parts.use)|\(parts.hear)"
    }

    /// Set up Kokoro follows a chosen Kokoro that is not ready. The voice menu follows a finished setup. Reading this does not download it.
    private var kokoroToken: String {
        "\(kokoroShown)|\(voice.kokoroReady)|\(voice.settingUpKokoro)"
    }

    private func publishKokoroButtons() {
        guard kokoroShown else {
            KokoroButtonVoice.close()
            return
        }
        if voice.settingUpKokoro {
            KokoroButtonVoice.sync(row: "Wait", menu: "Hidden")
        } else if voice.kokoroReady {
            KokoroButtonVoice.sync(row: "Ready", menu: "Shown")
        } else {
            KokoroButtonVoice.sync(row: "Set", menu: "Hidden")
        }
    }

    private func useParts() -> (use: String, hear: String) {
        guard voice.elevenKeySaved, !designer.previews.isEmpty else { return ("Hidden", "Hidden") }
        let hear = designer.previews.contains { designer.playingID == $0.id } ? "Stop" : "Play"
        return (designer.busy ? "Dim" : "Ready", hear)
    }

    private func publishUseButtons() {
        let parts = useParts()
        UseButtonVoice.sync(use: parts.use, hear: parts.hear)
    }

    @ViewBuilder private var geminiAudioRows: some View {
        GSDivider()
        GSRow(symbol: "cpu", title: "Model") {
            GSPopup(
                selection: Binding(
                    get: { voice.geminiModel.title },
                    set: { title in
                        if let pick = GeminiTTSModel.allCases.first(where: { $0.title == title }) {
                            voice.geminiModel = pick
                        }
                    }
                ),
                options: GeminiTTSModel.allCases.map(\.title),
                label: "Gemini TTS model"
            )
        }
        GSDivider()
        GSRow(symbol: "person.wave.2", title: "Voice") {
            let pickerVoices: [CatalogVoice] = {
                if GeminiVoiceCatalog.voices.contains(where: { $0.id == voice.geminiVoice }) {
                    return GeminiVoiceCatalog.voices
                }
                return [CatalogVoice(voice.geminiVoice, voice.geminiVoiceLabel ?? "Custom voice")] + GeminiVoiceCatalog.voices
            }()
            voicePicker(
                provider: .gemini,
                voices: pickerVoices,
                selected: voice.geminiVoice,
                label: "Gemini voice"
            ) { chosen in
                if GeminiVoiceCatalog.voices.contains(where: { $0.id == chosen }) {
                    voice.selectGeminiVoice(id: chosen, displayName: nil)
                } else {
                    voice.selectGeminiVoice(id: chosen, displayName: voice.geminiVoiceLabel)
                }
            }
        }
        GSDivider()
        GSRow(symbol: "slider.horizontal.3", title: "Tone") {
            GSPopup(
                selection: Binding(
                    get: { voice.geminiFactors.tone.title },
                    set: { title in
                        if let pick = GeminiVoiceFactors.Tone.allCases.first(where: { $0.title == title }) {
                            voice.geminiFactors.tone = pick
                        }
                    }
                ),
                options: GeminiVoiceFactors.Tone.allCases.map(\.title),
                label: "Gemini delivery tone"
            )
        }
        GSDivider()
        GSRow(symbol: "speedometer", title: "Pace") {
            GSPopup(
                selection: Binding(
                    get: { voice.geminiFactors.pace.title },
                    set: { title in
                        if let pick = GeminiVoiceFactors.Pace.allCases.first(where: { $0.title == title }) {
                            voice.geminiFactors.pace = pick
                        }
                    }
                ),
                options: GeminiVoiceFactors.Pace.allCases.map(\.title),
                label: "Gemini delivery pace"
            )
        }
        GSDivider()
        GSRow(symbol: "globe", title: "Accent") {
            TextField("British, Australian\u{2026}", text: Binding(
                get: { voice.geminiFactors.accent },
                set: { voice.geminiFactors.accent = $0 }
            ))
            .textFieldStyle(.plain)
            .snapshotSafeText(voice.geminiFactors.accent, placeholder: "British, Australian\u{2026}")
            .font(OB.font(13.5)).foregroundStyle(GS.text)
            .padding(.horizontal, 10).frame(width: 200, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
            .accessibilityLabel("Gemini accent or dialect")
        }
        GSDivider()
        GSRow(symbol: "text.quote", title: "Direction") {
            TextField("Close mic, slight smile", text: Binding(
                get: { voice.geminiFactors.customStyle },
                set: { voice.geminiFactors.customStyle = $0 }
            ))
            .textFieldStyle(.plain)
            .snapshotSafeText(voice.geminiFactors.customStyle, placeholder: "Close mic, slight smile")
            .font(OB.font(13.5)).foregroundStyle(GS.text)
            .padding(.horizontal, 10).frame(width: 240, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
            .accessibilityLabel("Gemini delivery direction")
        }
        GSDivider()
        GSToggleRow(
            symbol: "waveform.and.magnifyingglass",
            title: "Inline vocal tags",
            isOn: Binding(
                get: { voice.geminiFactors.allowInlineVocalTags },
                set: { voice.geminiFactors.allowInlineVocalTags = $0 }
            )
        )
        GSDivider()
        GSRow(symbol: "bolt.horizontal.circle", title: "Live model", text: geminiLive.state == .idle ? "" : geminiLive.statusMessage) {
            HStack(spacing: 8) {
                GSPopup(
                    selection: Binding(
                        get: { voice.geminiLiveModel.title },
                        set: { title in
                            if let pick = GeminiLiveProtocol.Model.allCases.first(where: { $0.title == title }) {
                                voice.geminiLiveModel = pick
                            }
                        }
                    ),
                    options: GeminiLiveProtocol.Model.allCases.map(\.title),
                    label: "Gemini Live model"
                )
                Button(geminiLive.isRunning ? "Stop Live" : "Start Live") {
                    if geminiLive.isRunning {
                        geminiLive.stop()
                    } else {
                        Task { @MainActor in
                            _ = await VoicePermissions.ensure(explicit: true)
                            guard VoicePermissions.mic == .authorized else { return }
                            _ = geminiLive.start(model: voice.geminiLiveModel, voice: voice.geminiVoice)
                        }
                    }
                }
                .buttonStyle(GSButtonStyle(prominent: !geminiLive.isRunning))
                .disabled(!voice.geminiKeySaved && !geminiLive.isRunning)
            }
        }
        GSDivider()
        GSRow(symbol: "wand.and.stars", title: "Voice Studio") {
            Button(geminiStudioExpanded ? "Hide" : "Open") {
                geminiStudioExpanded.toggle()
            }
            .buttonStyle(GSButtonStyle())
        }
        if geminiStudioExpanded {
            geminiStudioRows
        }
    }

    private static let studioGenderOptions = ["Any", "Female", "Male", "Neutral"]
    private static let studioPitchOptions = ["Any", "Low", "Medium", "High"]

    @ViewBuilder private var geminiStudioRows: some View {
        GSDivider()
        GSRow(symbol: "sparkles", title: "Design voice") {
            HStack(spacing: 8) {
                TextField("Name", text: Binding(get: { geminiStudio.designName }, set: { geminiStudio.designName = $0 }))
                    .textFieldStyle(.plain)
                    .snapshotSafeText(geminiStudio.designName, placeholder: "Name")
                    .font(OB.font(13)).foregroundStyle(GS.text)
                    .padding(.horizontal, 8).frame(width: 120, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                    .accessibilityLabel("Custom Gemini voice name")
                TextField("Warm British baritone, 30s", text: Binding(get: { geminiStudio.designPrompt }, set: { geminiStudio.designPrompt = $0 }))
                    .textFieldStyle(.plain)
                    .snapshotSafeText(geminiStudio.designPrompt, placeholder: "Warm British baritone, 30s")
                    .font(OB.font(13)).foregroundStyle(GS.text)
                    .padding(.horizontal, 8).frame(width: 210, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                    .accessibilityLabel("Custom Gemini voice description")
                Button("Design") { geminiStudio.designVoice() }
                    .buttonStyle(GSButtonStyle(prominent: true))
                    .disabled(geminiStudio.busy || geminiStudio.designPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        GSDivider()
        GSRow(symbol: "slider.vertical.3", title: "Remix \(voice.geminiVoiceDisplayName)") {
            HStack(spacing: 8) {
                TextField("Lower, warmer, slightly slower", text: Binding(get: { geminiStudio.remixInstruction }, set: { geminiStudio.remixInstruction = $0 }))
                    .textFieldStyle(.plain)
                    .snapshotSafeText(geminiStudio.remixInstruction, placeholder: "Lower, warmer, slightly slower")
                    .font(OB.font(13)).foregroundStyle(GS.text)
                    .padding(.horizontal, 8).frame(width: 220, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                    .accessibilityLabel("Voice remix instruction")
                Button("Remix") { geminiStudio.remixCurrentVoice() }
                    .buttonStyle(GSButtonStyle())
                    .disabled(geminiStudio.busy || geminiStudio.remixInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        GSDivider()
        GSRow(symbol: "magnifyingglass", title: "Voice library") {
            HStack(spacing: 8) {
                TextField("warm, calm, british", text: Binding(get: { geminiStudio.libraryQuery }, set: { geminiStudio.libraryQuery = $0 }))
                    .textFieldStyle(.plain)
                    .snapshotSafeText(geminiStudio.libraryQuery, placeholder: "warm, calm, british")
                    .font(OB.font(13)).foregroundStyle(GS.text)
                    .padding(.horizontal, 8).frame(width: 170, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                    .accessibilityLabel("Search Gemini voice library")
                    .onSubmit { if !geminiStudio.busy { geminiStudio.searchLibrary() } }
                Button("Search") { geminiStudio.searchLibrary() }
                    .buttonStyle(GSButtonStyle())
                    .disabled(geminiStudio.busy)
                Button("Saved") { geminiStudio.loadCustomVoices() }
                    .buttonStyle(GSButtonStyle())
                    .disabled(geminiStudio.busy)
            }
        }
        GSDivider()
        GSRow(symbol: "line.3.horizontal.decrease.circle", title: "Filters") {
            HStack(spacing: 8) {
                GSPopup(
                    selection: Binding(
                        get: {
                            Self.studioGenderOptions.first { $0.lowercased() == geminiStudio.libraryGender.lowercased() } ?? "Any"
                        },
                        set: { pick in
                            geminiStudio.libraryGender = pick == "Any" ? "" : pick.lowercased()
                        }
                    ),
                    options: Self.studioGenderOptions,
                    label: "Voice gender filter"
                )
                GSPopup(
                    selection: Binding(
                        get: {
                            Self.studioPitchOptions.first { $0.lowercased() == geminiStudio.libraryPitch.lowercased() } ?? "Any"
                        },
                        set: { pick in
                            geminiStudio.libraryPitch = pick == "Any" ? "" : pick.lowercased()
                        }
                    ),
                    options: Self.studioPitchOptions,
                    label: "Voice pitch filter"
                )
            }
        }
        if let message = geminiStudio.statusMessage {
            GSInfo(text: message)
        }
        ForEach(geminiStudio.customVoices.prefix(8)) { record in
            GSDivider()
            GSRow(symbol: "waveform", title: record.displayName, text: record.summaryLine) {
                HStack(spacing: 8) {
                    let isPlaying = geminiStudio.playingID == record.id || preview.isActive(.gemini, record.id)
                    Button(isPlaying ? "Stop" : "Play") { geminiStudio.togglePreview(record) }
                        .buttonStyle(GSButtonStyle())
                    Button(voice.geminiVoice == record.id ? "Selected" : "Use") { geminiStudio.useVoice(record) }
                        .buttonStyle(GSButtonStyle(prominent: voice.geminiVoice != record.id))
                        .disabled(voice.geminiVoice == record.id)
                    if record.id.hasPrefix("voice_") {
                        Button("Delete") { geminiStudio.deleteVoice(record) }
                            .buttonStyle(GSButtonStyle())
                            .disabled(geminiStudio.busy)
                    }
                }
            }
        }
        ForEach(geminiStudio.libraryVoices.prefix(10)) { record in
            GSDivider()
            GSRow(symbol: "person.wave.2", title: record.displayName, text: record.summaryLine) {
                HStack(spacing: 8) {
                    Button(preview.isActive(.gemini, record.id) ? "Stop" : "Preview") {
                        geminiStudio.stopAudio()
                        preview.toggle(.gemini, voice: record.id)
                    }
                        .buttonStyle(GSButtonStyle())
                    Button(voice.geminiVoice == record.id ? "Selected" : "Use") { geminiStudio.useVoice(record) }
                        .buttonStyle(GSButtonStyle(prominent: voice.geminiVoice != record.id))
                        .disabled(voice.geminiVoice == record.id)
                }
            }
        }
    }

    @ViewBuilder private var designRows: some View {
        if voice.elevenKeySaved {
            GSDivider()
            GSRow(symbol: "wand.and.stars", title: voice.hasDesignedVoice ? "Design a new Zeus voice" : "Create Zeus voice", text: designer.status) {
                HStack(spacing: 8) {
                    if designer.busy { ProgressView().controlSize(.small) }
                    else {
                        Button(designer.previews.isEmpty ? (voice.hasDesignedVoice ? "Design" : "Create Zeus voice") : "Again") { designer.design() }
                            .buttonStyle(GSButtonStyle(prominent: designer.previews.isEmpty))
                    }
                }
            }
            ForEach(Array(designer.previews.enumerated()), id: \.element.id) { index, preview in
                GSDivider()
                GSRow(symbol: "waveform", title: "Voice \(index + 1)") {
                    HStack(spacing: 10) {
                        Button(designer.playingID == preview.id ? "Stop" : "Play") { designer.togglePlay(preview) }
                            .buttonStyle(GSButtonStyle())
                        Button("Use") { designer.use(preview) }
                            .buttonStyle(GSButtonStyle(prominent: true)).disabled(designer.busy)
                    }
                }
            }
        }
    }

    /// System Settings > Accessibility > Spoken Content. The pane anchor is not documented by Apple, so the
    /// Accessibility pane opens if the anchor is refused.
    /// Looked up once: enumerating the installed voices is not free and the view body runs often.
    @MainActor static let macVoiceHintNeeded = Speaker.needsBetterMacVoice(languageCode: Locale.current.identifier)

    @MainActor static func openSpokenContent() {
        let anchored = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent")!
        if !NSWorkspace.shared.open(anchored) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess")!)
        }
    }

    @MainActor static let previewSpeaker = Speaker(languageCode: Locale.current.identifier)

    private var isElevenLabsPaused: Bool {
        guard let until = voice.elevenLabsPausedUntil else { return false }
        return until > Date()
    }

    private var effectiveEngineDescription: String {
        let chain = VoiceTTSChain.providers(
            chosen: voice.ttsProvider,
            availability: voice.ttsAvailability(elevenLabsPaused: isElevenLabsPaused),
            isPaused: { voice.isProviderPaused($0) }
        )
        guard let first = chain.first else {
            return voice.kokoroReady ? "Kokoro \(voice.kokoroVoice)" : "Mac voice"
        }
        switch first {
        case .kokoro: return "Kokoro \(voice.kokoroVoice)"
        case .chatterbox: return "Local Chatterbox Turbo"
        case .elevenLabs:
            if isElevenLabsPaused, voice.kokoroReady {
                return "Kokoro \(ElevenLabsVoice.offlineKokoroVoice) (ElevenLabs key rejected)"
            }
            return "ElevenLabs"
        case .openAICompatible: return "OpenAI-compatible TTS"
        case .gemini: return "Google Gemini TTS"
        case .googleCloud: return "Google Cloud Text-to-Speech"
        }
    }

    /// A voice popup with a Preview button. Rows read "Name, tone"; the id is what gets saved.
    private func voicePicker(provider: VoiceTTSProvider, voices: [CatalogVoice], selected: String, label: String,
                             choose: @escaping (String) -> Void) -> some View {
        func rowTitle(_ item: CatalogVoice) -> String { "\(item.title), \(item.detail)" }
        return HStack(spacing: 10) {
            GSPopup(selection: Binding(get: { voices.first { $0.id == selected }.map(rowTitle) ?? selected },
                                       set: { title in if let item = voices.first(where: { rowTitle($0) == title }) { choose(item.id) } }),
                    options: voices.map(rowTitle), label: label)
            Button(preview.isActive(provider, selected) ? (preview.loading ? "Loading" : "Stop") : "Preview") {
                preview.toggle(provider, voice: selected)
            }
            .buttonStyle(GSButtonStyle()).accessibilityLabel("\(label) preview")
        }
    }

    private var kokoroText: String {
        if let message = voice.kokoroMessage { return message }
        if voice.kokoroReady { return "Runs on this Mac. Nothing is sent anywhere." }
        return LocalPython.systemPython == nil ? "Needs Python 3 on this Mac." : "Sets up the voice on this Mac and downloads it once."
    }
}

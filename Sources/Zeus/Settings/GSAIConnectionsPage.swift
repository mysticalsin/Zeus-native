import AppKit
import SwiftUI
import ZeusCore

/// Cursor and Gemini new-chat offers. Claude Code and Codex stay on their own ask. Nothing is connected.
enum ExtraOfferVoice {
    @MainActor static var speakOffers: () -> Void = {}
}

/// Copy and Docs on an open install row. Nothing is copied or opened.
enum InstallButtonVoice {
    @MainActor static var speakInstall: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var copy = "Away"
    @MainActor static var docs = "Away"

    @MainActor static func sync(copy: String, docs: String) {
        onPage = true
        self.copy = copy
        self.docs = docs
    }

    @MainActor static func close() {
        onPage = false
        copy = "Away"
        docs = "Away"
    }
}

/// Claude and Codex connect buttons. Nothing is installed or connected.
enum HookButtonVoice {
    @MainActor static var speakHook: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var claude = "Away"
    @MainActor static var codex = "Away"

    @MainActor static func sync(claude: String, codex: String) {
        onPage = true
        self.claude = claude
        self.codex = codex
    }

    @MainActor static func close() {
        onPage = false
        claude = "Away"
        codex = "Away"
    }
}

/// Cursor and Gemini connect buttons. Nothing is installed or connected.
enum TwinButtonVoice {
    @MainActor static var speakTwin: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var cursor = "Away"
    @MainActor static var gemini = "Away"

    @MainActor static func sync(cursor: String, gemini: String) {
        onPage = true
        self.cursor = cursor
        self.gemini = gemini
    }

    @MainActor static func close() {
        onPage = false
        cursor = "Away"
        gemini = "Away"
    }
}

/// ChatGPT and Grok row buttons. Nothing is installed or opened.
enum DeskButtonVoice {
    @MainActor static var speakDesk: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var chat = "Away"
    @MainActor static var grok = "Away"

    @MainActor static func sync(chat: String, grok: String) {
        onPage = true
        self.chat = chat
        self.grok = grok
    }

    @MainActor static func close() {
        onPage = false
        chat = "Away"
        grok = "Away"
    }
}

/// Ollama and LM Studio row buttons. Nothing is installed or started.
enum MacButtonVoice {
    @MainActor static var speakMac: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var ollama = "Away"
    @MainActor static var studio = "Away"

    @MainActor static func sync(ollama: String, studio: String) {
        onPage = true
        self.ollama = ollama
        self.studio = studio
    }

    @MainActor static func close() {
        onPage = false
        ollama = "Away"
        studio = "Away"
    }
}

/// Settings > Integrations: every AI Zeus can follow or hand work to, each with its own mark,
/// Connect, Check again, a status and "Offer for new chats". Installed tools are found by looking
/// for files and local ports only.
struct AIConnectionsPage: View {
    let context: GSContext
    private var model: AIConnections { AIConnections.shared }
    private var services: OnboardingServices { context.services }

    var body: some View {
        GSPageHeading(section: .integrations, subtitle: "Your agents, followed from the notch.")
            .padding(.bottom, -GS.cardGap)
        GSCard("Agents") {
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the extra agent button says") { TwinButtonVoice.speakTwin() }
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the agent connect button says") { HookButtonVoice.speakHook() }
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the install row button says") { InstallButtonVoice.speakInstall() }
            }
            ForEach(Array([AIProvider.claudeCode, .codex, .cursor, .gemini].enumerated()), id: \.element) { index, provider in
                if index > 0 { GSDivider() }
                connection(provider)
            }
            if let message = services.connectMessage { GSInfo(text: message) }
        }
        .onAppear { publishInstallButtons(); publishHookButtons(); publishTwinButtons() }
        .onDisappear { InstallButtonVoice.close(); HookButtonVoice.close(); TwinButtonVoice.close() }
        .onChange(of: installToken) { publishInstallButtons() }
        .onChange(of: hookToken) { publishHookButtons() }
        .onChange(of: twinToken) { publishTwinButtons() }
        GSCard("Apps") {
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the app row button says") { DeskButtonVoice.speakDesk() }
            }
            connection(.chatgpt)
            GSDivider()
            connection(.grok)
        }
        .onAppear { publishDeskButtons() }
        .onDisappear { DeskButtonVoice.close() }
        .onChange(of: deskToken) { publishDeskButtons() }
        GSCard("On this Mac") {
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the local model button says") { MacButtonVoice.speakMac() }
            }
            connection(.ollama)
            GSDivider()
            connection(.lmStudio)
            GSInfo(text: "Local models never send a word off this Mac.")
        }
        .onAppear { publishMacButtons() }
        .onDisappear { MacButtonVoice.close() }
        .onChange(of: macToken) { publishMacButtons() }
        AnyLLMCard(services: services)
        DirectConnectionsCard()
        GSCard("Available apps") {
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say whether Cursor and Gemini are offered") { ExtraOfferVoice.speakOffers() }
            }
            let shown = AIProvider.allCases.filter { provider in
                guard provider.supportsNewChats else { return false }
                return model.installed(provider) || model.status(provider, services: services) != .notInstalled
            }
            ForEach(Array(shown.enumerated()), id: \.element) { index, provider in
                if index > 0 { GSDivider() }
                HStack(spacing: 0) {
                    BrandMark(provider: provider, side: 26).frame(width: 42, alignment: .leading).accessibilityHidden(true)
                    // A tool that is not on this Mac cannot be offered: the switch waits and says why.
                    let missing = model.step(provider, services: services) == .install
                    GSToggleRow(title: "Offer \(provider.title) for new chats",
                                text: missing ? "Install \(provider.title) first, then you can offer it." : "Shows \(provider.title) as a choice when you start a new chat from the notch.",
                                isOn: Binding(get: { model.offers(provider) && !missing }, set: { model.setOffers(provider, $0) }))
                        .disabled(missing)
                        .opacity(missing ? 0.55 : 1)
                }
            }
        }
        .task { await model.refresh(); await model.checkAllSignIns() }
    }

    /// The row's sentence must agree with its status pill and button. The two are computed separately
    /// (Gemini can have a config folder without the tool), so the primary step decides: a row that says
    /// "Not found" never also says "Found on this Mac".
    private func detail(_ provider: AIProvider, step: AIConnectStep) -> String {
        let base = model.detail(provider, services: services)
        if step == .install, base.hasPrefix("Found on this Mac") {
            return "Not found on this Mac. Install shows the official command."
        }
        return base
    }

    /// Copy follows a command Zeus can show. Docs follows an open install row. Reading this does not copy or open it.
    private var installToken: String {
        guard let provider = model.installShown, model.step(provider, services: services) == .install else { return "closed" }
        return AIConnectFlow.installCommand(provider) == nil ? "docs" : "both"
    }

    private func publishInstallButtons() {
        guard let provider = model.installShown, model.step(provider, services: services) == .install else {
            InstallButtonVoice.sync(copy: "Hidden", docs: "Hidden")
            return
        }
        let copy = AIConnectFlow.installCommand(provider) == nil ? "Hidden" : "Shown"
        InstallButtonVoice.sync(copy: copy, docs: "Shown")
    }

    /// Claude and Codex as those rows draw them. Reading this does not connect either one.
    private var hookToken: String { "\(hookFace(.claudeCode))|\(hookFace(.codex))" }

    private func hookFace(_ provider: AIProvider) -> String {
        if model.busy.contains(provider) { return "Busy" }
        switch model.step(provider, services: services) {
        case .install: return "Install"
        case .signIn: return "Sign"
        case .connected: return "Repair"
        default: return "Connect"
        }
    }

    private func publishHookButtons() {
        HookButtonVoice.sync(claude: hookFace(.claudeCode), codex: hookFace(.codex))
    }

    /// Cursor and Gemini as those rows draw them. Reading this does not connect either one.
    private var twinToken: String { "\(hookFace(.cursor))|\(hookFace(.gemini))" }

    private func publishTwinButtons() {
        TwinButtonVoice.sync(cursor: hookFace(.cursor), gemini: hookFace(.gemini))
    }

    /// ChatGPT and Grok as those rows draw them. Reading this does not open either app.
    private var deskToken: String { "\(deskFace(.chatgpt))|\(deskFace(.grok))" }

    private func deskFace(_ provider: AIProvider) -> String {
        if model.busy.contains(provider) { return "Busy" }
        return model.step(provider, services: services) == .install ? "Install" : "Open"
    }

    private func publishDeskButtons() {
        DeskButtonVoice.sync(chat: deskFace(.chatgpt), grok: deskFace(.grok))
    }

    /// Ollama and LM Studio as those rows draw them. Reading this does not start either server.
    private var macToken: String { "\(macFace(.ollama))|\(macFace(.lmStudio))" }

    private func macFace(_ provider: AIProvider) -> String {
        if model.busy.contains(provider) { return "Busy" }
        switch model.step(provider, services: services) {
        case .install: return "Install"
        case .connected: return "Live"
        default: return "Start"
        }
    }

    private func publishMacButtons() {
        MacButtonVoice.sync(ollama: macFace(.ollama), studio: macFace(.lmStudio))
    }

    private func connection(_ provider: AIProvider) -> some View {
        let step = model.step(provider, services: services)
        let connected = step == .connected
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                BrandMark(provider: provider, side: 26).frame(width: 42, alignment: .leading).accessibilityHidden(true)
                GSRow(title: provider.title, text: detail(provider, step: step)) {
                    HStack(spacing: 10) {
                        if connected { GSStatus(ok: true, text: provider.kind == .app ? "Available" : "Connected") }
                        else if step == .install { GSStatus(ok: false, text: "Not found") }
                        if model.busy.contains(provider) {
                            ProgressView().controlSize(.small)
                        } else if !connected {
                            // One button that does the next thing: Install, Sign in, Connect, Open or Start.
                            Button(step.buttonTitle) { model.primary(provider, services: services) }
                                .buttonStyle(GSButtonStyle(prominent: true))
                                .accessibilityLabel("\(step.buttonTitle) \(provider.title)")
                        } else if provider.kind == .app {
                            Button("Open") { model.openApp(provider, services: services) }
                                .buttonStyle(GSButtonStyle())
                                .accessibilityLabel("Open \(provider.title)")
                        } else if provider.kind == .hooked {
                            Button("Repair") { Task { await model.connectAndCheck(provider, services: services) } }
                                .buttonStyle(GSButtonStyle())
                                .accessibilityLabel("Repair \(provider.title)")
                        } else if model.canDisconnect(provider) {
                            Button("Disconnect") { model.disconnect(provider, services: services) }
                                .buttonStyle(GSButtonStyle())
                                .accessibilityLabel("Disconnect \(provider.title)")
                        }
                        Button("Check again") {
                            context.refresh()
                            Task { await model.refresh(); if provider.kind == .hooked { await model.checkSignIn(provider) } }
                        }
                        .buttonStyle(GSButtonStyle())
                        .accessibilityLabel("Check \(provider.title) again")
                    }
                }
            }
            if step == .install, model.installShown == provider { InstallRow(provider: provider) }
        }
    }
}

/// Under a missing tool: the official install command to copy (Zeus never runs it) and the docs.
private struct InstallRow: View {
    let provider: AIProvider

    var body: some View {
        GSRow(title: "Install", text: AIConnectFlow.installCommand(provider) ?? "Get it from the official download page.") {
            HStack(spacing: 10) {
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the install row button says") { InstallButtonVoice.speakInstall() }
                if let command = AIConnectFlow.installCommand(provider) {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(command, forType: .string)
                        AIConnections.shared.messages[provider] = "Copied. Paste it in Terminal, then click Check again."
                    }
                    .buttonStyle(GSButtonStyle())
                    .accessibilityLabel("Copy the \(provider.title) install command")
                }
                if let docs = AIConnectFlow.docsURL(provider) {
                    Button("Docs") { NSWorkspace.shared.open(docs) }
                        .buttonStyle(GSButtonStyle())
                        .accessibilityLabel("Open the \(provider.title) install guide")
                }
            }
        }
        .textSelection(.enabled)
        .padding(.leading, 42)
    }
}

/// The "Any LLM" card: an OpenAI compatible endpoint. The key goes to the Keychain once and is
/// never shown again. The speaker says whether an address, a model, and a key are set. It does not test or save.
enum GatewayVoice {
    @MainActor static var speakGateway: () -> Void = {}
}

/// Save key and Remove on the Any LLM card. The key stays unspoken. Nothing is saved or removed.
enum LlmButtonVoice {
    @MainActor static var speakLlm: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var save = "Away"
    @MainActor static var drop = "Away"

    @MainActor static func sync(save: String, drop: String) {
        onPage = true
        self.save = save
        self.drop = drop
    }

    @MainActor static func close() {
        onPage = false
        save = "Away"
        drop = "Away"
    }
}

/// The endpoint Test button. Nothing is tested.
enum ProbeButtonVoice {
    @MainActor static var speakProbe: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var press = "Away"
    @MainActor static var mark = "Away"

    @MainActor static func sync(press: String, mark: String) {
        onPage = true
        self.press = press
        self.mark = mark
    }

    @MainActor static func close() {
        onPage = false
        press = "Away"
        mark = "Away"
    }
}

private struct AnyLLMCard: View {
    let services: OnboardingServices
    private var model: AIConnections { AIConnections.shared }
    private var key: String { model.keyDraft }

    var body: some View {
        GSCard("Any LLM") {
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say how Any LLM is set") { GatewayVoice.speakGateway() }
            }
            HStack(spacing: 0) {
                BrandMark(provider: .anyLLM, side: 26).frame(width: 42, alignment: .leading).accessibilityHidden(true)
                GSRow(title: "OpenAI compatible endpoint", text: "OpenRouter, vLLM, a company gateway or any server that speaks the same API.") {
                    statusView
                }
            }
            GSDivider()
            GSRow(title: "Quick setup", text: "Fills in the address and a small model. Paste your own key below.") {
                HStack(spacing: 10) {
                    ForEach(AIConnectFlow.endpointPresets) { preset in
                        Button(preset.title) { model.applyPreset(baseURL: preset.baseURL, model: preset.model) }
                            .buttonStyle(GSButtonStyle())
                            .accessibilityLabel("Fill in \(preset.title)")
                    }
                }
            }
            GSDivider()
            field("Base URL", "https://api.example.com/v1", Binding(get: { model.anyLLM.baseURL }, set: { model.anyLLM.baseURL = $0 }))
            GSDivider()
            field("Model", "model name", Binding(get: { model.anyLLM.model }, set: { model.anyLLM.model = $0 }))
            GSDivider()
            GSRow(title: "API key", text: model.anyLLMKeyNeedsReentry ? "The saved key belongs to another address and is not sent here. Paste it again for this address." : model.anyLLMKeySaved ? "Saved in your Keychain for this address. Zeus reads it once." : "Kept in your Keychain. Leave empty for a local server.") {
                HStack(spacing: 10) {
                    GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the Any LLM button says") { LlmButtonVoice.speakLlm() }
                    SecureField(model.anyLLMKeyNeedsReentry ? "Paste again" : model.anyLLMKeySaved ? "Saved" : "Paste a key", text: Binding(get: { model.keyDraft }, set: { model.keyDraft = $0 }))
                        .textFieldStyle(.plain)
                        .snapshotSafeText(model.keyDraft, placeholder: model.anyLLMKeyNeedsReentry ? "Paste again" : model.anyLLMKeySaved ? "Saved" : "Paste a key", secure: true)
                        .font(OB.font(13.5)).foregroundStyle(GS.text)
                        .padding(.horizontal, 10).frame(width: 220, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                        .accessibilityLabel("API key")
                        .onSubmit(save)
                    Button("Save key", action: save).buttonStyle(GSButtonStyle()).disabled(key.isEmpty)
                    if model.anyLLMKeySaved {
                        Button("Remove") { model.saveAnyLLMKey("") }.buttonStyle(GSButtonStyle())
                    }
                }
            }
            GSDivider()
            GSRow(title: "Test", text: testText) {
                HStack(spacing: 10) {
                    GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the endpoint test button says") { ProbeButtonVoice.speakProbe() }
                    Button("Test") { Task { await model.testEndpoint() } }
                        .buttonStyle(GSButtonStyle(prominent: true)).disabled(!model.anyLLM.isComplete)
                }
            }
            if model.anyLLM.isInsecureRemote { GSInfo(text: "Plain http is only allowed for a server on this Mac. Use https.") }
        }
        .onAppear { publishLlmButtons(); publishProbeButtons() }
        .onDisappear { LlmButtonVoice.close(); ProbeButtonVoice.close() }
        .onChange(of: llmToken) { publishLlmButtons() }
        .onChange(of: probeToken) { publishProbeButtons() }
    }

    /// Save key follows an empty field. Remove follows a saved key. Reading them does not save or remove it.
    private var llmToken: String { "\(model.keyDraft.isEmpty)|\(model.anyLLMKeySaved)" }

    private func publishLlmButtons() {
        let save = model.keyDraft.isEmpty ? "Dim" : "Ready"
        let drop = model.anyLLMKeySaved ? "Shown" : "Hidden"
        LlmButtonVoice.sync(save: save, drop: drop)
    }

    /// Test follows a complete address and model. The mark follows the last check. Reading this does not test it.
    private var probeToken: String { "\(model.anyLLM.isComplete)|\(probeMark)" }

    private var probeMark: String {
        switch model.anyLLMTest {
        case .idle: "Idle"
        case .testing: "Run"
        case .passed: "Passed"
        case .failed: "Failed"
        }
    }

    private func publishProbeButtons() {
        let press = model.anyLLM.isComplete ? "Ready" : "Dim"
        ProbeButtonVoice.sync(press: press, mark: probeMark)
    }

    /// Return in an empty field must not remove the saved key (the Save button is disabled then too).
    private func save() {
        guard !model.keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if model.saveAnyLLMKey(model.keyDraft) { model.keyDraft = "" }
    }

    @ViewBuilder private var statusView: some View {
        switch model.anyLLMTest {
        case .passed: GSStatus(ok: true, text: "Connected")
        case .testing: ProgressView().controlSize(.small)
        case .failed: GSStatus(ok: false, text: "Not connected")
        case .idle: EmptyView()
        }
    }

    private var testText: String {
        switch model.anyLLMTest {
        case .idle: "Lists the endpoint's models with a Haiku or mini size model set. It costs nothing."
        case .testing: "Reaching the endpoint."
        case .passed(let text), .failed(let text): text
        }
    }

    private func field(_ title: String, _ prompt: String, _ text: Binding<String>) -> some View {
        GSRow(title: title) {
            TextField(prompt, text: text)
                .textFieldStyle(.plain)
                .snapshotSafeText(text.wrappedValue, placeholder: prompt)
                .font(OB.font(13.5)).foregroundStyle(GS.text)
                .padding(.horizontal, 10).frame(width: 320, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                .accessibilityLabel(title)
        }
    }
}

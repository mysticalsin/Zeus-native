import SwiftUI
import ZeusCore

/// Dictation speaks whether it is enabled, whether its sounds play, and whether voice commands use that engine.
enum DictateSwitchVoice {
    @MainActor static var speakSwitch: () -> Void = {}
}

/// The speech-engine key button speaks Save key, and whether Cancel is beside it.
/// Nothing is saved.
enum SpeechKeyVoice {
    @MainActor static var speakKey: () -> Void = {}
}

/// On this Mac and Cloud speak Use, Download, Set up, Cancel, or Add key. Nothing is downloaded.
enum EngineButtonVoice {
    @MainActor static var speakEngine: () -> Void = {}
    @MainActor static var onPage = false
    @MainActor static var mac = "Quiet"
    @MainActor static var cloud = "Quiet"

    @MainActor static func sync(mac: String, cloud: String) {
        onPage = true
        self.mac = mac
        self.cloud = cloud
    }

    @MainActor static func close() {
        onPage = false
        mac = "Quiet"
        cloud = "Quiet"
    }
}

/// The Engine picker: every speech-to-text engine, grouped "On this Mac" and "Cloud", each with
/// its status and one click to Download, Add key or Use. Shown on the Murmure and Dictation pages.
struct SpeechEngineCard: View {
    var title = "Engine"
    /// The Dictation page also offers the whisper.cpp model size.
    var showsWhisperModel = false
    /// Murmure settings: one row plus picker, not the full engine catalog.
    var compact = false
    /// Murmure only links to the Dictation page, where "Use for voice commands too" lives.
    var navigation: GSNavigation? = nil
    private var board: SpeechEngineBoard { SpeechEngineBoard.shared }
    private var settings: DictationSettings { DictationSettings.shared }

    var body: some View {
        GSCard(title) {
            if compact {
                compactBody
            } else {
                fullBody
            }
            HStack {
                Spacer(minLength: 0)
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say whether dictation is enabled") { DictateSwitchVoice.speakSwitch() }
                GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the speech key button says") { SpeechKeyVoice.speakKey() }
                if !compact {
                    GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the engine button says") { EngineButtonVoice.speakEngine() }
                }
            }
            GSDivider()
            if compact, let navigation {
                GSLinkRow(symbol: "waveform", title: "Use for voice commands too", destination: .dictation, navigation: navigation)
            } else {
                GSToggleRow(symbol: "waveform", title: "Use for voice commands too",
                            text: "Spoken commands to Zeus use this engine instead of Apple's.",
                            isOn: Binding(get: { settings.engineForVoice }, set: { settings.engineForVoice = $0 }))
            }
            if let message = board.message { GSInfo(text: message) }
        }
        .task { await board.refresh() }
        .onAppear { if !compact { publishEngineButtons() } }
        .onDisappear { if !compact { EngineButtonVoice.close() } }
        .onChange(of: engineToken) { if !compact { publishEngineButtons() } }
    }

    /// The same button titles the engine rows draw. Reading them does not download or select an engine.
    private var engineToken: String { "\(groupFace(.onThisMac))|\(groupFace(.cloud))" }

    private func groupFace(_ group: TranscriptionEngineKind.Group) -> String {
        var titles: [String] = []
        for kind in TranscriptionEngineKind.engines(in: group) {
            let megabytes = kind == .whisper ? WhisperCppEngine.selectedModel.megabytes : nil
            let line = EngineStatusMapping.line(
                for: kind,
                availability: board.availability(kind),
                selected: settings.engine == kind,
                megabytes: megabytes,
                cancellable: kind == .whisperKit
            )
            if let title = line.actionTitle { titles.append(title) }
        }
        let unique = Set(titles)
        if unique.isEmpty { return "Quiet" }
        if unique.count > 1 { return "Mixed" }
        switch unique.first {
        case "Use": return "Use"
        case "Download": return "Down"
        case "Set up": return "Setup"
        case "Cancel": return "Stop"
        case "Add key": return "Key"
        default: return "Mixed"
        }
    }

    private func publishEngineButtons() {
        EngineButtonVoice.sync(mac: groupFace(.onThisMac), cloud: groupFace(.cloud))
    }

    @ViewBuilder private var compactBody: some View {
        GSRow(symbol: symbol(settings.engine), title: settings.engine.title, text: "") {
            GSPopup(selection: Binding(get: { board.pickerTitle(settings.engine) },
                                       set: { title in board.choose(pickerTitle: title) }),
                    options: TranscriptionEngineKind.allCases.map { board.pickerTitle($0) }, label: "\(title) engine")
        }
    }

    @ViewBuilder private var fullBody: some View {
        ForEach(TranscriptionEngineKind.Group.allCases, id: \.self) { group in
            Text(group.rawValue).font(OB.font(12.5, .semibold)).foregroundStyle(GS.secondary)
                .padding(.top, 14).padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(TranscriptionEngineKind.engines(in: group).enumerated()), id: \.element) { index, kind in
                if index > 0 { GSDivider() }
                row(kind)
                if kind == .whisper, showsWhisperModel, WhisperCppEngine.binary != nil { whisperModelRow }
                if board.editingKey == kind { keyEditor(kind) }
            }
        }
    }

    /// OpenAI speech shows the OpenAI mark already in the app (the same verified asset Codex uses);
    /// the other rows keep their symbol until an official mark is bundled for them.
    @ViewBuilder private func row(_ kind: TranscriptionEngineKind) -> some View {
        if kind == .openAI {
            HStack(spacing: 0) {
                EngineBrandLogo(agentLabel: "OpenAI", size: 20, tint: GS.text)
                    .frame(width: 42, alignment: .leading).accessibilityHidden(true)
                engineRow(kind, symbol: nil)
            }
        } else {
            engineRow(kind, symbol: symbol(kind))
        }
    }

    private func engineRow(_ kind: TranscriptionEngineKind, symbol: String?) -> some View {
        let availability = board.availability(kind)
        let megabytes = kind == .whisper ? WhisperCppEngine.selectedModel.megabytes : nil
        let line = EngineStatusMapping.line(for: kind, availability: availability, selected: settings.engine == kind, megabytes: megabytes, cancellable: kind == .whisperKit)
        let text = line.reason ?? ""
        return GSRow(symbol: symbol, title: kind.title, text: text) {
            HStack(spacing: 10) {
                if line.action == .inUse {
                    GSStatus(ok: true, text: "In use")
                } else {
                    GSStatus(ok: line.ok, text: line.label)
                }
                if let actionTitle = line.actionTitle {
                    Button(actionTitle) { board.perform(line.action, for: kind) }
                        .buttonStyle(GSButtonStyle(prominent: line.action != .use))
                        .accessibilityLabel("\(actionTitle) \(kind.title)")
                }
            }
        }
    }

    private func symbol(_ kind: TranscriptionEngineKind) -> String {
        switch kind {
        case .apple, .appleAnalyzer: "applelogo"
        case .elevenLabs, .openAI: "cloud"
        default: "waveform.and.mic"
        }
    }

    private var whisperModelRow: some View {
        GSRow(title: "Whisper model", text: WhisperCppEngine.isDownloaded(WhisperCppEngine.selectedModel) ? "On this Mac." : "Not downloaded yet.") {
            GSPopup(selection: Binding(get: { WhisperCppEngine.selectedModel.title },
                                       set: { title in
                                           if let model = WhisperCppEngine.models.first(where: { $0.title == title }) {
                                               WhisperCppEngine.selectedModelID = model.id
                                               board.message = nil
                                               Task { await board.refresh() }
                                           }
                                       }),
                    options: WhisperCppEngine.models.map(\.title), label: "Whisper model")
        }
    }

    private func keyEditor(_ kind: TranscriptionEngineKind) -> some View {
        HStack(spacing: 10) {
            GlyphButton(symbol: "speaker.wave.2.fill", size: 11, tint: Theme.bolt, label: "Say what the speech key button says") { SpeechKeyVoice.speakKey() }
            SecureField(kind == .openAI ? "sk-\u{2026}" : "Paste your ElevenLabs key", text: Binding(get: { board.keyDraft }, set: { board.keyDraft = $0 }))
                .textFieldStyle(.plain)
                .snapshotSafeText(board.keyDraft, placeholder: kind == .openAI ? "sk-\u{2026}" : "Paste your ElevenLabs key", secure: true)
                .font(OB.font(13.5)).foregroundStyle(GS.text)
                .padding(.horizontal, 10).frame(width: 260, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GS.window))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GS.buttonStroke, lineWidth: 1))
                .accessibilityLabel("\(kind.title) API key")
                .onSubmit { board.saveKey() }
            Button("Save key") { board.saveKey() }.buttonStyle(GSButtonStyle(prominent: true)).disabled(board.keyDraft.isEmpty)
            Button("Cancel") { board.editingKey = nil; board.keyDraft = "" }.buttonStyle(GSButtonStyle())
        }
        .padding(.bottom, 14)
    }
}

private struct RecommendedPill: View {
    var body: some View {
        Text("Recommended")
            .font(OB.font(12, .semibold)).foregroundStyle(OB.allowed)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().strokeBorder(OB.allowed, lineWidth: 1))
            .accessibilityLabel("Recommended")
    }
}

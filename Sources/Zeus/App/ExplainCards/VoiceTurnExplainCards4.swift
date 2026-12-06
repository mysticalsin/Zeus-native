import AppKit
import ZeusCore

@MainActor
extension VoiceTurnController {
    /// The license buttons, or a spoken "what does the license button say", say Activate or Checking.
    func sayLicenseButtons() {
        presentLicenseButtons(speak: true)
    }

    func answerLicenseButtons(speak: Bool) -> TurnResult {
        presentLicenseButtons(speak: speak)
        return TurnResult(spoken: licenseButtonLine())
    }

    private func presentLicenseButtons(speak: Bool) {
        let parts = licenseButtonParts()
        let line = LicenseButtonAsk.line(key: parts.key, seat: parts.seat)
        let plan = LicenseButtonDraw.plan(key: parts.key, seat: parts.seat)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Activate and Deactivate buttons the license page draws. The key is not spoken.
    private func licenseButtonParts() -> (key: String, seat: String) {
        let license = LicenseManager.shared
        let drafts = SecretDrafts.shared
        let key = license.busy ? "Check" : (drafts.licenseKey.isEmpty ? "Dim" : "Ready")
        let seat: String
        if license.status.payload == nil && license.deactivationError == nil {
            seat = "Hidden"
        } else if drafts.confirmDeactivate {
            seat = "Press"
        } else if license.deactivationError == nil {
            seat = "Off"
        } else {
            seat = "Again"
        }
        return (key, seat)
    }

    private func licenseButtonLine() -> String {
        let parts = licenseButtonParts()
        return LicenseButtonAsk.line(key: parts.key, seat: parts.seat)
    }

    /// The equaliser stop buttons, or a spoken "what does the equaliser stop button say", say Try again.
    func sayBandStop() {
        presentBandStop(speak: true)
    }

    func answerBandStop(speak: Bool) -> TurnResult {
        presentBandStop(speak: speak)
        return TurnResult(spoken: bandStopLine())
    }

    private func presentBandStop(speak: Bool) {
        let parts = bandStopParts()
        let line = BandStopAsk.line(see: parts.see, word: parts.word)
        let plan = BandStopDraw.plan(see: parts.see, word: parts.word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same stop buttons the equaliser card draws. Nothing is tapped.
    private func bandStopParts() -> (see: String, word: String) {
        BandStopVoice.snapshot()
    }

    private func bandStopLine() -> String {
        let parts = bandStopParts()
        return BandStopAsk.line(see: parts.see, word: parts.word)
    }

    /// The chat shortcut button, or a spoken "what does the chat shortcut button say", says Turn Chat off or Move Chat.
    func sayChatFix() {
        presentChatFix(speak: true)
    }

    func answerChatFix(speak: Bool) -> TurnResult {
        presentChatFix(speak: speak)
        return TurnResult(spoken: chatFixLine())
    }

    private func presentChatFix(speak: Bool) {
        let parts = chatFixParts()
        let line = ChatFixAsk.line(face: parts.face, note: parts.note)
        let plan = ChatFixDraw.plan(face: parts.face, note: parts.note)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same clash button and warning the Shortcuts page draws. Nothing is moved.
    private func chatFixParts() -> (face: String, note: String) {
        let talk = Preferences.shared.pushToTalk
        let dictation = DictationSettings.shared
        let voiceOverOn = NSWorkspace.shared.isVoiceOverEnabled
        let heard = VoiceKey.effectiveTalkKey(chosen: talk, dictation: dictation.enabled ? dictation.key : nil,
                                              pointing: PointingSettings.enabled ? PointingSettings.shortcut : nil,
                                              voiceOverOn: voiceOverOn)
        let shared = dictation.enabled && talk == dictation.key
        let clash = VoiceKey.chatClash(talk: talk, heard: heard, chat: ChatHotkeyMonitor.shared.hotkey,
                                       shared: shared, voiceOverOn: voiceOverOn, holders: [])
        let face: String
        if let clash {
            face = clash.fix == .off ? "Off" : (clash.fix == .controlOptionC ? "Move" : "Gone")
        } else {
            face = "Hidden"
        }
        let note = ChatHotkeyMonitor.shared.problem == nil ? "Clear" : "Note"
        return (face, note)
    }

    private func chatFixLine() -> String {
        let parts = chatFixParts()
        return ChatFixAsk.line(face: parts.face, note: parts.note)
    }

    /// The voice design button, or a spoken "what does the voice design button say", says Create, Design, or Again.
    func sayVoiceDesign() {
        presentVoiceDesign(speak: true)
    }

    func answerVoiceDesign(speak: Bool) -> TurnResult {
        presentVoiceDesign(speak: speak)
        return TurnResult(spoken: voiceDesignLine())
    }

    private func presentVoiceDesign(speak: Bool) {
        let parts = voiceDesignParts()
        let line = VoiceDesignAsk.line(face: parts.face, hear: parts.hear)
        let plan = VoiceDesignDraw.plan(face: parts.face, hear: parts.hear)
        deliverCardPlayhead(plan, kind: .voice, line: line, title: "Design", speak: speak)
    }

    /// The same design and preview buttons the voice page draws. Nothing is designed or played.
    private func voiceDesignParts() -> (face: String, hear: String) {
        let voice = VoiceSettings.shared
        let designer = VoiceDesignModel.shared
        guard voice.elevenKeySaved else { return ("Away", "Hidden") }
        let face: String
        if designer.busy { face = "Busy" }
        else if !designer.previews.isEmpty { face = "Again" }
        else if voice.hasDesignedVoice { face = "Design" }
        else { face = "Create" }
        let hear: String
        if designer.previews.isEmpty { hear = "Hidden" }
        else if designer.playingID != nil { hear = "Stop" }
        else { hear = "Play" }
        return (face, hear)
    }

    private func voiceDesignLine() -> String {
        let parts = voiceDesignParts()
        return VoiceDesignAsk.line(face: parts.face, hear: parts.hear)
    }

    /// The separate-browser button, or a spoken "what does the separate browser button say", says Set up or Check again.
    func sayBrowserButton() {
        presentBrowserButton(speak: true)
    }

    func answerBrowserButton(speak: Bool) -> TurnResult {
        presentBrowserButton(speak: speak)
        return TurnResult(spoken: browserButtonLine())
    }

    private func presentBrowserButton(speak: Bool) {
        let parts = browserButtonParts()
        let line = BrowserButtonAsk.line(see: parts.see, face: parts.face)
        let plan = BrowserButtonDraw.plan(see: parts.see, face: parts.face)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same button the features page draws. Nothing is downloaded.
    private func browserButtonParts() -> (see: String, face: String) {
        let kind = BrowserAgentBackendKind.resolve(setting: SettingsStore.shared.string("browserAgent.backend"))
        guard kind == .separate else { return ("Away", "Hidden") }
        let model = BrowserUseSetupModel.shared
        if model.working { return ("Here", "Dim") }
        if model.status?.ready == true { return ("Here", "Again") }
        return ("Here", "Setup")
    }

    private func browserButtonLine() -> String {
        let parts = browserButtonParts()
        return BrowserButtonAsk.line(see: parts.see, face: parts.face)
    }

    /// The account buttons, or a spoken "what does the account button say", say Sign out and the key buttons.
    func sayAccountButtons() {
        presentAccountButtons(speak: true)
    }

    func answerAccountButtons(speak: Bool) -> TurnResult {
        presentAccountButtons(speak: speak)
        return TurnResult(spoken: accountButtonLine())
    }

    private func presentAccountButtons(speak: Bool) {
        let parts = accountButtonParts()
        let line = AccountButtonAsk.line(face: parts.face, keys: parts.keys)
        let plan = AccountButtonDraw.plan(face: parts.face, keys: parts.keys)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Sign out and key buttons the account page draws. The keys are not spoken.
    private func accountButtonParts() -> (face: String, keys: String) {
        let account = AssistantAccount.shared
        let drafts = SecretDrafts.shared
        let face: String
        if !account.isSignedIn { face = "Hidden" }
        else if drafts.confirmSignOut { face = "Press" }
        else { face = "Out" }
        let marks = AssistantAccount.Provider.allCases.map { provider -> String in
            if account.saved.contains(provider) { return "Remove" }
            return (drafts.keys[provider] ?? "").isEmpty ? "Dim" : "Ready"
        }
        let keys: String
        if marks.allSatisfy({ $0 == "Remove" }) { keys = "Remove" }
        else if marks.allSatisfy({ $0 == "Dim" }) { keys = "Dim" }
        else if marks.allSatisfy({ $0 == "Ready" }) { keys = "Ready" }
        else { keys = "Mixed" }
        return (face, keys)
    }

    private func accountButtonLine() -> String {
        let parts = accountButtonParts()
        return AccountButtonAsk.line(face: parts.face, keys: parts.keys)
    }

    /// The hotspot buttons, or a spoken "what does the hotspot button say", say whether Save is dim.
    func sayHotspotButtons() {
        presentHotspotButtons(speak: true)
    }

    func answerHotspotButtons(speak: Bool) -> TurnResult {
        presentHotspotButtons(speak: speak)
        return TurnResult(spoken: hotspotButtonLine())
    }

    private func presentHotspotButtons(speak: Bool) {
        let parts = hotspotButtonParts()
        let line = HotspotButtonAsk.line(face: parts.face, drop: parts.drop)
        let plan = HotspotButtonDraw.plan(face: parts.face, drop: parts.drop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Save and Remove buttons the hotspot card draws. The password is not spoken.
    private func hotspotButtonParts() -> (face: String, drop: String) {
        let face = InsomniaPageState.shared.passwordDraft.isEmpty ? "Dim" : "Ready"
        let drop = InsomniaController.shared.hasHotspotPassword ? "Shown" : "Hidden"
        return (face, drop)
    }

    private func hotspotButtonLine() -> String {
        let parts = hotspotButtonParts()
        return HotspotButtonAsk.line(face: parts.face, drop: parts.drop)
    }

    /// The test voice button, or a spoken "what does the test voice button say", says Test voice or Speaking.
    func sayVoiceTry() {
        presentVoiceTry(speak: true)
    }

    func answerVoiceTry(speak: Bool) -> TurnResult {
        presentVoiceTry(speak: speak)
        return TurnResult(spoken: voiceTryLine())
    }

    private func presentVoiceTry(speak: Bool) {
        let parts = voiceTryParts()
        let line = VoiceTryAsk.line(test: parts.test, hear: parts.hear)
        let plan = VoiceTryDraw.plan(test: parts.test, hear: parts.hear)
        deliverCardPlayhead(plan, kind: .voice, line: line, title: "Try", speak: speak)
    }

    /// The same test and answer buttons the voice page draws. Nothing is played.
    private func voiceTryParts() -> (test: String, hear: String) {
        let test = VoiceTestModel.shared.running ? "Busy" : "Idle"
        let hear = VoiceSettings.shared.testing ? "Play" : "Ready"
        return (test, hear)
    }

    private func voiceTryLine() -> String {
        let parts = voiceTryParts()
        return VoiceTryAsk.line(test: parts.test, hear: parts.hear)
    }

    /// The Beamer pause button, or a spoken "what does the beamer pause button say", says Pause or Resume.
    func sayBeamerPause() {
        presentBeamerPause(speak: true)
    }

    func answerBeamerPause(speak: Bool) -> TurnResult {
        presentBeamerPause(speak: speak)
        return TurnResult(spoken: beamerPauseLine())
    }

    private func presentBeamerPause(speak: Bool) {
        let parts = beamerPauseParts()
        let line = BeamerPauseAsk.line(hold: parts.hold, home: parts.home)
        let plan = BeamerPauseDraw.plan(hold: parts.hold, home: parts.home)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Pause and Bring back buttons the Beamer settings page draws. Nothing is paused.
    private func beamerPauseParts() -> (hold: String, home: String) {
        let beamer = BeamerModel.shared
        let status = beamer.status
        let live = status.availability == .ready && !beamer.busy
        let paused = status.paused == true
        let hold: String
        if live { hold = paused ? "Resume" : "Pause" }
        else { hold = paused ? "Held" : "Soft" }
        let home = live && status.isCrossed ? "Go" : "Dim"
        return (hold, home)
    }

    private func beamerPauseLine() -> String {
        let parts = beamerPauseParts()
        return BeamerPauseAsk.line(hold: parts.hold, home: parts.home)
    }

    /// The cloud key buttons, or a spoken "what does the openai key button say", say Save key or Clear.
    func sayCloudKeys() {
        presentCloudKeys(speak: true)
    }

    func answerCloudKeys(speak: Bool) -> TurnResult {
        presentCloudKeys(speak: speak)
        return TurnResult(spoken: cloudKeyLine())
    }

    private func presentCloudKeys(speak: Bool) {
        let parts = cloudKeyParts()
        let line = CloudKeyAsk.line(open: parts.open, gemini: parts.gemini)
        let plan = CloudKeyDraw.plan(open: parts.open, gemini: parts.gemini)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Save key and Clear buttons the voice page draws. The keys are not spoken.
    private func cloudKeyParts() -> (open: String, gemini: String) {
        let voice = VoiceSettings.shared
        func face(saved: Bool, draft: String) -> String {
            if saved { return draft.isEmpty ? "Kept" : "Fresh" }
            return draft.isEmpty ? "Dim" : "Ready"
        }
        return (face(saved: voice.openAIKeySaved, draft: voice.openAIKeyDraft),
                face(saved: voice.geminiKeySaved, draft: voice.geminiKeyDraft))
    }

    private func cloudKeyLine() -> String {
        let parts = cloudKeyParts()
        return CloudKeyAsk.line(open: parts.open, gemini: parts.gemini)
    }

    /// The speech key button, or a spoken "what does the speech key button say", says Save key.
    func saySpeechKey() {
        presentSpeechKey(speak: true)
    }

    func answerSpeechKey(speak: Bool) -> TurnResult {
        presentSpeechKey(speak: speak)
        return TurnResult(spoken: speechKeyLine())
    }

    private func presentSpeechKey(speak: Bool) {
        let parts = speechKeyParts()
        let line = SpeechKeyAsk.line(engine: parts.engine, save: parts.save)
        let plan = SpeechKeyDraw.plan(engine: parts.engine, save: parts.save)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Save key editor the speech engine card draws. The key is not spoken.
    private func speechKeyParts() -> (engine: String, save: String) {
        let board = SpeechEngineBoard.shared
        let engine: String
        switch board.editingKey {
        case nil: engine = "Hidden"
        case .elevenLabs: engine = "Eleven"
        case .openAI: engine = "Open"
        case .gemini: engine = "Gemini"
        default: engine = "Other"
        }
        let save: String
        if board.editingKey == nil { save = "Hidden" }
        else if board.keyDraft.isEmpty { save = "Dim" }
        else { save = "Ready" }
        return (engine, save)
    }

    private func speechKeyLine() -> String {
        let parts = speechKeyParts()
        return SpeechKeyAsk.line(engine: parts.engine, save: parts.save)
    }

    /// The dictation mode button, or a spoken "what does the dictation mode button say", says Save mode.
    func sayModeWrite() {
        presentModeWrite(speak: true)
    }

    func answerModeWrite(speak: Bool) -> TurnResult {
        presentModeWrite(speak: speak)
        return TurnResult(spoken: modeWriteLine())
    }

    private func presentModeWrite(speak: Bool) {
        let parts = modeWriteParts()
        let line = ModeWriteAsk.line(kind: parts.kind, save: parts.save)
        let plan = ModeWriteDraw.plan(kind: parts.kind, save: parts.save)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Save mode button the modes card draws. The name is not spoken.
    private func modeWriteParts() -> (kind: String, save: String) {
        let page = DictationPageState.shared
        guard page.editingKey != nil else { return ("Hidden", "Hidden") }
        let kind = page.draftMode == nil ? "Edit" : "New"
        let save = DictationHub.shared.controller == nil ? "Dim" : "Ready"
        return (kind, save)
    }

    private func modeWriteLine() -> String {
        let parts = modeWriteParts()
        return ModeWriteAsk.line(kind: parts.kind, save: parts.save)
    }

    /// The Polyglot settings buttons, or a spoken "what does the polyglot settings button say", say Open or Pop out.
    func sayPolyglotApp() {
        presentPolyglotApp(speak: true)
    }

    func answerPolyglotApp(speak: Bool) -> TurnResult {
        presentPolyglotApp(speak: speak)
        return TurnResult(spoken: polyglotAppLine())
    }

    private func presentPolyglotApp(speak: Bool) {
        let parts = polyglotAppParts()
        let line = PolyglotAppAsk.line(app: parts.app, float: parts.float)
        let plan = PolyglotAppDraw.plan(app: parts.app, float: parts.float)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Open and Pop out buttons the Polyglot settings page draws. Nothing is opened.
    private func polyglotAppParts() -> (app: String, float: String) {
        let app = PolyglotSettings.installedAppURL == nil ? "Hidden" : "Shown"
        let float = PolyglotController.shared.isPoppedOut ? "Close" : "Pop"
        return (app, float)
    }

    private func polyglotAppLine() -> String {
        let parts = polyglotAppParts()
        return PolyglotAppAsk.line(app: parts.app, float: parts.float)
    }

    /// The ElevenLabs key buttons, or a spoken "what does the elevenlabs key button say", say Save key.
    func sayLabsButtons() {
        presentLabsButtons(speak: true)
    }

    func answerLabsButtons(speak: Bool) -> TurnResult {
        presentLabsButtons(speak: speak)
        return TurnResult(spoken: labsButtonLine())
    }

    private func presentLabsButtons(speak: Bool) {
        let parts = labsButtonParts()
        let line = LabsButtonAsk.line(save: parts.save, side: parts.side)
        let plan = LabsButtonDraw.plan(save: parts.save, side: parts.side)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Save key and Get a key or Remove buttons the voice page draws. The key is not spoken.
    private func labsButtonParts() -> (save: String, side: String) {
        let voice = VoiceSettings.shared
        let save = voice.elevenKeyDraft.isEmpty ? "Dim" : "Ready"
        let side = voice.elevenKeySaved ? "Remove" : "Get"
        return (save, side)
    }

    private func labsButtonLine() -> String {
        let parts = labsButtonParts()
        return LabsButtonAsk.line(save: parts.save, side: parts.side)
    }

    /// The vocabulary buttons, or a spoken "what does the vocabulary button say", say Save vocabulary.
    func sayVocabButtons() {
        presentVocabButtons(speak: true)
    }

    func answerVocabButtons(speak: Bool) -> TurnResult {
        presentVocabButtons(speak: speak)
        return TurnResult(spoken: vocabButtonLine())
    }

    private func presentVocabButtons(speak: Bool) {
        let parts = vocabButtonParts()
        let line = VocabButtonAsk.line(save: parts.save, copy: parts.copy)
        let plan = VocabButtonDraw.plan(save: parts.save, copy: parts.copy)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Save vocabulary and Copy buttons the dictation page draws. The words are not spoken.
    private func vocabButtonParts() -> (save: String, copy: String) {
        guard let controller = DictationHub.shared.controller else { return ("Dim", "Hidden") }
        let copy = controller.topBarModel.dictationHistory.isEmpty ? "Hidden" : "Shown"
        return ("Ready", copy)
    }

    private func vocabButtonLine() -> String {
        let parts = vocabButtonParts()
        return VocabButtonAsk.line(save: parts.save, copy: parts.copy)
    }

    /// The dictation test button, or a spoken "what does the dictation test button say", says Test microphone or Stop.
    func sayMicTest() {
        presentMicTest(speak: true)
    }

    func answerMicTest(speak: Bool) -> TurnResult {
        presentMicTest(speak: speak)
        return TurnResult(spoken: micTestLine())
    }

    private func presentMicTest(speak: Bool) {
        let parts = micTestParts()
        let line = MicTestAsk.line(test: parts.test, play: parts.play)
        let plan = MicTestDraw.plan(test: parts.test, play: parts.play)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same test and preview buttons the dictation page draws. Nothing is tested.
    private func micTestParts() -> (test: String, play: String) {
        let test = MicrophoneTester.shared.running ? "Stop" : "Idle"
        let play = DictationSettings.shared.cueStyle == .none ? "Dim" : "Ready"
        return (test, play)
    }

    private func micTestLine() -> String {
        let parts = micTestParts()
        return MicTestAsk.line(test: parts.test, play: parts.play)
    }

    /// The Fling settings buttons, or a spoken "what does the fling settings button say", say Open System Settings.
    func sayNetButtons() {
        presentNetButtons(speak: true)
    }

    func answerNetButtons(speak: Bool) -> TurnResult {
        presentNetButtons(speak: speak)
        return TurnResult(spoken: netButtonLine())
    }

    private func presentNetButtons(speak: Bool) {
        let parts = netButtonParts()
        let line = NetButtonAsk.line(page: parts.page, mac: parts.mac)
        let plan = NetButtonDraw.plan(page: parts.page, mac: parts.mac)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Open System Settings and Remove buttons the Fling page draws. Names are not spoken.
    private func netButtonParts() -> (page: String, mac: String) {
        let fling = FlingService.current
        let page = fling?.localNetworkDenied == true ? "Shown" : "Hidden"
        let mac = fling?.pairedMacs.isEmpty == false ? "Shown" : "Hidden"
        return (page, mac)
    }

    private func netButtonLine() -> String {
        let parts = netButtonParts()
        return NetButtonAsk.line(page: parts.page, mac: parts.mac)
    }

    /// The permission buttons, or a spoken "what does the permission button say", say Allow all.
    func sayPermButtons() {
        presentPermButtons(speak: true)
    }

    func answerPermButtons(speak: Bool) -> TurnResult {
        presentPermButtons(speak: speak)
        return TurnResult(spoken: permButtonLine())
    }

    private func presentPermButtons(speak: Bool) {
        let parts = permButtonParts()
        let line = PermButtonAsk.line(sweep: parts.sweep, auto: parts.auto)
        let plan = PermButtonDraw.plan(sweep: parts.sweep, auto: parts.auto)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Allow all and automation buttons the Permissions page draws. Nothing is requested.
    private func permButtonParts() -> (sweep: String, auto: String) {
        PermButtonVoice.read()
    }

    private func permButtonLine() -> String {
        let parts = permButtonParts()
        return PermButtonAsk.line(sweep: parts.sweep, auto: parts.auto)
    }

    /// The explanation playback buttons, or a spoken "what does the explanation playback button say", say Pause or Next caption.
    func sayBeatButtons() {
        presentBeatButtons(speak: true)
    }

    func answerBeatButtons(speak: Bool) -> TurnResult {
        presentBeatButtons(speak: speak)
        return TurnResult(spoken: beatButtonLine())
    }

    private func presentBeatButtons(speak: Bool) {
        let parts = beatButtonParts()
        let line = BeatButtonAsk.line(lead: parts.lead, tail: parts.tail)
        let plan = BeatButtonDraw.plan(lead: parts.lead, tail: parts.tail)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same playback buttons the explanation pane draws. Nothing is played or stopped.
    private func beatButtonParts() -> (lead: String, tail: String) {
        BeatButtonVoice.read()
    }

    private func beatButtonLine() -> String {
        let parts = beatButtonParts()
        return BeatButtonAsk.line(lead: parts.lead, tail: parts.tail)
    }

    /// The enroll button, or a spoken "what does the enroll button say", says Enroll.
    func sayEnrollButtons() {
        presentEnrollButtons(speak: true)
    }

    func answerEnrollButtons(speak: Bool) -> TurnResult {
        presentEnrollButtons(speak: speak)
        return TurnResult(spoken: enrollButtonLine())
    }

    private func presentEnrollButtons(speak: Bool) {
        let parts = enrollButtonParts()
        let line = EnrollButtonAsk.line(tap: parts.tap, drop: parts.drop)
        let plan = EnrollButtonDraw.plan(tap: parts.tap, drop: parts.drop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Enroll and Delete buttons the face presence card draws. Names are not spoken.
    private func enrollButtonParts() -> (tap: String, drop: String) {
        let controller = FacePresenceController.shared
        let tap = controller.machine.canEnroll ? "Ready" : "Dim"
        let drop = controller.faces.isEmpty ? "Hidden" : "Shown"
        return (tap, drop)
    }

    private func enrollButtonLine() -> String {
        let parts = enrollButtonParts()
        return EnrollButtonAsk.line(tap: parts.tap, drop: parts.drop)
    }

    /// The new chat Start button, or a spoken "what does the new chat start button say", says Start or Starting.
    func sayLaunchButtons() {
        presentLaunchButtons(speak: true)
    }

    func answerLaunchButtons(speak: Bool) -> TurnResult {
        presentLaunchButtons(speak: speak)
        return TurnResult(spoken: launchButtonLine())
    }

    private func presentLaunchButtons(speak: Bool) {
        let parts = launchButtonParts()
        let line = LaunchButtonAsk.line(start: parts.start, gate: parts.gate)
        let plan = LaunchButtonDraw.plan(start: parts.start, gate: parts.gate)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Start and Allow once buttons the chat page draws. Nothing is started.
    private func launchButtonParts() -> (start: String, gate: String) {
        let hub = AgentHub.shared
        let chat = ChatModel.shared
        let start: String
        if !hub.creating { start = "Hidden" }
        else if hub.launching { start = "Busy" }
        else if hub.canLaunch { start = "Ready" }
        else { start = "Dim" }
        let showHistory = UserDefaults.standard.bool(forKey: "chat.page.showHistory")
        let zeusChatHasContent = !chat.current.messages.isEmpty || chat.isSendingHere
        let isEmpty = !showHistory && !hub.creating && hub.sessions.isEmpty && !zeusChatHasContent
        let onDetail = !hub.creating && !showHistory && !isEmpty
        var gate = "Hidden"
        if onDetail, let session = hub.sessions.first(where: { $0.id == hub.selectedSession }),
           let approval = hub.notch?.model.approval,
           HubApprovalImpact.matchesSession(
               approvalSession: approval.sessionID, approvalAgent: approval.agent, approvalProject: approval.project,
               sessionID: session.id, sessionAgent: session.agent, sessionProject: session.project) {
            let impact = HubApprovalImpact.preview(tool: approval.tool, command: approval.command, input: approval.detail?.input)
            if !impact.isEmpty { gate = "Shown" }
        }
        return (start, gate)
    }

    private func launchButtonLine() -> String {
        let parts = launchButtonParts()
        return LaunchButtonAsk.line(start: parts.start, gate: parts.gate)
    }

    /// The Mac voice buttons, or a spoken "what does the mac voice button say", say Open Spoken Content and Dismiss.
    func sayHintButtons() {
        presentHintButtons(speak: true)
    }

    func answerHintButtons(speak: Bool) -> TurnResult {
        presentHintButtons(speak: speak)
        return TurnResult(spoken: hintButtonLine())
    }

    private func presentHintButtons(speak: Bool) {
        let parts = hintButtonParts()
        let line = HintButtonAsk.line(need: parts.need, note: parts.note)
        let plan = HintButtonDraw.plan(need: parts.need, note: parts.note)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Open Spoken Content and Dismiss buttons the voice page draws. Nothing is opened.
    private func hintButtonParts() -> (need: String, note: String) {
        let need = ZeusVoiceCards.macVoiceHintNeeded ? "Yes" : "No"
        let note = VoiceSettings.shared.macVoiceHintDismissed ? "Shut" : "Open"
        return (need, note)
    }

    private func hintButtonLine() -> String {
        let parts = hintButtonParts()
        return HintButtonAsk.line(need: parts.need, note: parts.note)
    }

    /// The sticky buttons, or a spoken "what does the sticky button say", say Edit or Preview.
    func sayStickyButtons() {
        presentStickyButtons(speak: true)
    }

    func answerStickyButtons(speak: Bool) -> TurnResult {
        presentStickyButtons(speak: speak)
        return TurnResult(spoken: stickyButtonLine())
    }

    private func presentStickyButtons(speak: Bool) {
        let parts = stickyButtonParts()
        let line = StickyButtonAsk.line(look: parts.look, place: parts.place)
        let plan = StickyButtonDraw.plan(look: parts.look, place: parts.place)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Edit and Tuck buttons the open stickies draw. A note's words are not spoken.
    private func stickyButtonParts() -> (look: String, place: String) {
        StickiesController.shared.buttonFaces()
    }

    private func stickyButtonLine() -> String {
        let parts = stickyButtonParts()
        return StickyButtonAsk.line(look: parts.look, place: parts.place)
    }

    /// The voice preview button, or a spoken "what does the voice preview button say", says Preview, Loading, or Stop.
    func sayCatalogButtons() {
        presentCatalogButtons(speak: true)
    }

    func answerCatalogButtons(speak: Bool) -> TurnResult {
        presentCatalogButtons(speak: speak)
        return TurnResult(spoken: catalogButtonLine())
    }

    private func presentCatalogButtons(speak: Bool) {
        let parts = catalogButtonParts()
        let line = CatalogButtonAsk.line(list: parts.list, hear: parts.hear)
        let plan = CatalogButtonDraw.plan(list: parts.list, hear: parts.hear)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Load voices and Preview buttons the voice page draws. Nothing is loaded or played.
    private func catalogButtonParts() -> (list: String, hear: String) {
        let voice = VoiceSettings.shared
        let preview = VoicePreviewModel.shared
        let list: String
        if !voice.elevenKeySaved { list = "Hidden" }
        else if voice.loadingLibrary { list = "Busy" }
        else if voice.library.isEmpty { list = "Load" }
        else { list = "Menu" }
        let openAI = voice.openAIKeySaved && !voice.openAIRetired()
        let gemini = voice.geminiKeySaved
        let active = (openAI && preview.isActive(.openAICompatible, voice.openAIVoice))
            || (gemini && preview.isActive(.gemini, voice.geminiVoice))
        let hear: String
        if !openAI && !gemini { hear = "Hidden" }
        else if active && preview.loading { hear = "Loading" }
        else if active { hear = "Stop" }
        else { hear = "Preview" }
        return (list, hear)
    }

    private func catalogButtonLine() -> String {
        let parts = catalogButtonParts()
        return CatalogButtonAsk.line(list: parts.list, hear: parts.hear)
    }

    /// The explanation retry buttons, or a spoken "what does the explanation retry button say", say Retry opening or Retry save.
    func sayRetryButtons() {
        presentRetryButtons(speak: true)
    }

    func answerRetryButtons(speak: Bool) -> TurnResult {
        presentRetryButtons(speak: speak)
        return TurnResult(spoken: retryButtonLine())
    }

    private func presentRetryButtons(speak: Bool) {
        let parts = retryButtonParts()
        let line = RetryButtonAsk.line(open: parts.open, save: parts.save)
        let plan = RetryButtonDraw.plan(open: parts.open, save: parts.save)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Retry opening and Retry save buttons the explanation pane draws. Nothing is opened.
    private func retryButtonParts() -> (open: String, save: String) {
        RetryButtonVoice.read()
    }

    private func retryButtonLine() -> String {
        let parts = retryButtonParts()
        return RetryButtonAsk.line(open: parts.open, save: parts.save)
    }

    /// The routine buttons, or a spoken "what does the routine button say", say Run Now or Running.
    func sayRunButtons() {
        presentRunButtons(speak: true)
    }

    func answerRunButtons(speak: Bool) -> TurnResult {
        presentRunButtons(speak: speak)
        return TurnResult(spoken: runButtonLine())
    }

    private func presentRunButtons(speak: Bool) {
        let parts = runButtonParts()
        let line = RunButtonAsk.line(run: parts.run, card: parts.card)
        let plan = RunButtonDraw.plan(run: parts.run, card: parts.card)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Run Now and result-card buttons the routines page draws. Nothing is run.
    private func runButtonParts() -> (run: String, card: String) {
        RoutineRunner.shared.buttonFaces()
    }

    private func runButtonLine() -> String {
        let parts = runButtonParts()
        return RunButtonAsk.line(run: parts.run, card: parts.card)
    }

    /// The meeting end buttons, or a spoken "what does the meeting end button say", say End meeting now or Open notes.
    func sayMeetButtons() {
        presentMeetButtons(speak: true)
    }

    func answerMeetButtons(speak: Bool) -> TurnResult {
        presentMeetButtons(speak: speak)
        return TurnResult(spoken: meetButtonLine())
    }

    private func presentMeetButtons(speak: Bool) {
        let parts = meetButtonParts()
        let line = MeetButtonAsk.line(end: parts.end, other: parts.other)
        let plan = MeetButtonDraw.plan(end: parts.end, other: parts.other)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same buttons the meeting window draws. Nothing is ended or saved.
    private func meetButtonParts() -> (end: String, other: String) {
        guard ScribeEndWindow.shared.panel?.isVisible == true else { return ("Hidden", "Hidden") }
        let scribe = ScribeController.shared
        switch scribe.phase {
        case .recording where scribe.endSuggested:
            return ("Ready", "Keep")
        case .ending:
            return (scribe.endStopRequested ? "Dim" : "Ready", "Keep")
        case .processing where scribe.completionSaveIssue != nil:
            return ("Hidden", "Retry")
        case .complete:
            return ("Hidden", "Notes")
        default:
            return ("Hidden", "Hidden")
        }
    }

    private func meetButtonLine() -> String {
        let parts = meetButtonParts()
        return MeetButtonAsk.line(end: parts.end, other: parts.other)
    }

    /// The equaliser row buttons, or a spoken "what does the equaliser row button say", say Reset to flat and Forget this app.
    func sayFlatButtons() {
        presentFlatButtons(speak: true)
    }

    func answerFlatButtons(speak: Bool) -> TurnResult {
        presentFlatButtons(speak: speak)
        return TurnResult(spoken: flatButtonLine())
    }

    private func presentFlatButtons(speak: Bool) {
        let parts = flatButtonParts()
        let line = FlatButtonAsk.line(row: parts.row, stop: parts.stop)
        let plan = FlatButtonDraw.plan(row: parts.row, stop: parts.stop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Reset to flat, Forget, and Try again buttons the equaliser card draws. Nothing is tapped.
    private func flatButtonParts() -> (row: String, stop: String) {
        let row = FlatButtonVoice.openID == nil ? "Hidden" : "Shown"
        let word = BandStopVoice.snapshot().word
        let stop = (word == "Again" || word == "Both") ? word : "Hidden"
        return (row, stop)
    }

    private func flatButtonLine() -> String {
        let parts = flatButtonParts()
        return FlatButtonAsk.line(row: parts.row, stop: parts.stop)
    }

    /// The research button, or a spoken "what does the research button say", says Choose or Default.
    func sayFolderButtons() {
        presentFolderButtons(speak: true)
    }

    func answerFolderButtons(speak: Bool) -> TurnResult {
        presentFolderButtons(speak: speak)
        return TurnResult(spoken: folderButtonLine())
    }

    private func presentFolderButtons(speak: Bool) {
        let parts = folderButtonParts()
        let line = FolderButtonAsk.line(save: parts.save, allow: parts.allow)
        let plan = FolderButtonDraw.plan(save: parts.save, allow: parts.allow)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Choose, Default, and Allow buttons the features page draws. Nothing is chosen.
    private func folderButtonParts() -> (save: String, allow: String) {
        let store = SettingsStore.shared
        let save = store.string("research.folder").isEmpty ? "Only" : "Both"
        let block = store.autoStartBlock()
        let allow = (block == .microphoneNotAsked || block == .microphoneDenied) ? "Shown" : "Hidden"
        return (save, allow)
    }

    private func folderButtonLine() -> String {
        let parts = folderButtonParts()
        return FolderButtonAsk.line(save: parts.save, allow: parts.allow)
    }

    /// The dictation history buttons, or a spoken "what does the dictation history button say", say Save Correction or Reprocess.
    func sayHistButtons() {
        presentHistButtons(speak: true)
    }

    func answerHistButtons(speak: Bool) -> TurnResult {
        presentHistButtons(speak: speak)
        return TurnResult(spoken: histButtonLine())
    }

    private func presentHistButtons(speak: Bool) {
        let parts = histButtonParts()
        let line = HistButtonAsk.line(save: parts.save, work: parts.work)
        let plan = HistButtonDraw.plan(save: parts.save, work: parts.work)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Save Correction and Reprocess buttons the history window draws. Nothing is saved.
    private func histButtonParts() -> (save: String, work: String) {
        DictationHistoryWindow.shared.buttonFaces()
    }

    private func histButtonLine() -> String {
        let parts = histButtonParts()
        return HistButtonAsk.line(save: parts.save, work: parts.work)
    }

    /// The Recordly source buttons, or a spoken "what does the recordly source button say", say Display, Window, or Load windows.
    func sayWindowButtons() {
        presentWindowButtons(speak: true)
    }

    func answerWindowButtons(speak: Bool) -> TurnResult {
        presentWindowButtons(speak: speak)
        return TurnResult(spoken: windowButtonLine())
    }

    private func presentWindowButtons(speak: Bool) {
        let parts = windowButtonParts()
        let line = WindowButtonAsk.line(pick: parts.pick, list: parts.list)
        let plan = WindowButtonDraw.plan(pick: parts.pick, list: parts.list)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same source and window-list buttons the capture screen draws. Nothing is listed.
    private func windowButtonParts() -> (pick: String, list: String) {
        let recordly = RecordlyController.shared
        let editor: Bool
        if case .editor = recordly.phase { editor = true } else { editor = false }
        if editor || WindowButtonVoice.detailOpen { return ("Away", "Hidden") }
        let pick = recordly.canChooseSource ? "Ready" : "Dim"
        guard recordly.sourceKind == .window else { return (pick, "Hidden") }
        let list: String
        switch recordly.pickerState {
        case .notLoaded: list = "Load"
        case .loading: list = "Cancel"
        case .denied: list = recordly.screenRecordingGranted ? "Check" : "Hidden"
        case .failed: list = "Refresh"
        case .loaded, .stale: list = recordly.canChooseSource ? "Refresh" : "Dim"
        }
        return (pick, list)
    }

    private func windowButtonLine() -> String {
        let parts = windowButtonParts()
        return WindowButtonAsk.line(pick: parts.pick, list: parts.list)
    }

    /// The saved clip buttons, or a spoken "what does the saved clip button say", say Open or Edit.
    func sayClipButtons() {
        presentClipButtons(speak: true)
    }

    func answerClipButtons(speak: Bool) -> TurnResult {
        presentClipButtons(speak: speak)
        return TurnResult(spoken: clipButtonLine())
    }

    private func presentClipButtons(speak: Bool) {
        let parts = clipButtonParts()
        let line = ClipButtonAsk.line(open: parts.open, edit: parts.edit)
        let plan = ClipButtonDraw.plan(open: parts.open, edit: parts.edit)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Open and Edit buttons the saved clip draws. Nothing is opened.
    private func clipButtonParts() -> (open: String, edit: String) {
        let recordly = RecordlyController.shared
        let editor: Bool
        if case .editor = recordly.phase { editor = true } else { editor = false }
        guard editor, recordly.lastMediaURL != nil else { return ("Hidden", "Hidden") }
        return ("Shown", ClipButtonVoice.editing ? "Done" : "Edit")
    }

    private func clipButtonLine() -> String {
        let parts = clipButtonParts()
        return ClipButtonAsk.line(open: parts.open, edit: parts.edit)
    }

    /// The AirDrop button, or a spoken "what does the airdrop button say", says Allow or Open System Settings.
    func sayDropButtons() {
        presentDropButtons(speak: true)
    }

    func answerDropButtons(speak: Bool) -> TurnResult {
        presentDropButtons(speak: speak)
        return TurnResult(spoken: dropButtonLine())
    }

    private func presentDropButtons(speak: Bool) {
        let parts = dropButtonParts()
        let line = DropButtonAsk.line(air: parts.air, shot: parts.shot)
        let plan = DropButtonDraw.plan(air: parts.air, shot: parts.shot)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same AirDrop and screenshot buttons the lights card draws. Nothing is requested.
    private func dropButtonParts() -> (air: String, shot: String) {
        func face(_ status: FolderAccess.Status) -> String {
            switch status {
            case .granted: "Hidden"
            case .notDetermined: "Allow"
            case .denied: "Settings"
            }
        }
        return (face(FolderAccess.status(for: .downloads)), face(FolderAccess.status(for: .desktop)))
    }

    private func dropButtonLine() -> String {
        let parts = dropButtonParts()
        return DropButtonAsk.line(air: parts.air, shot: parts.shot)
    }

    /// The Beamer card, or a spoken "what does the beamer card button say", says Install, Start, or Machines panel.
    func sayBeamButtons() {
        presentBeamButtons(speak: true)
    }

    func answerBeamButtons(speak: Bool) -> TurnResult {
        presentBeamButtons(speak: speak)
        return TurnResult(spoken: beamButtonLine())
    }

    private func presentBeamButtons(speak: Bool) {
        let parts = beamButtonParts()
        let line = BeamButtonAsk.line(lead: parts.lead, swap: parts.swap)
        let plan = BeamButtonDraw.plan(lead: parts.lead, swap: parts.swap)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Beamer card buttons the settings page draws. Nothing is installed or started.
    private func beamButtonParts() -> (lead: String, swap: String) {
        let beamer = BeamerModel.shared
        let status = beamer.status
        let busy = beamer.busy
        let current = status.link.machine
        let eligible = status.availability == .ready && status.machines.contains { $0.inUse && $0.name != current }
        let lead: String
        switch status.availability {
        case .notInstalled: lead = busy ? "Soft" : "Install"
        case .notRunning: lead = busy ? "Held" : "Start"
        case .needsPermission: lead = busy ? "Wait" : "Ask"
        case .ready: lead = busy ? "Quiet" : "Panel"
        }
        let swap: String
        if !eligible { swap = "Hidden" }
        else if busy { swap = "Dim" }
        else { swap = "Shown" }
        return (lead, swap)
    }

    private func beamButtonLine() -> String {
        let parts = beamButtonParts()
        return BeamButtonAsk.line(lead: parts.lead, swap: parts.swap)
    }

    /// The alert allow button, or a spoken "what does the alert allow button say", says Allow or that it is hidden.
    func sayBellButtons() {
        presentBellButtons(speak: true)
    }

    func answerBellButtons(speak: Bool) -> TurnResult {
        presentBellButtons(speak: speak)
        return TurnResult(spoken: bellButtonLine())
    }

    private func presentBellButtons(speak: Bool) {
        let parts = bellButtonParts()
        let line = BellButtonAsk.line(note: parts.note, pane: parts.pane)
        let plan = BellButtonDraw.plan(note: parts.note, pane: parts.pane)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same notification buttons the settings rows draw. Nothing is requested.
    private func bellButtonParts() -> (note: String, pane: String) {
        BellButtonVoice.read()
    }

    private func bellButtonLine() -> String {
        let parts = bellButtonParts()
        return BellButtonAsk.line(note: parts.note, pane: parts.pane)
    }

    /// The freeze app button, or a spoken "what does the freeze app button say", says Remove or that Add is on the picker.
    func sayAppsButtons() {
        presentAppsButtons(speak: true)
    }

    func answerAppsButtons(speak: Bool) -> TurnResult {
        presentAppsButtons(speak: speak)
        return TurnResult(spoken: appsButtonLine())
    }

    private func presentAppsButtons(speak: Bool) {
        let parts = appsButtonParts()
        let line = AppsButtonAsk.line(drop: parts.drop, add: parts.add)
        let plan = AppsButtonDraw.plan(drop: parts.drop, add: parts.add)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Remove and Add buttons the freeze list draws. Nothing is added or removed.
    private func appsButtonParts() -> (drop: String, add: String) {
        let insomnia = InsomniaController.shared
        let page = InsomniaPageState.shared
        let drop = insomnia.freezeBundleIDs.isEmpty ? "Hidden" : "Remove"
        let listed = page.pickerOpen && page.running.contains { !insomnia.freezeBundleIDs.contains($0.bundleID) }
        return (drop, listed ? "Add" : "Hidden")
    }

    private func appsButtonLine() -> String {
        let parts = appsButtonParts()
        return AppsButtonAsk.line(drop: parts.drop, add: parts.add)
    }

    /// The undo button, or a spoken "what does the undo button say", says whether Undo and Redo are ready.
    func sayUndoButtons() {
        presentUndoButtons(speak: true)
    }

    func answerUndoButtons(speak: Bool) -> TurnResult {
        presentUndoButtons(speak: speak)
        return TurnResult(spoken: undoButtonLine())
    }

    private func presentUndoButtons(speak: Bool) {
        let parts = undoButtonParts()
        let line = UndoButtonAsk.line(undo: parts.undo, redo: parts.redo)
        let plan = UndoButtonDraw.plan(undo: parts.undo, redo: parts.redo)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Undo and Redo buttons the visual explanation draws. Nothing is undone.
    private func undoButtonParts() -> (undo: String, redo: String) {
        guard UndoButtonVoice.windowUp, UndoButtonVoice.pane else { return ("Hidden", "Hidden") }
        return (UndoButtonVoice.undo ? "Ready" : "Dim", UndoButtonVoice.redo ? "Ready" : "Dim")
    }

    private func undoButtonLine() -> String {
        let parts = undoButtonParts()
        return UndoButtonAsk.line(undo: parts.undo, redo: parts.redo)
    }

    /// The license card, or a spoken "what does the license card button say", says Activate a license or Use another license.
    func saySeatButtons() {
        presentSeatButtons(speak: true)
    }

    func answerSeatButtons(speak: Bool) -> TurnResult {
        presentSeatButtons(speak: speak)
        return TurnResult(spoken: seatButtonLine())
    }

    private func presentSeatButtons(speak: Bool) {
        let parts = seatButtonParts()
        let line = SeatButtonAsk.line(seat: parts.seat, key: parts.key)
        let plan = SeatButtonDraw.plan(seat: parts.seat, key: parts.key)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Activate a license and Use another license buttons the license card draws. Nothing is activated.
    private func seatButtonParts() -> (seat: String, key: String) {
        guard SeatButtonVoice.page else { return ("Away", "Away") }
        let license = LicenseManager.shared
        let shown = license.isLicensed || license.deactivationError != nil
        let seat: String
        if !shown {
            seat = "Hidden"
        } else if license.deactivationError != nil {
            seat = license.busy ? "Wait" : "Again"
        } else {
            seat = license.busy ? "Soft" : "Use"
        }
        let key: String
        if license.isLicensed {
            key = "Hidden"
        } else if license.busy || !SeatButtonVoice.keyFilled {
            key = "Dim"
        } else {
            key = "Ready"
        }
        return (seat, key)
    }

    private func seatButtonLine() -> String {
        let parts = seatButtonParts()
        return SeatButtonAsk.line(seat: parts.seat, key: parts.key)
    }

    /// The update button, or a spoken "what does the update button say", says Check now or that Dismiss is beside it.
    func sayMarkButtons() {
        presentMarkButtons(speak: true)
    }

    func answerMarkButtons(speak: Bool) -> TurnResult {
        presentMarkButtons(speak: speak)
        return TurnResult(spoken: markButtonLine())
    }

    private func presentMarkButtons(speak: Bool) {
        let parts = markButtonParts()
        let line = MarkButtonAsk.line(now: parts.now, mark: parts.mark)
        let plan = MarkButtonDraw.plan(now: parts.now, mark: parts.mark)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Check now and update buttons Settings draws. Nothing is fetched or dismissed.
    private func markButtonParts() -> (now: String, mark: String) {
        let now = (MarkButtonVoice.settingsUp && MarkButtonVoice.about) ? "Now" : "Hidden"
        let mark: String
        if MarkButtonVoice.settingsUp && MarkButtonVoice.settingsBadge {
            mark = "Page"
        } else if !MarkButtonVoice.settingsUp && MarkButtonVoice.menuShown {
            mark = "Bar"
        } else {
            mark = "Hidden"
        }
        return (now, mark)
    }

    private func markButtonLine() -> String {
        let parts = markButtonParts()
        return MarkButtonAsk.line(now: parts.now, mark: parts.mark)
    }

    /// The scene send button, or a spoken "what does the scene send button say", says whether Send is ready.
    func saySceneButtons() {
        presentSceneButtons(speak: true)
    }

    func answerSceneButtons(speak: Bool) -> TurnResult {
        presentSceneButtons(speak: speak)
        return TurnResult(spoken: sceneButtonLine())
    }

    private func presentSceneButtons(speak: Bool) {
        let parts = sceneButtonParts()
        let line = SceneButtonAsk.line(send: parts.send, snap: parts.snap)
        let plan = SceneButtonDraw.plan(send: parts.send, snap: parts.snap)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Send and Remove snapshot buttons the visual explanation draws. Nothing is sent.
    private func sceneButtonParts() -> (send: String, snap: String) {
        guard UndoButtonVoice.windowUp, UndoButtonVoice.pane else { return ("Hidden", "Hidden") }
        return (SceneButtonVoice.sendReady ? "Ready" : "Dim", SceneButtonVoice.snap ? "Shown" : "Hidden")
    }

    private func sceneButtonLine() -> String {
        let parts = sceneButtonParts()
        return SceneButtonAsk.line(send: parts.send, snap: parts.snap)
    }

    /// The name button, or a spoken "what does the name button say", says Save name or that the editor is closed.
    func sayNameButtons() {
        presentNameButtons(speak: true)
    }

    func answerNameButtons(speak: Bool) -> TurnResult {
        presentNameButtons(speak: speak)
        return TurnResult(spoken: nameButtonLine())
    }

    private func presentNameButtons(speak: Bool) {
        let parts = nameButtonParts()
        let line = NameButtonAsk.line(save: parts.save, play: parts.play)
        let plan = NameButtonDraw.plan(save: parts.save, play: parts.play)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Save name and Play 3 seconds buttons the speaker editor draws. Nothing is saved.
    private func nameButtonParts() -> (save: String, play: String) {
        guard NameButtonVoice.editing else { return ("Hidden", "Hidden") }
        return (NameButtonVoice.saveReady ? "Ready" : "Dim", NameButtonVoice.play ? "Shown" : "Hidden")
    }

    private func nameButtonLine() -> String {
        let parts = nameButtonParts()
        return NameButtonAsk.line(save: parts.save, play: parts.play)
    }

    /// The extensions button, or a spoken "what does the extensions button say", says Open extensions or Got it.
    func sayExtButtons() {
        presentExtButtons(speak: true)
    }

    func answerExtButtons(speak: Bool) -> TurnResult {
        presentExtButtons(speak: speak)
        return TurnResult(spoken: extButtonLine())
    }

    private func presentExtButtons(speak: Bool) {
        let parts = extButtonParts()
        let line = ExtButtonAsk.line(ext: parts.ext, note: parts.note)
        let plan = ExtButtonDraw.plan(ext: parts.ext, note: parts.note)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Open extensions and Got it buttons the privacy cards draw. Nothing is opened.
    private func extButtonParts() -> (ext: String, note: String) {
        let ext = SettingsStore.shared.statusOverrides[BrowserMediaFeed.statusID] != nil ? "Shown" : "Hidden"
        let note = CLIGateStore.noticePending(defaults: .standard) ? "Got" : "Hidden"
        return (ext, note)
    }

    private func extButtonLine() -> String {
        let parts = extButtonParts()
        return ExtButtonAsk.line(ext: parts.ext, note: parts.note)
    }

    /// The connection button, or a spoken "what does the connection button say", says Connect or Repair.
    func sayJoinButtons() {
        presentJoinButtons(speak: true)
    }

    func answerJoinButtons(speak: Bool) -> TurnResult {
        presentJoinButtons(speak: speak)
        return TurnResult(spoken: joinButtonLine())
    }

    private func presentJoinButtons(speak: Bool) {
        let parts = joinButtonParts()
        let line = JoinButtonAsk.line(claude: parts.claude, codex: parts.codex)
        let plan = JoinButtonDraw.plan(claude: parts.claude, codex: parts.codex)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Connect, Repair, and Check again buttons the connections card draws. Nothing is connected.
    private func joinButtonParts() -> (claude: String, codex: String) {
        JoinButtonVoice.read()
    }

    private func joinButtonLine() -> String {
        let parts = joinButtonParts()
        return JoinButtonAsk.line(claude: parts.claude, codex: parts.codex)
    }

    /// The microphone allow button, or a spoken "what does the microphone allow button say", says Allow or Open System Settings.
    func sayHearButtons() {
        presentHearButtons(speak: true)
    }

    func answerHearButtons(speak: Bool) -> TurnResult {
        presentHearButtons(speak: speak)
        return TurnResult(spoken: hearButtonLine())
    }

    private func presentHearButtons(speak: Bool) {
        let parts = hearButtonParts()
        let line = HearButtonAsk.line(mic: parts.mic, speech: parts.speech)
        let plan = HearButtonDraw.plan(mic: parts.mic, speech: parts.speech)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same microphone and speech buttons the permissions card draws. Nothing is requested.
    private func hearButtonParts() -> (mic: String, speech: String) {
        func face(_ state: PermissionState) -> String {
            switch state {
            case .authorized: "Hidden"
            case .notDetermined: "Allow"
            case .denied: "Settings"
            }
        }
        return (face(VoicePermissions.mic), face(VoicePermissions.speech))
    }

    private func hearButtonLine() -> String {
        let parts = hearButtonParts()
        return HearButtonAsk.line(mic: parts.mic, speech: parts.speech)
    }

    /// The panel chrome button, or a spoken "what does the panel chrome button say", says Connect Chrome or Show Extension.
    func sayPanelButtons() {
        presentPanelButtons(speak: true)
    }

    func answerPanelButtons(speak: Bool) -> TurnResult {
        presentPanelButtons(speak: speak)
        return TurnResult(spoken: panelButtonLine())
    }

    private func presentPanelButtons(speak: Bool) {
        let parts = panelButtonParts()
        let line = PanelButtonAsk.line(setup: parts.setup, chrome: parts.chrome)
        let plan = PanelButtonDraw.plan(setup: parts.setup, chrome: parts.chrome)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Finish Setup and Chrome buttons the menu panel draws. Nothing is connected.
    private func panelButtonParts() -> (setup: String, chrome: String) {
        PanelButtonVoice.read()
    }

    private func panelButtonLine() -> String {
        let parts = panelButtonParts()
        return PanelButtonAsk.line(setup: parts.setup, chrome: parts.chrome)
    }

    /// The add mode button, or a spoken "what does the add mode button say", says Add a mode or Remove.
    func sayAddButtons() {
        presentAddButtons(speak: true)
    }

    func answerAddButtons(speak: Bool) -> TurnResult {
        presentAddButtons(speak: speak)
        return TurnResult(spoken: addButtonLine())
    }

    private func presentAddButtons(speak: Bool) {
        let parts = addButtonParts()
        let line = AddButtonAsk.line(add: parts.add, drop: parts.drop)
        let plan = AddButtonDraw.plan(add: parts.add, drop: parts.drop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Add a mode and Remove buttons the modes card draws. Nothing is added or removed.
    private func addButtonParts() -> (add: String, drop: String) {
        let controller = DictationHub.shared.controller
        let modes = controller?.topBarModel.dictationModes ?? DictationMode.builtIns
        let built = Set(DictationMode.builtIns.map(\.key))
        let custom = modes.contains { !built.contains($0.key) }
        return (controller == nil ? "Dim" : "Ready", custom ? "Ready" : "Hidden")
    }

    private func addButtonLine() -> String {
        let parts = addButtonParts()
        return AddButtonAsk.line(add: parts.add, drop: parts.drop)
    }

    /// The meeting card button, or a spoken "what does the meeting card button say", says Join, Record, or Cancel.
    func sayCardButtons() {
        presentCardButtons(speak: true)
    }

    func answerCardButtons(speak: Bool) -> TurnResult {
        presentCardButtons(speak: speak)
        return TurnResult(spoken: cardButtonLine())
    }

    private func presentCardButtons(speak: Bool) {
        let parts = cardButtonParts()
        let line = CardButtonAsk.line(face: parts.face, more: parts.more)
        let plan = CardButtonDraw.plan(face: parts.face, more: parts.more)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same capsule the meeting card draws. Nothing is joined or recorded.
    private func cardButtonParts() -> (face: String, more: String) {
        let card = ScribeAutoStartController.shared.drawn
        let apps = card.meeting.map { ScribeJoinAppResolver.shared.apps(for: $0) } ?? []
        if ScribeMeetingCardText.canJoin(card, apps: apps) {
            return ("Join", apps.count > 1 ? "Shown" : "Hidden")
        }
        if let title = ScribeMeetingCardText.primary(card) {
            let face: String
            switch title {
            case "Allow": face = "Allow"
            case "Try again": face = "Again"
            case "Switch": face = "Switch"
            default: face = "Record"
            }
            return (face, "Hidden")
        }
        if ScribeMeetingCardText.cancel(card) != nil { return ("Cancel", "Hidden") }
        return ("Empty", "Hidden")
    }

    private func cardButtonLine() -> String {
        let parts = cardButtonParts()
        return CardButtonAsk.line(face: parts.face, more: parts.more)
    }

    /// The calendar close button, or a spoken "what does the calendar close button say", says Close or Allow Reminders.
    func saySideButtons() {
        presentSideButtons(speak: true)
    }

    func answerSideButtons(speak: Bool) -> TurnResult {
        presentSideButtons(speak: speak)
        return TurnResult(spoken: sideButtonLine())
    }

    private func presentSideButtons(speak: Bool) {
        let parts = sideButtonParts()
        let line = SideButtonAsk.line(close: parts.close, extra: parts.extra)
        let plan = SideButtonDraw.plan(close: parts.close, extra: parts.extra)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Close, Join, and Allow Reminders buttons the calendar side draws. Nothing is opened.
    private func sideButtonParts() -> (close: String, extra: String) {
        guard let bar = notch.topBar else { return ("Hidden", "Hidden") }
        if let id = bar.calendarDetailID,
           let event = bar.calendarEvents.first(where: { $0.id == id }) ?? bar.events.first(where: { $0.id == id }) {
            return ("Shown", event.meetingURL == nil ? "Hidden" : "Join")
        }
        return ("Hidden", CalendarSideRead.allowed() ? "Hidden" : "Allow")
    }

    private func sideButtonLine() -> String {
        let parts = sideButtonParts()
        return SideButtonAsk.line(close: parts.close, extra: parts.extra)
    }

    /// The confirm button, or a spoken "what does the confirm button say", says Confirm or Accept.
    func sayConfirmButtons() {
        presentConfirmButtons(speak: true)
    }

    func answerConfirmButtons(speak: Bool) -> TurnResult {
        presentConfirmButtons(speak: speak)
        return TurnResult(spoken: confirmButtonLine())
    }

    private func presentConfirmButtons(speak: Bool) {
        let parts = confirmButtonParts()
        let line = ConfirmButtonAsk.line(confirm: parts.confirm, accept: parts.accept)
        let plan = ConfirmButtonDraw.plan(confirm: parts.confirm, accept: parts.accept)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Confirm, Not them, and Accept buttons the speaker rows draw. Nothing is confirmed.
    private func confirmButtonParts() -> (confirm: String, accept: String) {
        ConfirmButtonVoice.parts
    }

    private func confirmButtonLine() -> String {
        let parts = confirmButtonParts()
        return ConfirmButtonAsk.line(confirm: parts.confirm, accept: parts.accept)
    }

    /// The take notes button, or a spoken "what does the take notes button say", says Take notes or Open Microphone settings.
    func sayNotesButtons() {
        presentNotesButtons(speak: true)
    }

    func answerNotesButtons(speak: Bool) -> TurnResult {
        presentNotesButtons(speak: speak)
        return TurnResult(spoken: notesButtonLine())
    }

    private func presentNotesButtons(speak: Bool) {
        let parts = notesButtonParts()
        let line = NotesButtonAsk.line(notes: parts.notes, mic: parts.mic)
        let plan = NotesButtonDraw.plan(notes: parts.notes, mic: parts.mic)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Take notes and Open Microphone settings buttons the idle page draws. Nothing is started.
    private func notesButtonParts() -> (notes: String, mic: String) {
        let scribe = ScribeController.shared
        let state = scribe.presentation(at: Date(), reduceMotion: true)
        guard case .idle = state, scribe.openedRecap == nil else { return ("Hidden", "Hidden") }
        let notes = ScribeUpNextModel.shared.meeting == nil ? "Hidden" : "Shown"
        let mic = ScribeAccess.read().microphone == .denied ? "Shown" : "Hidden"
        return (notes, mic)
    }

    private func notesButtonLine() -> String {
        let parts = notesButtonParts()
        return NotesButtonAsk.line(notes: parts.notes, mic: parts.mic)
    }

    /// The recordly page button, or a spoken "what does the recordly page button say", says Previous page or Next page.
    func sayPageButtons() {
        presentPageButtons(speak: true)
    }

    func answerPageButtons(speak: Bool) -> TurnResult {
        presentPageButtons(speak: speak)
        return TurnResult(spoken: pageButtonLine())
    }

    private func presentPageButtons(speak: Bool) {
        let parts = pageButtonParts()
        let line = PageButtonAsk.line(back: parts.back, next: parts.next)
        let plan = PageButtonDraw.plan(back: parts.back, next: parts.next)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Previous page and Next page buttons the window list draws. Nothing is turned.
    private func pageButtonParts() -> (back: String, next: String) {
        (PageButtonVoice.back, PageButtonVoice.next)
    }

    private func pageButtonLine() -> String {
        let parts = pageButtonParts()
        return PageButtonAsk.line(back: parts.back, next: parts.next)
    }

    /// The capture display button, or a spoken "what does the capture display button say", says Capture selected display or Copy measurements.
    func sayShotButtons() {
        presentShotButtons(speak: true)
    }

    func answerShotButtons(speak: Bool) -> TurnResult {
        presentShotButtons(speak: speak)
        return TurnResult(spoken: shotButtonLine())
    }

    private func presentShotButtons(speak: Bool) {
        let parts = shotButtonParts()
        let line = ShotButtonAsk.line(shot: parts.shot, copy: parts.copy)
        let plan = ShotButtonDraw.plan(shot: parts.shot, copy: parts.copy)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Capture selected display and Copy measurements buttons the options panel draws. Nothing is captured.
    private func shotButtonParts() -> (shot: String, copy: String) {
        guard UndoButtonVoice.windowUp, UndoButtonVoice.pane, ShotButtonVoice.options else { return ("Hidden", "Hidden") }
        let shot = ShotButtonVoice.shotReady ? "Ready" : "Dim"
        let copy = ShotButtonVoice.measures ? (ShotButtonVoice.copyReady ? "Ready" : "Dim") : "Hidden"
        return (shot, copy)
    }

    private func shotButtonLine() -> String {
        let parts = shotButtonParts()
        return ShotButtonAsk.line(shot: parts.shot, copy: parts.copy)
    }

    /// The memory window button, or a spoken "what does the memory window button say", says Clear search or With.
    func sayMemoryButtons() {
        presentMemoryButtons(speak: true)
    }

    func answerMemoryButtons(speak: Bool) -> TurnResult {
        presentMemoryButtons(speak: speak)
        return TurnResult(spoken: memoryButtonLine())
    }

    private func presentMemoryButtons(speak: Bool) {
        let parts = memoryButtonParts()
        let line = MemoryButtonAsk.line(clear: parts.clear, with: parts.with)
        let plan = MemoryButtonDraw.plan(clear: parts.clear, with: parts.with)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Clear search and With buttons the memory window draws. Nothing is opened or filtered.
    private func memoryButtonParts() -> (clear: String, with: String) {
        guard MemoryButtonVoice.windowUp else { return ("Away", "Away") }
        return (MemoryButtonVoice.clear ? "Shown" : "Hidden", MemoryButtonVoice.withMenu ? "Shown" : "Hidden")
    }

    private func memoryButtonLine() -> String {
        let parts = memoryButtonParts()
        return MemoryButtonAsk.line(clear: parts.clear, with: parts.with)
    }

    /// The transcript block button, or a spoken "what does the transcript block button say", says Reassign this block to or Assign selected words to.
    func sayBlockButtons() {
        presentBlockButtons(speak: true)
    }

    func answerBlockButtons(speak: Bool) -> TurnResult {
        presentBlockButtons(speak: speak)
        return TurnResult(spoken: blockButtonLine())
    }

    private func presentBlockButtons(speak: Bool) {
        let parts = blockButtonParts()
        let line = BlockButtonAsk.line(reassign: parts.reassign, words: parts.words)
        let plan = BlockButtonDraw.plan(reassign: parts.reassign, words: parts.words)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Reassign and Assign buttons the transcript blocks draw. Nothing is reassigned.
    private func blockButtonParts() -> (reassign: String, words: String) {
        BlockButtonVoice.parts
    }

    private func blockButtonLine() -> String {
        let parts = blockButtonParts()
        return BlockButtonAsk.line(reassign: parts.reassign, words: parts.words)
    }

    /// The camera allow button, or a spoken "what does the camera allow button say", says Allow or Open System Settings.
    func sayCamButtons() {
        presentCamButtons(speak: true)
    }

    func answerCamButtons(speak: Bool) -> TurnResult {
        presentCamButtons(speak: speak)
        return TurnResult(spoken: camButtonLine())
    }

    private func presentCamButtons(speak: Bool) {
        let parts = camButtonParts()
        let line = CamButtonAsk.line(camera: parts.camera, screen: parts.screen)
        let plan = CamButtonDraw.plan(camera: parts.camera, screen: parts.screen)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same camera and screen-recording buttons the permissions card draws. Nothing is requested.
    private func camButtonParts() -> (camera: String, screen: String) {
        CamButtonVoice.read()
    }

    private func camButtonLine() -> String {
        let parts = camButtonParts()
        return CamButtonAsk.line(camera: parts.camera, screen: parts.screen)
    }

    /// The add event button, or a spoken "what does the add event button say", says Add or Open Settings.
    func sayEventButtons() {
        presentEventButtons(speak: true)
    }

    func answerEventButtons(speak: Bool) -> TurnResult {
        presentEventButtons(speak: speak)
        return TurnResult(spoken: eventButtonLine())
    }

    private func presentEventButtons(speak: Bool) {
        let parts = eventButtonParts()
        let line = EventButtonAsk.line(add: parts.add, side: parts.side)
        let plan = EventButtonDraw.plan(add: parts.add, side: parts.side)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Add button and month arrows the calendar page draws. Nothing is added.
    private func eventButtonParts() -> (add: String, side: String) {
        guard let bar = notch.topBar else { return ("Away", "Away") }
        let add = bar.quickAddText.trimmingCharacters(in: .whitespaces).isEmpty ? "Dim" : "Ready"
        let side = bar.calendarAccess == .denied ? "Settings" : "Month"
        return (add, side)
    }

    private func eventButtonLine() -> String {
        let parts = eventButtonParts()
        return EventButtonAsk.line(add: parts.add, side: parts.side)
    }

    /// The assign button, or a spoken "what does the assign button say", says Assign.
    func sayAssignButtons() {
        presentAssignButtons(speak: true)
    }

    func answerAssignButtons(speak: Bool) -> TurnResult {
        presentAssignButtons(speak: speak)
        return TurnResult(spoken: assignButtonLine())
    }

    private func presentAssignButtons(speak: Bool) {
        let parts = assignButtonParts()
        let line = AssignButtonAsk.line(tap: parts.tap, list: parts.list)
        let plan = AssignButtonDraw.plan(tap: parts.tap, list: parts.list)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Assign button the name picker draws. Nothing is assigned.
    private func assignButtonParts() -> (tap: String, list: String) {
        AssignButtonVoice.parts
    }

    private func assignButtonLine() -> String {
        let parts = assignButtonParts()
        return AssignButtonAsk.line(tap: parts.tap, list: parts.list)
    }

    /// The tab move button, or a spoken "what does the tab move button say", says Move earlier or Move later.
    func sayTabButtons() {
        presentTabButtons(speak: true)
    }

    func answerTabButtons(speak: Bool) -> TurnResult {
        presentTabButtons(speak: speak)
        return TurnResult(spoken: tabButtonLine())
    }

    private func presentTabButtons(speak: Bool) {
        let parts = tabButtonParts()
        let line = TabButtonAsk.line(move: parts.move, wait: parts.wait)
        let plan = TabButtonDraw.plan(move: parts.move, wait: parts.wait)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Move earlier, Move later, and waiting switches the tab card draws. Nothing is moved.
    private func tabButtonParts() -> (move: String, wait: String) {
        guard TabButtonVoice.onPage else { return ("Away", "Away") }
        return (TabButtonVoice.move, TabButtonVoice.wait)
    }

    private func tabButtonLine() -> String {
        let parts = tabButtonParts()
        return TabButtonAsk.line(move: parts.move, wait: parts.wait)
    }

    /// The explanation prompt button, or a spoken "what does the explanation prompt button say", says Explain a feedback loop or Cancel.
    func sayLoopButtons() {
        presentLoopButtons(speak: true)
    }

    func answerLoopButtons(speak: Bool) -> TurnResult {
        presentLoopButtons(speak: speak)
        return TurnResult(spoken: loopButtonLine())
    }

    private func presentLoopButtons(speak: Bool) {
        let parts = loopButtonParts()
        let line = LoopButtonAsk.line(loop: parts.loop, cancel: parts.cancel)
        let plan = LoopButtonDraw.plan(loop: parts.loop, cancel: parts.cancel)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same empty-scene prompts and Cancel the explanation pane draws. Nothing is typed.
    private func loopButtonParts() -> (loop: String, cancel: String) {
        guard UndoButtonVoice.windowUp, UndoButtonVoice.pane else { return ("Away", "Away") }
        return (LoopButtonVoice.prompts ? "Shown" : "Hidden", LoopButtonVoice.cancel ? "Shown" : "Hidden")
    }

    private func loopButtonLine() -> String {
        let parts = loopButtonParts()
        return LoopButtonAsk.line(loop: parts.loop, cancel: parts.cancel)
    }

    /// The teach button, or a spoken "what does the teach button say", says Copy or Add to Vocabulary.
    func sayTeachButtons() {
        presentTeachButtons(speak: true)
    }

    func answerTeachButtons(speak: Bool) -> TurnResult {
        presentTeachButtons(speak: speak)
        return TurnResult(spoken: teachButtonLine())
    }

    private func presentTeachButtons(speak: Bool) {
        let parts = teachButtonParts()
        let line = TeachButtonAsk.line(copy: parts.copy, teach: parts.teach)
        let plan = TeachButtonDraw.plan(copy: parts.copy, teach: parts.teach)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Copy and Add to Vocabulary buttons the history window draws. Nothing is copied.
    private func teachButtonParts() -> (copy: String, teach: String) {
        TeachButtonVoice.read()
    }

    private func teachButtonLine() -> String {
        let parts = teachButtonParts()
        return TeachButtonAsk.line(copy: parts.copy, teach: parts.teach)
    }

    /// The keep saved button, or a spoken "what does the keep saved button say", says Keep saved or Retry save.
    func sayKeepButtons() {
        presentKeepButtons(speak: true)
    }

    func answerKeepButtons(speak: Bool) -> TurnResult {
        presentKeepButtons(speak: speak)
        return TurnResult(spoken: keepButtonLine())
    }

    private func presentKeepButtons(speak: Bool) {
        let parts = keepButtonParts()
        let line = KeepButtonAsk.line(keep: parts.keep, retry: parts.retry)
        let plan = KeepButtonDraw.plan(keep: parts.keep, retry: parts.retry)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Keep saved and Retry save buttons the editor draws. Nothing is discarded.
    private func keepButtonParts() -> (keep: String, retry: String) {
        let recordly = RecordlyController.shared
        guard case .editor = recordly.phase else { return ("Away", "Away") }
        if recordly.isConfirmingNew { return ("Shown", "Hidden") }
        let retry = recordly.checkpointWarning == nil ? "Hidden" : "Shown"
        return ("Hidden", retry)
    }

    private func keepButtonLine() -> String {
        let parts = keepButtonParts()
        return KeepButtonAsk.line(keep: parts.keep, retry: parts.retry)
    }

    /// The diagnostics log button, or a spoken "what does the diagnostics log button say", says Copy log or Show in Finder.
    func sayLogButtons() {
        presentLogButtons(speak: true)
    }

    func answerLogButtons(speak: Bool) -> TurnResult {
        presentLogButtons(speak: speak)
        return TurnResult(spoken: logButtonLine())
    }

    private func presentLogButtons(speak: Bool) {
        let parts = logButtonParts()
        let line = LogButtonAsk.line(card: parts.card, finder: parts.finder)
        let plan = LogButtonDraw.plan(card: parts.card, finder: parts.finder)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Copy log and Show in Finder buttons the logs card draws. Nothing is copied.
    private func logButtonParts() -> (card: String, finder: String) {
        guard LogButtonVoice.onPage else { return ("Away", "Hidden") }
        return ("Here", LogButtonVoice.finder ? "Shown" : "Hidden")
    }

    private func logButtonLine() -> String {
        let parts = logButtonParts()
        return LogButtonAsk.line(card: parts.card, finder: parts.finder)
    }

    /// The today button, or a spoken "what does the today button say", says Mark done or Open Permissions.
    func sayDayButtons() {
        presentDayButtons(speak: true)
    }

    func answerDayButtons(speak: Bool) -> TurnResult {
        presentDayButtons(speak: speak)
        return TurnResult(spoken: dayButtonLine())
    }

    private func presentDayButtons(speak: Bool) {
        let parts = dayButtonParts()
        let line = DayButtonAsk.line(mark: parts.mark, gate: parts.gate)
        let plan = DayButtonDraw.plan(mark: parts.mark, gate: parts.gate)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Mark done and Open Permissions buttons Today draws. Nothing is checked.
    private func dayButtonParts() -> (mark: String, gate: String) {
        guard notch.model.presentation == .panel, let bar = notch.topBar, bar.selectedTab == .today else { return ("Away", "Away") }
        let events = bar.events.filter { Calendar.current.isDateInToday($0.start) }
        let day = TodoQuickAdd.dayString(Date())
        let todos = TodoController.shared.open.filter { ($0.due ?? "9999") <= day }
        let today = TodayController.shared
        let summaryEmpty = today.summary?.isEmpty ?? true
        let loading = today.scanning || (today.vault != nil && today.summary == nil)
        let empty = events.isEmpty && todos.isEmpty && summaryEmpty
        let mark = todos.isEmpty ? "Hidden" : "Shown"
        let gate = empty && !loading && bar.calendarAccess == .denied ? "Shown" : "Hidden"
        return (mark, gate)
    }

    private func dayButtonLine() -> String {
        let parts = dayButtonParts()
        return DayButtonAsk.line(mark: parts.mark, gate: parts.gate)
    }

    /// The drawn notch button, or a spoken "what does the drawn notch button say", says Calibrate, Choose displays, or Reset, Cancel, and Done.
    func sayDrawButtons() {
        presentDrawButtons(speak: true)
    }

    func answerDrawButtons(speak: Bool) -> TurnResult {
        presentDrawButtons(speak: speak)
        return TurnResult(spoken: drawButtonLine())
    }

    private func presentDrawButtons(speak: Bool) {
        let parts = drawButtonParts()
        let line = DrawButtonAsk.line(face: parts.face, adjust: parts.adjust)
        let plan = DrawButtonDraw.plan(face: parts.face, adjust: parts.adjust)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Calibrate, Choose displays, and calibration buttons the card draws. Nothing is calibrated.
    private func drawButtonParts() -> (face: String, adjust: String) {
        guard DrawButtonVoice.onPage else { return ("Away", "Away") }
        return (DrawButtonVoice.face, DrawButtonVoice.adjust)
    }

    private func drawButtonLine() -> String {
        let parts = drawButtonParts()
        return DrawButtonAsk.line(face: parts.face, adjust: parts.adjust)
    }

    /// The Jev button, or a spoken "what does the jev button say", says Confirm no charge or Try with Jev.
    func sayJevButtons() {
        presentJevButtons(speak: true)
    }

    func answerJevButtons(speak: Bool) -> TurnResult {
        presentJevButtons(speak: speak)
        return TurnResult(spoken: jevButtonLine())
    }

    private func presentJevButtons(speak: Bool) {
        let parts = jevButtonParts()
        let line = JevButtonAsk.line(pause: parts.pause, trial: parts.trial)
        let plan = JevButtonDraw.plan(pause: parts.pause, trial: parts.trial)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Confirm no charge and Try with Jev buttons the Engine page draws. Nothing is billed.
    private func jevButtonParts() -> (pause: String, trial: String) {
        guard JevButtonVoice.onPage else { return ("Away", "Away") }
        return (JevButtonVoice.pause, JevButtonVoice.trial)
    }

    private func jevButtonLine() -> String {
        let parts = jevButtonParts()
        return JevButtonAsk.line(pause: parts.pause, trial: parts.trial)
    }

    /// The about you button, or a spoken "what does the about you button say", says the footer for this step.
    func sayYouButtons() {
        presentYouButtons(speak: true)
    }

    func answerYouButtons(speak: Bool) -> TurnResult {
        presentYouButtons(speak: speak)
        return TurnResult(spoken: youButtonLine())
    }

    private func presentYouButtons(speak: Bool) {
        let parts = youButtonParts()
        let line = YouButtonAsk.line(face: parts.face, back: parts.back)
        let plan = YouButtonDraw.plan(face: parts.face, back: parts.back)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same footer the About You window draws. Nothing is saved.
    private func youButtonParts() -> (face: String, back: String) {
        AboutYouWindow.shared.buttonFaces()
    }

    private func youButtonLine() -> String {
        let parts = youButtonParts()
        return YouButtonAsk.line(face: parts.face, back: parts.back)
    }

    /// The speaker model button, or a spoken "what does the speaker model button say", says Download, Cancel, or Try again.
    func sayModelButtons() {
        presentModelButtons(speak: true)
    }

    func answerModelButtons(speak: Bool) -> TurnResult {
        presentModelButtons(speak: speak)
        return TurnResult(spoken: modelButtonLine())
    }

    private func presentModelButtons(speak: Bool) {
        let parts = modelButtonParts()
        let line = ModelButtonAsk.line(apart: parts.apart, live: parts.live)
        let plan = ModelButtonDraw.plan(apart: parts.apart, live: parts.live)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Download, Cancel, and Try again buttons the speaker card draws. Nothing is downloaded.
    private func modelButtonParts() -> (apart: String, live: String) {
        guard ModelButtonVoice.onPage else { return ("Away", "Away") }
        return (ModelButtonVoice.apart, ModelButtonVoice.live)
    }

    private func modelButtonLine() -> String {
        let parts = modelButtonParts()
        return ModelButtonAsk.line(apart: parts.apart, live: parts.live)
    }

    /// The keep awake button, or a spoken "what does the keep awake button say", says +15 min or End now.
    func sayWakeButtons() {
        presentWakeButtons(speak: true)
    }

    func answerWakeButtons(speak: Bool) -> TurnResult {
        presentWakeButtons(speak: speak)
        return TurnResult(spoken: wakeButtonLine())
    }

    private func presentWakeButtons(speak: Bool) {
        let parts = wakeButtonParts()
        let line = WakeButtonAsk.line(plus: parts.plus, end: parts.end)
        let plan = WakeButtonDraw.plan(plus: parts.plus, end: parts.end)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same +15 min and End now buttons the keep-awake settings page draws. Nothing is started.
    private func wakeButtonParts() -> (plus: String, end: String) {
        guard WakeButtonVoice.onPage else { return ("Away", "Away") }
        return (WakeButtonVoice.plus, WakeButtonVoice.end)
    }

    private func wakeButtonLine() -> String {
        let parts = wakeButtonParts()
        return WakeButtonAsk.line(plus: parts.plus, end: parts.end)
    }

    /// The saved voice button, or a spoken "what does the saved voice button say", says Delete all or Keep.
    func sayWipeButtons() {
        presentWipeButtons(speak: true)
    }

    func answerWipeButtons(speak: Bool) -> TurnResult {
        presentWipeButtons(speak: speak)
        return TurnResult(spoken: wipeButtonLine())
    }

    private func presentWipeButtons(speak: Bool) {
        let parts = wipeButtonParts()
        let line = WipeButtonAsk.line(wipe: parts.wipe, keep: parts.keep)
        let plan = WipeButtonDraw.plan(wipe: parts.wipe, keep: parts.keep)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Delete all and Keep buttons the saved-voices row draws. Nothing is deleted.
    private func wipeButtonParts() -> (wipe: String, keep: String) {
        guard WipeButtonVoice.onPage else { return ("Away", "Away") }
        return (WipeButtonVoice.wipe, WipeButtonVoice.keep)
    }

    private func wipeButtonLine() -> String {
        let parts = wipeButtonParts()
        return WipeButtonAsk.line(wipe: parts.wipe, keep: parts.keep)
    }

    /// The Jev key button, or a spoken "what does the jev key button say", says Save key or Remove.
    func sayJevKeyButtons() {
        presentJevKeyButtons(speak: true)
    }

    func answerJevKeyButtons(speak: Bool) -> TurnResult {
        presentJevKeyButtons(speak: speak)
        return TurnResult(spoken: jevKeyLine())
    }

    private func presentJevKeyButtons(speak: Bool) {
        let parts = jevKeyParts()
        let line = JevKeyAsk.line(save: parts.save, drop: parts.drop)
        let plan = JevKeyDraw.plan(save: parts.save, drop: parts.drop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Save key and Remove buttons the Engine key row draws. The key stays unread.
    private func jevKeyParts() -> (save: String, drop: String) {
        guard JevKeyVoice.onPage else { return ("Away", "Away") }
        return (JevKeyVoice.save, JevKeyVoice.drop)
    }

    private func jevKeyLine() -> String {
        let parts = jevKeyParts()
        return JevKeyAsk.line(save: parts.save, drop: parts.drop)
    }

    /// The vault button, or a spoken "what does the vault button say", says Choose or Disconnect.
    func sayVaultButtons() {
        presentVaultButtons(speak: true)
    }

    func answerVaultButtons(speak: Bool) -> TurnResult {
        presentVaultButtons(speak: speak)
        return TurnResult(spoken: vaultButtonLine())
    }

    private func presentVaultButtons(speak: Bool) {
        let parts = vaultButtonParts()
        let line = VaultButtonAsk.line(pick: parts.pick, drop: parts.drop)
        let plan = VaultButtonDraw.plan(pick: parts.pick, drop: parts.drop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Choose and Disconnect buttons the second-brain page draws. Nothing is connected.
    private func vaultButtonParts() -> (pick: String, drop: String) {
        guard VaultButtonVoice.onPage else { return ("Away", "Away") }
        return (VaultButtonVoice.pick, VaultButtonVoice.drop)
    }

    private func vaultButtonLine() -> String {
        let parts = vaultButtonParts()
        return VaultButtonAsk.line(pick: parts.pick, drop: parts.drop)
    }

    /// The limit button, or a spoken "what does the limit button say", says Set limit or Remove.
    func sayLimitButtons() {
        presentLimitButtons(speak: true)
    }

    func answerLimitButtons(speak: Bool) -> TurnResult {
        presentLimitButtons(speak: speak)
        return TurnResult(spoken: limitButtonLine())
    }

    private func presentLimitButtons(speak: Bool) {
        let parts = limitButtonParts()
        let line = LimitButtonAsk.line(set: parts.set, drop: parts.drop)
        let plan = LimitButtonDraw.plan(set: parts.set, drop: parts.drop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Set limit and Remove buttons the monthly-limit row draws. The amount stays unread.
    private func limitButtonParts() -> (set: String, drop: String) {
        guard LimitButtonVoice.onPage else { return ("Away", "Away") }
        return (LimitButtonVoice.set, LimitButtonVoice.drop)
    }

    private func limitButtonLine() -> String {
        let parts = limitButtonParts()
        return LimitButtonAsk.line(set: parts.set, drop: parts.drop)
    }

    /// The chime button, or a spoken "what does the chime button say", says Play, Choose sound, or Use default.
    func sayChimeButtons() {
        presentChimeButtons(speak: true)
    }

    func answerChimeButtons(speak: Bool) -> TurnResult {
        presentChimeButtons(speak: speak)
        return TurnResult(spoken: chimeButtonLine())
    }

    private func presentChimeButtons(speak: Bool) {
        let parts = chimeButtonParts()
        let line = ChimeButtonAsk.line(lock: parts.lock, wake: parts.wake)
        let plan = ChimeButtonDraw.plan(lock: parts.lock, wake: parts.wake)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Play, Choose sound, and Use default buttons the lock and wake rows draw. Nothing is played.
    private func chimeButtonParts() -> (lock: String, wake: String) {
        guard ChimeButtonVoice.onPage else { return ("Away", "Away") }
        return (ChimeButtonVoice.lock, ChimeButtonVoice.wake)
    }

    private func chimeButtonLine() -> String {
        let parts = chimeButtonParts()
        return ChimeButtonAsk.line(lock: parts.lock, wake: parts.wake)
    }

    /// The add routine button, or a spoken "what does the add routine button say", says Add Routine or Delete.
    func sayAddRoutineButtons() {
        presentAddRoutineButtons(speak: true)
    }

    func answerAddRoutineButtons(speak: Bool) -> TurnResult {
        presentAddRoutineButtons(speak: speak)
        return TurnResult(spoken: addRoutineLine())
    }

    private func presentAddRoutineButtons(speak: Bool) {
        let parts = addRoutineParts()
        let line = AddRoutineAsk.line(add: parts.add, drop: parts.drop)
        let plan = AddRoutineDraw.plan(add: parts.add, drop: parts.drop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Add Routine and Delete buttons the routines page draws. Nothing is added.
    private func addRoutineParts() -> (add: String, drop: String) {
        guard AddRoutineVoice.onPage else { return ("Away", "Away") }
        return (AddRoutineVoice.add, AddRoutineVoice.drop)
    }

    private func addRoutineLine() -> String {
        let parts = addRoutineParts()
        return AddRoutineAsk.line(add: parts.add, drop: parts.drop)
    }

    /// The use voice button, or a spoken "what does the use voice button say", says Use, Play, or Stop.
    func sayUseButtons() {
        presentUseButtons(speak: true)
    }

    func answerUseButtons(speak: Bool) -> TurnResult {
        presentUseButtons(speak: speak)
        return TurnResult(spoken: useButtonLine())
    }

    private func presentUseButtons(speak: Bool) {
        let parts = useButtonParts()
        let line = UseButtonAsk.line(use: parts.use, hear: parts.hear)
        let plan = UseButtonDraw.plan(use: parts.use, hear: parts.hear)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Use, Play, and Stop buttons a designed preview draws. Nothing is used.
    private func useButtonParts() -> (use: String, hear: String) {
        guard UseButtonVoice.onPage else { return ("Away", "Away") }
        return (UseButtonVoice.use, UseButtonVoice.hear)
    }

    private func useButtonLine() -> String {
        let parts = useButtonParts()
        return UseButtonAsk.line(use: parts.use, hear: parts.hear)
    }

    /// The prompter size button, or a spoken "what does the prompter size button say", says Smaller text or Faster.
    func saySizeButtons() {
        presentSizeButtons(speak: true)
    }

    func answerSizeButtons(speak: Bool) -> TurnResult {
        presentSizeButtons(speak: speak)
        return TurnResult(spoken: sizeButtonLine())
    }

    private func presentSizeButtons(speak: Bool) {
        let parts = sizeButtonParts()
        let line = SizeButtonAsk.line(text: parts.text, speed: parts.speed)
        let plan = SizeButtonDraw.plan(text: parts.text, speed: parts.speed)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Smaller text, Larger text, Slower, and Faster buttons the prompter window draws. Nothing is resized.
    private func sizeButtonParts() -> (text: String, speed: String) {
        guard SizeButtonVoice.onPage else { return ("Away", "Away") }
        return (SizeButtonVoice.text, SizeButtonVoice.speed)
    }

    private func sizeButtonLine() -> String {
        let parts = sizeButtonParts()
        return SizeButtonAsk.line(text: parts.text, speed: parts.speed)
    }

    /// The new sticky button, or a spoken "what does the new sticky button say", says New sticky in Settings or on a note.
    func sayNoteButtons() {
        presentNoteButtons(speak: true)
    }

    func answerNoteButtons(speak: Bool) -> TurnResult {
        presentNoteButtons(speak: speak)
        return TurnResult(spoken: noteButtonLine())
    }

    private func presentNoteButtons(speak: Bool) {
        let parts = noteButtonParts()
        let line = NoteButtonAsk.line(page: parts.page, note: parts.note)
        let plan = NoteButtonDraw.plan(page: parts.page, note: parts.note)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Settings New sticky, and New sticky, Delete, and Save to brain on an open note. Nothing is created.
    private func noteButtonParts() -> (page: String, note: String) {
        let page = NoteButtonVoice.onPage ? "Shown" : "Hidden"
        let note = StickiesController.shared.buttonFaces().look == "Away" ? "Hidden" : "Shown"
        return (page, note)
    }

    private func noteButtonLine() -> String {
        let parts = noteButtonParts()
        return NoteButtonAsk.line(page: parts.page, note: parts.note)
    }

    /// The about page button, or a spoken "what does the about page button say", says Show or Done.
    func sayAboutButtons() {
        presentAboutButtons(speak: true)
    }

    func answerAboutButtons(speak: Bool) -> TurnResult {
        presentAboutButtons(speak: speak)
        return TurnResult(spoken: aboutButtonLine())
    }

    private func presentAboutButtons(speak: Bool) {
        let parts = aboutButtonParts()
        let line = AboutButtonAsk.line(page: parts.page, done: parts.done)
        let plan = AboutButtonDraw.plan(page: parts.page, done: parts.done)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Show, Privacy settings, GitHub, and Done buttons the About page draws. Nothing is opened.
    private func aboutButtonParts() -> (page: String, done: String) {
        guard AboutButtonVoice.onPage else { return ("Away", "Away") }
        return ("Here", AboutButtonVoice.done ? "Shown" : "Hidden")
    }

    private func aboutButtonLine() -> String {
        let parts = aboutButtonParts()
        return AboutButtonAsk.line(page: parts.page, done: parts.done)
    }

    /// The engine button, or a spoken "what does the engine button say", says Use, Download, or Add key.
    func sayEngineButtons() {
        presentEngineButtons(speak: true)
    }

    func answerEngineButtons(speak: Bool) -> TurnResult {
        presentEngineButtons(speak: speak)
        return TurnResult(spoken: engineButtonLine())
    }

    private func presentEngineButtons(speak: Bool) {
        let parts = engineButtonParts()
        let line = EngineButtonAsk.line(mac: parts.mac, cloud: parts.cloud)
        let plan = EngineButtonDraw.plan(mac: parts.mac, cloud: parts.cloud)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same row buttons the speech-engine catalog draws. Nothing is downloaded.
    private func engineButtonParts() -> (mac: String, cloud: String) {
        guard EngineButtonVoice.onPage else { return ("Away", "Away") }
        return (EngineButtonVoice.mac, EngineButtonVoice.cloud)
    }

    private func engineButtonLine() -> String {
        let parts = engineButtonParts()
        return EngineButtonAsk.line(mac: parts.mac, cloud: parts.cloud)
    }

    /// The memory page button, or a spoken "what does the memory page button say", says Pin or Export.
    func sayWikiButtons() {
        presentWikiButtons(speak: true)
    }

    func answerWikiButtons(speak: Bool) -> TurnResult {
        presentWikiButtons(speak: speak)
        return TurnResult(spoken: wikiButtonLine())
    }

    private func presentWikiButtons(speak: Bool) {
        let parts = wikiButtonParts()
        let line = WikiButtonAsk.line(pin: parts.pin, hand: parts.hand)
        let plan = WikiButtonDraw.plan(pin: parts.pin, hand: parts.hand)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Pin and Export buttons the Memory page draws. Nothing is exported.
    private func wikiButtonParts() -> (pin: String, hand: String) {
        guard WikiButtonVoice.onPage else { return ("Away", "Away") }
        return (WikiButtonVoice.pin, WikiButtonVoice.hand)
    }

    private func wikiButtonLine() -> String {
        let parts = wikiButtonParts()
        return WikiButtonAsk.line(pin: parts.pin, hand: parts.hand)
    }

    /// The mode list button, or a spoken "what does the mode list button say", says Use or Edit.
    func sayModeRows() {
        presentModeRows(speak: true)
    }

    func answerModeRows(speak: Bool) -> TurnResult {
        presentModeRows(speak: speak)
        return TurnResult(spoken: modeRowLine())
    }

    private func presentModeRows(speak: Bool) {
        let parts = modeRowParts()
        let line = ModeRowAsk.line(use: parts.use, edit: parts.edit)
        let plan = ModeRowDraw.plan(use: parts.use, edit: parts.edit)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Use and Edit buttons the mode rows draw. Nothing is selected.
    private func modeRowParts() -> (use: String, edit: String) {
        guard ModeRowVoice.onPage else { return ("Away", "Away") }
        return (ModeRowVoice.use, ModeRowVoice.edit)
    }

    private func modeRowLine() -> String {
        let parts = modeRowParts()
        return ModeRowAsk.line(use: parts.use, edit: parts.edit)
    }

    /// The recordly notice button, or a spoken "what does the recordly notice button say", says Try again or Open Screen Recording settings.
    func sayNoticeButtons() {
        presentNoticeButtons(speak: true)
    }

    func answerNoticeButtons(speak: Bool) -> TurnResult {
        presentNoticeButtons(speak: speak)
        return TurnResult(spoken: noticeButtonLine())
    }

    private func presentNoticeButtons(speak: Bool) {
        let parts = noticeButtonParts()
        let line = NoticeButtonAsk.line(see: parts.see, retry: parts.retry, open: parts.open)
        let plan = NoticeButtonDraw.plan(see: parts.see, retry: parts.retry, open: parts.open)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Try again and Open Screen Recording settings buttons the capture screen draws. Nothing is retried.
    private func noticeButtonParts() -> (see: String, retry: String, open: String) {
        guard NoticeButtonVoice.onCapture else { return ("Away", "Hidden", "Hidden") }
        return ("Here", NoticeButtonVoice.retry, NoticeButtonVoice.open)
    }

    private func noticeButtonLine() -> String {
        let parts = noticeButtonParts()
        return NoticeButtonAsk.line(see: parts.see, retry: parts.retry, open: parts.open)
    }

    /// The memory bar button, or a spoken "what does the memory bar button say", says Clear search or Update from meetings.
    func sayMemoryBar() {
        presentMemoryBar(speak: true)
    }

    func answerMemoryBar(speak: Bool) -> TurnResult {
        presentMemoryBar(speak: speak)
        return TurnResult(spoken: memoryBarLine())
    }

    private func presentMemoryBar(speak: Bool) {
        let parts = memoryBarParts()
        let line = MemoryBarAsk.line(find: parts.find, fresh: parts.fresh)
        let plan = MemoryBarDraw.plan(find: parts.find, fresh: parts.fresh)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Clear search and Update from meetings buttons the Memory window draws. Nothing is refreshed.
    private func memoryBarParts() -> (find: String, fresh: String) {
        guard MemoryBarVoice.onPage else { return ("Away", "Away") }
        return (MemoryBarVoice.find, MemoryBarVoice.fresh)
    }

    private func memoryBarLine() -> String {
        let parts = memoryBarParts()
        return MemoryBarAsk.line(find: parts.find, fresh: parts.fresh)
    }

    /// The explanation talk button, or a spoken "what does the explanation talk button say", says Speak or Hold to talk.
    func sayTalkButtons() {
        presentTalkButtons(speak: true)
    }

    func answerTalkButtons(speak: Bool) -> TurnResult {
        presentTalkButtons(speak: speak)
        return TurnResult(spoken: talkButtonLine())
    }

    private func presentTalkButtons(speak: Bool) {
        let parts = talkButtonParts()
        let line = TalkButtonAsk.line(speak: parts.speak, talk: parts.talk)
        let plan = TalkButtonDraw.plan(speak: parts.speak, talk: parts.talk)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Speak and Hold to talk buttons the explanation pane draws. Nothing is started.
    private func talkButtonParts() -> (speak: String, talk: String) {
        guard UndoButtonVoice.windowUp, TalkButtonVoice.onPane else { return ("Away", "Away") }
        return (TalkButtonVoice.speak, TalkButtonVoice.talk)
    }

    private func talkButtonLine() -> String {
        let parts = talkButtonParts()
        return TalkButtonAsk.line(speak: parts.speak, talk: parts.talk)
    }

    /// The connection button, or a spoken "what does the connection button say", says Reset filters or Dismiss.
    func sayConnButtons() {
        presentConnButtons(speak: true)
    }

    func answerConnButtons(speak: Bool) -> TurnResult {
        presentConnButtons(speak: speak)
        return TurnResult(spoken: connButtonLine())
    }

    private func presentConnButtons(speak: Bool) {
        let parts = connButtonParts()
        let line = ConnButtonAsk.line(reset: parts.reset, drop: parts.drop)
        let plan = ConnButtonDraw.plan(reset: parts.reset, drop: parts.drop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Reset filters and Dismiss buttons the connections sheet draws. Nothing is reset.
    private func connButtonParts() -> (reset: String, drop: String) {
        guard ConnButtonVoice.onSheet else { return ("Away", "Away") }
        return (ConnButtonVoice.reset, ConnButtonVoice.drop)
    }

    private func connButtonLine() -> String {
        let parts = connButtonParts()
        return ConnButtonAsk.line(reset: parts.reset, drop: parts.drop)
    }

    /// The vault export button, or a spoken "what does the vault export button say", says Review export or Stop.
    func sayVaultSend() {
        presentVaultSend(speak: true)
    }

    func answerVaultSend(speak: Bool) -> TurnResult {
        presentVaultSend(speak: speak)
        return TurnResult(spoken: vaultSendLine())
    }

    private func presentVaultSend(speak: Bool) {
        let parts = vaultSendParts()
        let line = VaultSendAsk.line(left: parts.left, side: parts.side)
        let plan = VaultSendDraw.plan(left: parts.left, side: parts.side)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Close, Stop, and Review export buttons the vault export sheet draws. Nothing is sent.
    private func vaultSendParts() -> (left: String, side: String) {
        guard VaultSendVoice.onSheet else { return ("Away", "Away") }
        return (VaultSendVoice.left, VaultSendVoice.side)
    }

    private func vaultSendLine() -> String {
        let parts = vaultSendParts()
        return VaultSendAsk.line(left: parts.left, side: parts.side)
    }

    /// The access allow button, or a spoken "what does the access allow button say", says Allow for Accessibility or Location.
    func sayAllowRows() {
        presentAllowRows(speak: true)
    }

    func answerAllowRows(speak: Bool) -> TurnResult {
        presentAllowRows(speak: speak)
        return TurnResult(spoken: allowRowLine())
    }

    private func presentAllowRows(speak: Bool) {
        let parts = allowRowParts()
        let line = AllowRowAsk.line(access: parts.access, place: parts.place)
        let plan = AllowRowDraw.plan(access: parts.access, place: parts.place)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Allow buttons the Accessibility and Location rows draw. Nothing is requested.
    private func allowRowParts() -> (access: String, place: String) {
        guard AllowRowVoice.onPage else { return ("Away", "Away") }
        return (AllowRowVoice.access, AllowRowVoice.place)
    }

    private func allowRowLine() -> String {
        let parts = allowRowParts()
        return AllowRowAsk.line(access: parts.access, place: parts.place)
    }

    /// The appearance button, or a spoken "what does the appearance button say", says Say it or Reset.
    func sayLookButtons() {
        presentLookButtons(speak: true)
    }

    func answerLookButtons(speak: Bool) -> TurnResult {
        presentLookButtons(speak: speak)
        return TurnResult(spoken: lookButtonLine())
    }

    private func presentLookButtons(speak: Bool) {
        let parts = lookButtonParts()
        let line = LookButtonAsk.line(say: parts.say, reset: parts.reset)
        let plan = LookButtonDraw.plan(say: parts.say, reset: parts.reset)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Say it and Reset buttons the appearance page draws. Nothing is moved.
    private func lookButtonParts() -> (say: String, reset: String) {
        guard LookButtonVoice.onPage else { return ("Away", "Away") }
        return (LookButtonVoice.say, LookButtonVoice.reset)
    }

    private func lookButtonLine() -> String {
        let parts = lookButtonParts()
        return LookButtonAsk.line(say: parts.say, reset: parts.reset)
    }

    /// The calendar allow button, or a spoken "what does the calendar allow button say", says Allow for Calendar or Reminders.
    func sayDateButtons() {
        presentDateButtons(speak: true)
    }

    func answerDateButtons(speak: Bool) -> TurnResult {
        presentDateButtons(speak: speak)
        return TurnResult(spoken: dateButtonLine())
    }

    private func presentDateButtons(speak: Bool) {
        let parts = dateButtonParts()
        let line = DateAllowAsk.line(day: parts.day, task: parts.task)
        let plan = DateAllowDraw.plan(day: parts.day, task: parts.task)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Allow buttons the Calendar and Reminders rows draw. Nothing is requested.
    private func dateButtonParts() -> (day: String, task: String) {
        guard DateAllowVoice.onPage else { return ("Away", "Away") }
        return (DateAllowVoice.day, DateAllowVoice.task)
    }

    private func dateButtonLine() -> String {
        let parts = dateButtonParts()
        return DateAllowAsk.line(day: parts.day, task: parts.task)
    }

    /// The cue play button, or a spoken "what does the cue play button say", says Play.
    func sayCuePlay() {
        presentCuePlay(speak: true)
    }

    func answerCuePlay(speak: Bool) -> TurnResult {
        presentCuePlay(speak: speak)
        return TurnResult(spoken: cuePlayLine())
    }

    private func presentCuePlay(speak: Bool) {
        let parts = cuePlayParts()
        let line = CuePlayAsk.line(cue: parts.cue, voice: parts.voice)
        let plan = CuePlayDraw.plan(cue: parts.cue, voice: parts.voice)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Play buttons the cue rows draw. Nothing is played.
    private func cuePlayParts() -> (cue: String, voice: String) {
        guard CuePlayVoice.onPage else { return ("Away", "Away") }
        return (CuePlayVoice.cue, CuePlayVoice.voice)
    }

    private func cuePlayLine() -> String {
        let parts = cuePlayParts()
        return CuePlayAsk.line(cue: parts.cue, voice: parts.voice)
    }

    /// The disk allow button, or a spoken "what does the disk allow button say", says Allow or Allow Input Monitoring.
    func sayDiskButtons() {
        presentDiskButtons(speak: true)
    }

    func answerDiskButtons(speak: Bool) -> TurnResult {
        presentDiskButtons(speak: speak)
        return TurnResult(spoken: diskButtonLine())
    }

    private func presentDiskButtons(speak: Bool) {
        let parts = diskButtonParts()
        let line = DiskAllowAsk.line(disk: parts.disk, key: parts.key)
        let plan = DiskAllowDraw.plan(disk: parts.disk, key: parts.key)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Allow buttons the disk and key rows draw. Nothing is requested.
    private func diskButtonParts() -> (disk: String, key: String) {
        guard DiskAllowVoice.onPage else { return ("Away", "Away") }
        return (DiskAllowVoice.disk, DiskAllowVoice.key)
    }

    private func diskButtonLine() -> String {
        let parts = diskButtonParts()
        return DiskAllowAsk.line(disk: parts.disk, key: parts.key)
    }

    /// The default agent button, or a spoken "what does the default agent button say", says Codex or Claude Code.
    func sayAgentButtons() {
        presentAgentButtons(speak: true)
    }

    func answerAgentButtons(speak: Bool) -> TurnResult {
        presentAgentButtons(speak: speak)
        return TurnResult(spoken: agentButtonLine())
    }

    private func presentAgentButtons(speak: Bool) {
        let parts = agentButtonParts()
        let line = AgentPickAsk.line(pick: parts.pick, guide: parts.guide)
        let plan = AgentPickDraw.plan(pick: parts.pick, guide: parts.guide)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Codex, Claude Code, and Open guide buttons the general page draws. Nothing is chosen.
    private func agentButtonParts() -> (pick: String, guide: String) {
        guard AgentPickVoice.onPage else { return ("Away", "Away") }
        return (AgentPickVoice.pick, AgentPickVoice.guide)
    }

    private func agentButtonLine() -> String {
        let parts = agentButtonParts()
        return AgentPickAsk.line(pick: parts.pick, guide: parts.guide)
    }

    /// The approval button, or a spoken "what does the approval button say", says Deny, Approve, or Approve Plan.
    func sayVerdictButtons() {
        presentVerdictButtons(speak: true)
    }

    func answerVerdictButtons(speak: Bool) -> TurnResult {
        presentVerdictButtons(speak: speak)
        return TurnResult(spoken: verdictButtonLine())
    }

    private func presentVerdictButtons(speak: Bool) {
        let parts = verdictButtonParts()
        let line = VerdictButtonAsk.line(kind: parts.kind, chat: parts.chat)
        let plan = VerdictButtonDraw.plan(kind: parts.kind, chat: parts.chat)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Deny, Approve, and plan buttons the approval card draws. Nothing is approved.
    private func verdictButtonParts() -> (kind: String, chat: String) {
        guard notch.model.presentation != .closed, let approval = notch.model.approval else { return ("Away", "Away") }
        let own = approval.detail?.hasOwnActions == true
        let chat = approval.trustChat != nil && !own ? "Shown" : "Hidden"
        if own, MeetingState.hideDetails { return ("Both", "Hidden") }
        if let kind = approval.detail?.kind {
            switch kind {
            case .plan:
                return ("Plan", "Hidden")
            case .questions(let questions):
                if questions.count > 1 || questions.contains(where: \.multiSelect) {
                    let ready = approval.detail?.isComplete(questions) == true
                    return (ready ? "Send" : "Wait", "Hidden")
                }
                return ("Quiz", "Hidden")
            case .diff:
                return ("Both", chat)
            }
        }
        return ("Both", chat)
    }

    private func verdictButtonLine() -> String {
        let parts = verdictButtonParts()
        return VerdictButtonAsk.line(kind: parts.kind, chat: parts.chat)
    }

    /// The home card button, or a spoken "what does the home card button say", says Start focus or Open Agents.
    func sayHomeCardButtons() {
        presentHomeCardButtons(speak: true)
    }

    func answerHomeCardButtons(speak: Bool) -> TurnResult {
        presentHomeCardButtons(speak: speak)
        return TurnResult(spoken: homeCardLine())
    }

    private func presentHomeCardButtons(speak: Bool) {
        let parts = homeCardParts()
        let line = HomeCardAsk.line(focus: parts.focus, agents: parts.agents)
        let plan = HomeCardDraw.plan(focus: parts.focus, agents: parts.agents)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Start focus and Open Agents buttons the Home cards draw. Nothing is started.
    private func homeCardParts() -> (focus: String, agents: String) {
        guard HomeCardVoice.onHome else { return ("Away", "Away") }
        return (HomeCardVoice.focus, HomeCardVoice.agents)
    }

    private func homeCardLine() -> String {
        let parts = homeCardParts()
        return HomeCardAsk.line(focus: parts.focus, agents: parts.agents)
    }

    /// The agent row button, or a spoken "what does the agent row button say", says Stop or Open terminal.
    func sayAgentRows() {
        presentAgentRows(speak: true)
    }

    func answerAgentRows(speak: Bool) -> TurnResult {
        presentAgentRows(speak: speak)
        return TurnResult(spoken: agentRowLine())
    }

    private func presentAgentRows(speak: Bool) {
        let parts = agentRowParts()
        let line = AgentRowAsk.line(stop: parts.stop, jump: parts.jump)
        let plan = AgentRowDraw.plan(stop: parts.stop, jump: parts.jump)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Stop and Open terminal buttons the agent rows draw. Nothing is stopped.
    private func agentRowParts() -> (stop: String, jump: String) {
        guard notch.model.presentation == .panel else { return ("Away", "Away") }
        if let bar = notch.topBar, bar.selectedTab != .agents { return ("Away", "Away") }
        let sessions = notch.model.sessions
        let stop = sessions.contains { session in
            notch.model.stopHandlers[session.id] != nil && (session.status == .working || session.status == .needsYou)
        }
        let jump = sessions.contains { AgentTerminals.shared.canJump(to: $0.id) }
        return (stop ? "Shown" : "Hidden", jump ? "Shown" : "Hidden")
    }

    private func agentRowLine() -> String {
        let parts = agentRowParts()
        return AgentRowAsk.line(stop: parts.stop, jump: parts.jump)
    }

    /// The awake run button, or a spoken "what does the awake run button say", says Start, Stop, or the hour buttons.
    func sayPaceButtons() {
        presentPaceButtons(speak: true)
    }

    func answerPaceButtons(speak: Bool) -> TurnResult {
        presentPaceButtons(speak: speak)
        return TurnResult(spoken: paceButtonLine())
    }

    private func presentPaceButtons(speak: Bool) {
        let parts = paceButtonParts()
        let line = PaceButtonAsk.line(run: parts.run, lid: parts.lid)
        let plan = PaceButtonDraw.plan(run: parts.run, lid: parts.lid)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Start, Stop, hour, and lid-setup buttons the Insomnia page draws. Nothing is started.
    private func paceButtonParts() -> (run: String, lid: String) {
        guard notch.model.presentation == .panel, notch.topBar?.selectedTab == .insomnia else { return ("Away", "Away") }
        let insomnia = InsomniaController.shared
        let run: String
        if insomnia.session.isActive {
            run = insomnia.session.isOpenEnded ? "Stop" : "Add"
        } else {
            run = "Start"
        }
        let lid: String
        if insomnia.setup.isReady {
            lid = "Hidden"
        } else {
            lid = insomnia.setupBusy ? "Wait" : "Set"
        }
        return (run, lid)
    }

    private func paceButtonLine() -> String {
        let parts = paceButtonParts()
        return PaceButtonAsk.line(run: parts.run, lid: parts.lid)
    }

    /// The graph view button, or a spoken "what does the graph view button say", says Graph, List, or more in List.
    func sayGraphButtons() {
        presentGraphButtons(speak: true)
    }

    func answerGraphButtons(speak: Bool) -> TurnResult {
        presentGraphButtons(speak: speak)
        return TurnResult(spoken: graphButtonLine())
    }

    private func presentGraphButtons(speak: Bool) {
        let parts = graphButtonParts()
        let line = GraphButtonAsk.line(view: parts.view, more: parts.more)
        let plan = GraphButtonDraw.plan(view: parts.view, more: parts.more)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Graph, List, and more in List controls the connections sheet draws. Nothing is switched.
    private func graphButtonParts() -> (view: String, more: String) {
        guard GraphButtonVoice.onSheet else { return ("Away", "Away") }
        return (GraphButtonVoice.view, GraphButtonVoice.more)
    }

    private func graphButtonLine() -> String {
        let parts = graphButtonParts()
        return GraphButtonAsk.line(view: parts.view, more: parts.more)
    }

    /// The Any LLM button, or a spoken "what does the any llm button say", says Save key or Remove.
    func sayLlmButtons() {
        presentLlmButtons(speak: true)
    }

    func answerLlmButtons(speak: Bool) -> TurnResult {
        presentLlmButtons(speak: speak)
        return TurnResult(spoken: llmButtonLine())
    }

    private func presentLlmButtons(speak: Bool) {
        let parts = llmButtonParts()
        let line = LlmButtonAsk.line(save: parts.save, drop: parts.drop)
        let plan = LlmButtonDraw.plan(save: parts.save, drop: parts.drop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Save key and Remove buttons the Any LLM card draws. The key is not spoken.
    private func llmButtonParts() -> (save: String, drop: String) {
        guard LlmButtonVoice.onPage else { return ("Away", "Away") }
        return (LlmButtonVoice.save, LlmButtonVoice.drop)
    }

    private func llmButtonLine() -> String {
        let parts = llmButtonParts()
        return LlmButtonAsk.line(save: parts.save, drop: parts.drop)
    }

    /// The install row button, or a spoken "what does the install row button say", says Copy or Docs.
    func sayInstallButtons() {
        presentInstallButtons(speak: true)
    }

    func answerInstallButtons(speak: Bool) -> TurnResult {
        presentInstallButtons(speak: speak)
        return TurnResult(spoken: installButtonLine())
    }

    private func presentInstallButtons(speak: Bool) {
        let parts = installButtonParts()
        let line = InstallButtonAsk.line(copy: parts.copy, docs: parts.docs)
        let plan = InstallButtonDraw.plan(copy: parts.copy, docs: parts.docs)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Copy and Docs buttons the install row draws. The command is not spoken.
    private func installButtonParts() -> (copy: String, docs: String) {
        guard InstallButtonVoice.onPage else { return ("Away", "Away") }
        return (InstallButtonVoice.copy, InstallButtonVoice.docs)
    }

    private func installButtonLine() -> String {
        let parts = installButtonParts()
        return InstallButtonAsk.line(copy: parts.copy, docs: parts.docs)
    }

    /// The forget meeting button, or a spoken "what does the forget meeting button say", says Forget this meeting or Cancel.
    func sayForgetButtons() {
        presentForgetButtons(speak: true)
    }

    func answerForgetButtons(speak: Bool) -> TurnResult {
        presentForgetButtons(speak: speak)
        return TurnResult(spoken: forgetButtonLine())
    }

    private func presentForgetButtons(speak: Bool) {
        let parts = forgetButtonParts()
        let line = ForgetButtonAsk.line(meet: parts.meet, ask: parts.ask)
        let plan = ForgetButtonDraw.plan(meet: parts.meet, ask: parts.ask)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Forget this meeting, Forget, and Cancel buttons the Memory page draws. Nothing is forgotten.
    private func forgetButtonParts() -> (meet: String, ask: String) {
        guard ForgetButtonVoice.onPage else { return ("Away", "Away") }
        return (ForgetButtonVoice.meet, ForgetButtonVoice.ask)
    }

    private func forgetButtonLine() -> String {
        let parts = forgetButtonParts()
        return ForgetButtonAsk.line(meet: parts.meet, ask: parts.ask)
    }

    /// The agent connect button, or a spoken "what does the agent connect button say", says Install, Sign in, Connect, or Repair.
    func sayHookButtons() {
        presentHookButtons(speak: true)
    }

    func answerHookButtons(speak: Bool) -> TurnResult {
        presentHookButtons(speak: speak)
        return TurnResult(spoken: hookButtonLine())
    }

    private func presentHookButtons(speak: Bool) {
        let parts = hookButtonParts()
        let line = HookButtonAsk.line(claude: parts.claude, codex: parts.codex)
        let plan = HookButtonDraw.plan(claude: parts.claude, codex: parts.codex)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Claude and Codex buttons the agents card draws. Nothing is connected.
    private func hookButtonParts() -> (claude: String, codex: String) {
        guard HookButtonVoice.onPage else { return ("Away", "Away") }
        return (HookButtonVoice.claude, HookButtonVoice.codex)
    }

    private func hookButtonLine() -> String {
        let parts = hookButtonParts()
        return HookButtonAsk.line(claude: parts.claude, codex: parts.codex)
    }

    /// The export chip, or a spoken "what does the export chip say", says whether the chips can be pressed.
    func sayExportChips() {
        presentExportChips(speak: true)
    }

    func answerExportChips(speak: Bool) -> TurnResult {
        presentExportChips(speak: speak)
        return TurnResult(spoken: exportChipLine())
    }

    private func presentExportChips(speak: Bool) {
        let parts = exportChipParts()
        let line = ExportChipAsk.line(press: parts.press, follow: parts.follow)
        let plan = ExportChipDraw.plan(press: parts.press, follow: parts.follow)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same export chips the editor draws. Nothing is exported.
    private func exportChipParts() -> (press: String, follow: String) {
        guard ExportChipVoice.onEditor else { return ("Away", "Away") }
        return (ExportChipVoice.press, ExportChipVoice.follow)
    }

    private func exportChipLine() -> String {
        let parts = exportChipParts()
        return ExportChipAsk.line(press: parts.press, follow: parts.follow)
    }

    /// The app row button, or a spoken "what does the app row button say", says Install or Open.
    func sayDeskButtons() {
        presentDeskButtons(speak: true)
    }

    func answerDeskButtons(speak: Bool) -> TurnResult {
        presentDeskButtons(speak: speak)
        return TurnResult(spoken: deskButtonLine())
    }

    private func presentDeskButtons(speak: Bool) {
        let parts = deskButtonParts()
        let line = DeskButtonAsk.line(chat: parts.chat, grok: parts.grok)
        let plan = DeskButtonDraw.plan(chat: parts.chat, grok: parts.grok)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same ChatGPT and Grok buttons the apps card draws. Nothing is opened.
    private func deskButtonParts() -> (chat: String, grok: String) {
        guard DeskButtonVoice.onPage else { return ("Away", "Away") }
        return (DeskButtonVoice.chat, DeskButtonVoice.grok)
    }

    private func deskButtonLine() -> String {
        let parts = deskButtonParts()
        return DeskButtonAsk.line(chat: parts.chat, grok: parts.grok)
    }

    /// The Polyglot banner button, or a spoken "what does the polyglot banner button say", says Download or Open Settings.
    func sayLangButtons() {
        presentLangButtons(speak: true)
    }

    func answerLangButtons(speak: Bool) -> TurnResult {
        presentLangButtons(speak: speak)
        return TurnResult(spoken: langButtonLine())
    }

    private func presentLangButtons(speak: Bool) {
        let parts = langButtonParts()
        let line = LangButtonAsk.line(pack: parts.pack, pane: parts.pane)
        let plan = LangButtonDraw.plan(pack: parts.pack, pane: parts.pane)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Download and Open Settings buttons the Polyglot banners draw. Nothing is downloaded.
    private func langButtonParts() -> (pack: String, pane: String) {
        guard LangButtonVoice.onPage else { return ("Away", "Away") }
        return (LangButtonVoice.pack, LangButtonVoice.pane)
    }

    private func langButtonLine() -> String {
        let parts = langButtonParts()
        return LangButtonAsk.line(pack: parts.pack, pane: parts.pane)
    }

    /// The local model button, or a spoken "what does the local model button say", says Install or Start.
    func sayMacButtons() {
        presentMacButtons(speak: true)
    }

    func answerMacButtons(speak: Bool) -> TurnResult {
        presentMacButtons(speak: speak)
        return TurnResult(spoken: macButtonLine())
    }

    private func presentMacButtons(speak: Bool) {
        let parts = macButtonParts()
        let line = MacButtonAsk.line(ollama: parts.ollama, studio: parts.studio)
        let plan = MacButtonDraw.plan(ollama: parts.ollama, studio: parts.studio)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Ollama and LM Studio buttons the card draws. Nothing is started.
    private func macButtonParts() -> (ollama: String, studio: String) {
        guard MacButtonVoice.onPage else { return ("Away", "Away") }
        return (MacButtonVoice.ollama, MacButtonVoice.studio)
    }

    private func macButtonLine() -> String {
        let parts = macButtonParts()
        return MacButtonAsk.line(ollama: parts.ollama, studio: parts.studio)
    }

    /// The extra agent button, or a spoken "what does the extra agent button say", says Install, Sign in, Connect, or Repair.
    func sayTwinButtons() {
        presentTwinButtons(speak: true)
    }

    func answerTwinButtons(speak: Bool) -> TurnResult {
        presentTwinButtons(speak: speak)
        return TurnResult(spoken: twinButtonLine())
    }

    private func presentTwinButtons(speak: Bool) {
        let parts = twinButtonParts()
        let line = TwinButtonAsk.line(cursor: parts.cursor, gemini: parts.gemini)
        let plan = TwinButtonDraw.plan(cursor: parts.cursor, gemini: parts.gemini)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Cursor and Gemini buttons the agents card draws. Nothing is connected.
    private func twinButtonParts() -> (cursor: String, gemini: String) {
        guard TwinButtonVoice.onPage else { return ("Away", "Away") }
        return (TwinButtonVoice.cursor, TwinButtonVoice.gemini)
    }

    private func twinButtonLine() -> String {
        let parts = twinButtonParts()
        return TwinButtonAsk.line(cursor: parts.cursor, gemini: parts.gemini)
    }

    /// The direct connection button, or a spoken "what does the direct connection button say", says Save key or Remove.
    func sayDirectButtons() {
        presentDirectButtons(speak: true)
    }

    func answerDirectButtons(speak: Bool) -> TurnResult {
        presentDirectButtons(speak: speak)
        return TurnResult(spoken: directButtonLine())
    }

    private func presentDirectButtons(speak: Bool) {
        let parts = directButtonParts()
        let line = DirectButtonAsk.line(save: parts.save, drop: parts.drop)
        let plan = DirectButtonDraw.plan(save: parts.save, drop: parts.drop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Save key and Remove buttons the direct connection rows draw. The key is not spoken.
    private func directButtonParts() -> (save: String, drop: String) {
        guard DirectButtonVoice.onPage else { return ("Away", "Away") }
        return (DirectButtonVoice.save, DirectButtonVoice.drop)
    }

    private func directButtonLine() -> String {
        let parts = directButtonParts()
        return DirectButtonAsk.line(save: parts.save, drop: parts.drop)
    }

    /// The prompter script button, or a spoken "what does the prompter script button say", says Import Script or Reload Speaker Notes.
    func sayScriptButtons() {
        presentScriptButtons(speak: true)
    }

    func answerScriptButtons(speak: Bool) -> TurnResult {
        presentScriptButtons(speak: speak)
        return TurnResult(spoken: scriptButtonLine())
    }

    private func presentScriptButtons(speak: Bool) {
        let parts = scriptButtonParts()
        let line = ScriptButtonAsk.line(see: parts.see, reload: parts.reload)
        let plan = ScriptButtonDraw.plan(see: parts.see, reload: parts.reload)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Import, Edit, and Reload items the prompter menu draws. Nothing is imported.
    private func scriptButtonParts() -> (see: String, reload: String) {
        guard let menu = PrompterHub.shared.slideMenu() else { return ("Away", "Away") }
        return ("Open", menu.following ? "Shown" : "Hidden")
    }

    private func scriptButtonLine() -> String {
        let parts = scriptButtonParts()
        return ScriptButtonAsk.line(see: parts.see, reload: parts.reload)
    }

    /// The related pages button, or a spoken "what does the related pages button say", says Explore connections.
    func sayRelateButtons() {
        presentRelateButtons(speak: true)
    }

    func answerRelateButtons(speak: Bool) -> TurnResult {
        presentRelateButtons(speak: speak)
        return TurnResult(spoken: relateButtonLine())
    }

    private func presentRelateButtons(speak: Bool) {
        let parts = relateButtonParts()
        let line = RelateButtonAsk.line(link: parts.link, rows: parts.rows)
        let plan = RelateButtonDraw.plan(link: parts.link, rows: parts.rows)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Explore and related page buttons the Memory page draws. Nothing is opened.
    private func relateButtonParts() -> (link: String, rows: String) {
        guard RelateButtonVoice.onPage else { return ("Away", "Away") }
        return (RelateButtonVoice.link, RelateButtonVoice.rows)
    }

    private func relateButtonLine() -> String {
        let parts = relateButtonParts()
        return RelateButtonAsk.line(link: parts.link, rows: parts.rows)
    }

    /// The orbit button, or a spoken "what does the orbit button say", says Reset view or Pause motion.
    func sayOrbitButtons() {
        presentOrbitButtons(speak: true)
    }

    func answerOrbitButtons(speak: Bool) -> TurnResult {
        presentOrbitButtons(speak: speak)
        return TurnResult(spoken: orbitButtonLine())
    }

    private func presentOrbitButtons(speak: Bool) {
        let parts = orbitButtonParts()
        let line = OrbitButtonAsk.line(row: parts.row, pause: parts.pause)
        let plan = OrbitButtonDraw.plan(row: parts.row, pause: parts.pause)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Orbit and Pause motion controls the 3D view draws. Nothing is moved.
    private func orbitButtonParts() -> (row: String, pause: String) {
        guard UndoButtonVoice.windowUp, OrbitButtonVoice.onPage else { return ("Away", "Away") }
        return (OrbitButtonVoice.row, OrbitButtonVoice.pause)
    }

    private func orbitButtonLine() -> String {
        let parts = orbitButtonParts()
        return OrbitButtonAsk.line(row: parts.row, pause: parts.pause)
    }

    /// The memory reset button, or a spoken "what does the memory reset button say", says Reset settings or Reset and resume learning.
    func sayResetButtons() {
        presentResetButtons(speak: true)
    }

    func answerResetButtons(speak: Bool) -> TurnResult {
        presentResetButtons(speak: speak)
        return TurnResult(spoken: resetButtonLine())
    }

    private func presentResetButtons(speak: Bool) {
        let parts = resetButtonParts()
        let line = ResetButtonAsk.line(reset: parts.reset, ask: parts.ask)
        let plan = ResetButtonDraw.plan(reset: parts.reset, ask: parts.ask)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Reset settings and confirm buttons the Memory window draws. Nothing is reset.
    private func resetButtonParts() -> (reset: String, ask: String) {
        guard ResetButtonVoice.onPage else { return ("Away", "Away") }
        return (ResetButtonVoice.reset, ResetButtonVoice.ask)
    }

    private func resetButtonLine() -> String {
        let parts = resetButtonParts()
        return ResetButtonAsk.line(reset: parts.reset, ask: parts.ask)
    }

    /// The polyglot source button, or a spoken "what does the polyglot source button say", says Microphone, Mac audio, or Both.
    func saySourceButtons() {
        presentSourceButtons(speak: true)
    }

    func answerSourceButtons(speak: Bool) -> TurnResult {
        presentSourceButtons(speak: speak)
        return TurnResult(spoken: sourceButtonLine())
    }

    private func presentSourceButtons(speak: Bool) {
        let parts = sourceButtonParts()
        let line = SourceButtonAsk.line(row: parts.row, pick: parts.pick)
        let plan = SourceButtonDraw.plan(row: parts.row, pick: parts.pick)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same source buttons the Polyglot page draws. Nothing is started.
    private func sourceButtonParts() -> (row: String, pick: String) {
        guard notch.model.presentation == .panel, notch.topBar?.selectedTab == .polyglot else { return ("Away", "Away") }
        let polyglot = PolyglotController.shared
        let row = polyglot.isStarting ? "Dim" : "Ready"
        let source = polyglot.isListening || polyglot.isStarting ? polyglot.activeSource : polyglot.settings.source
        return (row, source.title)
    }

    private func sourceButtonLine() -> String {
        let parts = sourceButtonParts()
        return SourceButtonAsk.line(row: parts.row, pick: parts.pick)
    }

    /// The memory dismiss button, or a spoken "what does the memory dismiss button say", says Dismiss.
    func sayWarnButtons() {
        presentWarnButtons(speak: true)
    }

    func answerWarnButtons(speak: Bool) -> TurnResult {
        presentWarnButtons(speak: speak)
        return TurnResult(spoken: warnButtonLine())
    }

    private func presentWarnButtons(speak: Bool) {
        let parts = warnButtonParts()
        let line = WarnButtonAsk.line(issue: parts.issue, note: parts.note)
        let plan = WarnButtonDraw.plan(issue: parts.issue, note: parts.note)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Dismiss buttons the Memory banners draw. Nothing is dismissed.
    private func warnButtonParts() -> (issue: String, note: String) {
        guard WarnButtonVoice.onPage else { return ("Away", "Away") }
        return (WarnButtonVoice.issue, WarnButtonVoice.note)
    }

    private func warnButtonLine() -> String {
        let parts = warnButtonParts()
        return WarnButtonAsk.line(issue: parts.issue, note: parts.note)
    }

    /// The endpoint test button, or a spoken "what does the endpoint test button say", says Test.
    func sayProbeButtons() {
        presentProbeButtons(speak: true)
    }

    func answerProbeButtons(speak: Bool) -> TurnResult {
        presentProbeButtons(speak: speak)
        return TurnResult(spoken: probeButtonLine())
    }

    private func presentProbeButtons(speak: Bool) {
        let parts = probeButtonParts()
        let line = ProbeButtonAsk.line(press: parts.press, mark: parts.mark)
        let plan = ProbeButtonDraw.plan(press: parts.press, mark: parts.mark)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Test button the Any LLM card draws. Nothing is tested.
    private func probeButtonParts() -> (press: String, mark: String) {
        guard ProbeButtonVoice.onPage else { return ("Away", "Away") }
        return (ProbeButtonVoice.press, ProbeButtonVoice.mark)
    }

    private func probeButtonLine() -> String {
        let parts = probeButtonParts()
        return ProbeButtonAsk.line(press: parts.press, mark: parts.mark)
    }

    /// The Kokoro button, or a spoken "what does the Kokoro button say", says Set up Kokoro.
    func sayKokoroButtons() {
        presentKokoroButtons(speak: true)
    }

    func answerKokoroButtons(speak: Bool) -> TurnResult {
        presentKokoroButtons(speak: speak)
        return TurnResult(spoken: kokoroButtonLine())
    }

    private func presentKokoroButtons(speak: Bool) {
        let parts = kokoroButtonParts()
        let line = KokoroButtonAsk.line(row: parts.row, menu: parts.menu)
        let plan = KokoroButtonDraw.plan(row: parts.row, menu: parts.menu)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Set up Kokoro button and voice menu the voice page draws. Nothing is downloaded.
    private func kokoroButtonParts() -> (row: String, menu: String) {
        guard KokoroButtonVoice.onPage else { return ("Away", "Away") }
        return (KokoroButtonVoice.row, KokoroButtonVoice.menu)
    }

    private func kokoroButtonLine() -> String {
        let parts = kokoroButtonParts()
        return KokoroButtonAsk.line(row: parts.row, menu: parts.menu)
    }

    /// The shortcut menu button, or a spoken "what does the shortcut menu button say", says Turn off or Reset.
    func sayGearButtons() {
        presentGearButtons(speak: true)
    }

    func answerGearButtons(speak: Bool) -> TurnResult {
        presentGearButtons(speak: speak)
        return TurnResult(spoken: gearButtonLine())
    }

    private func presentGearButtons(speak: Bool) {
        let parts = gearButtonParts()
        let line = GearButtonAsk.line(off: parts.off, reset: parts.reset)
        let plan = GearButtonDraw.plan(off: parts.off, reset: parts.reset)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Turn off and Reset items the shortcut menus draw. Nothing is changed.
    private func gearButtonParts() -> (off: String, reset: String) {
        guard GearButtonVoice.onPage else { return ("Away", "Away") }
        return (GearButtonVoice.off, GearButtonVoice.reset)
    }

    private func gearButtonLine() -> String {
        let parts = gearButtonParts()
        return GearButtonAsk.line(off: parts.off, reset: parts.reset)
    }

    /// The keyword reset button, or a spoken "what does the keyword reset button say", says Reset the default words.
    func sayWordButtons() {
        presentWordButtons(speak: true)
    }

    func answerWordButtons(speak: Bool) -> TurnResult {
        presentWordButtons(speak: speak)
        return TurnResult(spoken: wordButtonLine())
    }

    private func presentWordButtons(speak: Bool) {
        let parts = wordButtonParts()
        let line = WordButtonAsk.line(see: parts.see, list: parts.list)
        let plan = WordButtonDraw.plan(see: parts.see, list: parts.list)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Reset the default words button the voice page draws. Nothing is reset.
    private func wordButtonParts() -> (see: String, list: String) {
        guard WordButtonVoice.onPage else { return ("Away", "Away") }
        return (WordButtonVoice.see, WordButtonVoice.list)
    }

    private func wordButtonLine() -> String {
        let parts = wordButtonParts()
        return WordButtonAsk.line(see: parts.see, list: parts.list)
    }

    /// The learned undo button, or a spoken "what does the learned undo button say", says Undo.
    func sayLearnUndo() {
        presentLearnUndo(speak: true)
    }

    func answerLearnUndo(speak: Bool) -> TurnResult {
        presentLearnUndo(speak: speak)
        return TurnResult(spoken: learnUndoLine())
    }

    private func presentLearnUndo(speak: Bool) {
        let parts = learnUndoParts()
        let line = LearnUndoAsk.line(undo: parts.undo, today: parts.today)
        let plan = LearnUndoDraw.plan(undo: parts.undo, today: parts.today)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Undo buttons the learned shortcuts draw. Nothing is undone.
    private func learnUndoParts() -> (undo: String, today: String) {
        guard LearnUndoVoice.onPage else { return ("Away", "Away") }
        return (LearnUndoVoice.undo, LearnUndoVoice.today)
    }

    private func learnUndoLine() -> String {
        let parts = learnUndoParts()
        return LearnUndoAsk.line(undo: parts.undo, today: parts.today)
    }

    /// The polyglot pin button, or a spoken "what does the polyglot pin button say", says Pin Polyglot bar or Translate to.
    func sayHoldButtons() {
        presentHoldButtons(speak: true)
    }

    func answerHoldButtons(speak: Bool) -> TurnResult {
        presentHoldButtons(speak: speak)
        return TurnResult(spoken: holdButtonLine())
    }

    private func presentHoldButtons(speak: Bool) {
        let parts = holdButtonParts()
        let line = HoldButtonAsk.line(pin: parts.pin, into: parts.into)
        let plan = HoldButtonDraw.plan(pin: parts.pin, into: parts.into)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Pin and Translate to buttons the Polyglot page draws. Nothing is pinned.
    private func holdButtonParts() -> (pin: String, into: String) {
        guard notch.model.presentation == .panel, notch.topBar?.selectedTab == .polyglot else { return ("Away", "Away") }
        let polyglot = PolyglotController.shared
        let pin = polyglot.isPinned ? "Unpin" : "Pin"
        return (pin, PolyglotLanguage.name(for: polyglot.settings.target))
    }

    private func holdButtonLine() -> String {
        let parts = holdButtonParts()
        return HoldButtonAsk.line(pin: parts.pin, into: parts.into)
    }

    /// The open history button, or a spoken "what does the open history button say", says Open history.
    func sayPastButtons() {
        presentPastButtons(speak: true)
    }

    func answerPastButtons(speak: Bool) -> TurnResult {
        presentPastButtons(speak: speak)
        return TurnResult(spoken: pastButtonLine())
    }

    private func presentPastButtons(speak: Bool) {
        let parts = pastButtonParts()
        let line = PastButtonAsk.line(open: parts.open, copy: parts.copy)
        let plan = PastButtonDraw.plan(open: parts.open, copy: parts.copy)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Open history and Copy buttons the dictation page draws. Nothing is opened or copied.
    private func pastButtonParts() -> (open: String, copy: String) {
        guard PastButtonVoice.onPage else { return ("Away", "Away") }
        return (PastButtonVoice.open, PastButtonVoice.copy)
    }

    private func pastButtonLine() -> String {
        let parts = pastButtonParts()
        return PastButtonAsk.line(open: parts.open, copy: parts.copy)
    }

    /// The dictation copy button, or a spoken "what does the dictation copy button say", says Copy or Show.
    func sayMurmurButtons() {
        presentMurmurButtons(speak: true)
    }

    func answerMurmurButtons(speak: Bool) -> TurnResult {
        presentMurmurButtons(speak: speak)
        return TurnResult(spoken: murmurButtonLine())
    }

    private func presentMurmurButtons(speak: Bool) {
        let parts = murmurButtonParts()
        let line = MurmurButtonAsk.line(see: parts.see, sound: parts.sound)
        let plan = MurmurButtonDraw.plan(see: parts.see, sound: parts.sound)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Copy and Show buttons the Murmure page draws. Nothing is copied.
    private func murmurButtonParts() -> (see: String, sound: String) {
        guard MurmurButtonVoice.onPage else { return ("Away", "Away") }
        return (MurmurButtonVoice.see, MurmurButtonVoice.sound)
    }

    private func murmurButtonLine() -> String {
        let parts = murmurButtonParts()
        return MurmurButtonAsk.line(see: parts.see, sound: parts.sound)
    }

    /// The system audio button, or a spoken "what does the system audio button say", says Allow or Open System Settings.
    func sayPitchButtons() {
        presentPitchButtons(speak: true)
    }

    func answerPitchButtons(speak: Bool) -> TurnResult {
        presentPitchButtons(speak: speak)
        return TurnResult(spoken: pitchButtonLine())
    }

    private func presentPitchButtons(speak: Bool) {
        let parts = pitchButtonParts()
        let line = PitchButtonAsk.line(face: parts.face, style: parts.style)
        let plan = PitchButtonDraw.plan(face: parts.face, style: parts.style)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Allow and Open System Settings buttons the system audio row draws. Nothing is asked.
    private func pitchButtonParts() -> (face: String, style: String) {
        guard PitchButtonVoice.onPage else { return ("Away", "Away") }
        return (PitchButtonVoice.face, PitchButtonVoice.style)
    }

    private func pitchButtonLine() -> String {
        let parts = pitchButtonParts()
        return PitchButtonAsk.line(face: parts.face, style: parts.style)
    }

    /// The restart button, or a spoken "what does the restart button say", says Restart.
    func sayRestartButtons() {
        presentRestartButtons(speak: true)
    }

    func answerRestartButtons(speak: Bool) -> TurnResult {
        presentRestartButtons(speak: speak)
        return TurnResult(spoken: restartButtonLine())
    }

    private func presentRestartButtons(speak: Bool) {
        let parts = restartButtonParts()
        let line = RestartButtonAsk.line(see: parts.see, link: parts.link)
        let plan = RestartButtonDraw.plan(see: parts.see, link: parts.link)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Restart button the diagnostics page draws. Nothing is restarted.
    private func restartButtonParts() -> (see: String, link: String) {
        guard RestartButtonVoice.onPage else { return ("Away", "Away") }
        return (RestartButtonVoice.see, RestartButtonVoice.link)
    }

    private func restartButtonLine() -> String {
        let parts = restartButtonParts()
        return RestartButtonAsk.line(see: parts.see, link: parts.link)
    }

    /// The validate button, or a spoken "what does the validate button say", says Validate.
    func saySealButtons() {
        presentSealButtons(speak: true)
    }

    func answerSealButtons(speak: Bool) -> TurnResult {
        presentSealButtons(speak: speak)
        return TurnResult(spoken: sealButtonLine())
    }

    private func presentSealButtons(speak: Bool) {
        let parts = sealButtonParts()
        let line = SealButtonAsk.line(see: parts.see, drop: parts.drop)
        let plan = SealButtonDraw.plan(see: parts.see, drop: parts.drop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Validate button the voice provider row draws. Nothing is checked or removed.
    private func sealButtonParts() -> (see: String, drop: String) {
        guard SealButtonVoice.onPage else { return ("Away", "Away") }
        return (SealButtonVoice.see, SealButtonVoice.drop)
    }

    private func sealButtonLine() -> String {
        let parts = sealButtonParts()
        return SealButtonAsk.line(see: parts.see, drop: parts.drop)
    }

    /// The Claude panel button, or a spoken "what does the claude panel button say", says Connect Claude Code or Disconnect.
    func sayPopButtons() {
        presentPopButtons(speak: true)
    }

    func answerPopButtons(speak: Bool) -> TurnResult {
        presentPopButtons(speak: speak)
        return TurnResult(spoken: popButtonLine())
    }

    private func presentPopButtons(speak: Bool) {
        let parts = popButtonParts()
        let line = PopButtonAsk.line(gate: parts.gate, code: parts.code)
        let plan = PopButtonDraw.plan(gate: parts.gate, code: parts.code)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Turn On rows and Claude button the menu panel draws. Nothing is opened or connected.
    private func popButtonParts() -> (gate: String, code: String) {
        PopButtonVoice.read()
    }

    private func popButtonLine() -> String {
        let parts = popButtonParts()
        return PopButtonAsk.line(gate: parts.gate, code: parts.code)
    }

    /// The dictation pill buttons, or a spoken "what does the dictation pill button say", say Cancel and Finish.
    func sayDoseButtons() {
        presentDoseButtons(speak: true)
    }

    func answerDoseButtons(speak: Bool) -> TurnResult {
        presentDoseButtons(speak: speak)
        return TurnResult(spoken: doseButtonLine())
    }

    private func presentDoseButtons(speak: Bool) {
        let parts = doseButtonParts()
        let line = DoseButtonAsk.line(see: parts.see, mark: parts.mark)
        let plan = DoseButtonDraw.plan(see: parts.see, mark: parts.mark)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Cancel and Finish buttons the dictation pill draws. Nothing is cancelled or finished.
    private func doseButtonParts() -> (see: String, mark: String) {
        guard RecorderPill.shared.isUp, let bar = notch.topBar else { return ("Away", "Away") }
        switch bar.dictationPhase {
        case .listening: return ("Up", "Live")
        case .transcribing: return ("Up", "Spin")
        case .rewriting: return ("Up", "Write")
        case .done: return ("Up", "Done")
        case .failed: return ("Up", "Fail")
        case .idle: return ("Away", "Away")
        }
    }

    private func doseButtonLine() -> String {
        let parts = doseButtonParts()
        return DoseButtonAsk.line(see: parts.see, mark: parts.mark)
    }

    /// The shelf remove button, or a spoken "what does the shelf remove button say", says Remove.
    func sayBinButtons() {
        presentBinButtons(speak: true)
    }

    func answerBinButtons(speak: Bool) -> TurnResult {
        presentBinButtons(speak: speak)
        return TurnResult(spoken: binButtonLine())
    }

    private func presentBinButtons(speak: Bool) {
        let parts = binButtonParts()
        let line = BinButtonAsk.line(see: parts.see, spot: parts.spot)
        let plan = BinButtonDraw.plan(see: parts.see, spot: parts.spot)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Remove button a loose shelf file draws. Nothing is removed.
    private func binButtonParts() -> (see: String, spot: String) {
        guard notch.model.presentation == .panel, let bar = notch.topBar, bar.selectedTab == .shelf else {
            return ("Away", "Away")
        }
        if BinButtonVoice.ribbon { return ("Ribbon", "Hidden") }
        if bar.shelf.isEmpty { return ("Empty", "Hidden") }
        let files: [TopBarModel.ShelfItem] = ShelfStacks.cells(bar.shelf).compactMap { cell in
            if case .item(let item) = cell { return item }
            return nil
        }
        guard !files.isEmpty else { return ("Stacks", "Hidden") }
        let shown = files.contains { bar.hovered == "s\($0.id)" }
        return ("Files", shown ? "Shown" : "Hidden")
    }

    private func binButtonLine() -> String {
        let parts = binButtonParts()
        return BinButtonAsk.line(see: parts.see, spot: parts.spot)
    }

    /// The notch reads the day aloud. The board built for that brief is drawn while Zeus says it.
    func sayTodayBrief(_ text: String) {
        guard let plan = TodayController.shared.board else {
            say(text)
            return
        }
        showExplainPlan(plan, speak: true)
        say(text)
        buddy.showCaption(plan.boltCaption(at: 0))
    }

    /// A clock time for a timed event, or "All day" when the request named a day and no hour.
    static func eventWhen(_ event: CalendarQuickAdd.Parsed) -> String {
        if event.isAllDay { return "All day" }
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: event.start)
    }

    /// The notch added an event. The screen shows Calendar, then the title, then the time, while Zeus says so.
    func sayAddedEvent(_ event: CalendarQuickAdd.Parsed) {
        let when = Self.eventWhen(event)
        let line = "Added \(event.title) to your calendar."
        guard let plan = CalendarEventDraw.plan(title: event.title, when: when) else {
            say(line)
            return
        }
        showExplainPlan(plan, speak: true)
        say(line)
        buddy.showCaption(plan.boltCaption(at: 0))
    }

    /// A notch add that did not finish. Access and calendar failures use their cards. Other notes stay on the field.
    func sayCalendarProblem(_ line: String) {
        if let visual = CalendarAccessDraw.from(line: line) {
            showExplainPlan(visual, speak: true)
            say(line)
            buddy.showCaption(visual.boltCaption(at: 0))
        } else if let visual = CalendarFailDraw.from(line: line) {
            showExplainPlan(visual, speak: true)
            say(line)
            buddy.showCaption(visual.boltCaption(at: 0))
        }
    }
}

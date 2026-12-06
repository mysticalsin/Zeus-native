import AppKit
import ZeusCore

@MainActor
extension VoiceTurnController {
    func answerProactiveSetup(speak: Bool) -> TurnResult {
        presentProactiveSetup(speak: speak)
        return TurnResult(spoken: proactiveSetupLine())
    }

    func presentProactiveSetup(speak: Bool) {
        let parts = proactiveSetupParts()
        let line = ProactiveSetupAsk.line(brief: parts.brief, due: parts.due)
        let plan = ProactiveSetupDraw.plan(brief: parts.brief, due: parts.due)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The morning brief and due to-dos. Both start off. Reading them does not show a brief or schedule a notice.
    private func proactiveSetupParts() -> (brief: String, due: String) {
        let settings = ProactiveSettings.shared
        return (settings.morningBrief ? "On" : "Off", settings.dueNudges ? "On" : "Off")
    }

    private func proactiveSetupLine() -> String {
        let parts = proactiveSetupParts()
        return ProactiveSetupAsk.line(brief: parts.brief, due: parts.due)
    }

    /// Automation, or a spoken "how's automation set", says Music, Spotify, Keynote, and PowerPoint. It does not ask macOS.
    func sayScriptSetup() {
        presentScriptSetup(speak: true)
    }

    func answerScriptSetup(speak: Bool) -> TurnResult {
        presentScriptSetup(speak: speak)
        return TurnResult(spoken: scriptSetupLine())
    }

    private func presentScriptSetup(speak: Bool) {
        let parts = scriptSetupParts()
        let line = ScriptSetupAsk.line(music: parts.music, spotify: parts.spotify, keynote: parts.keynote, powerpoint: parts.powerpoint)
        let plan = ScriptSetupDraw.plan(music: parts.music, spotify: parts.spotify, keynote: parts.keynote, powerpoint: parts.powerpoint)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The four scripted apps. A check never asks. An app that is not running is off.
    private func scriptSetupParts() -> (music: String, spotify: String, keynote: String, powerpoint: String) {
        func word(_ id: String) -> String {
            switch Automation.gate(id) {
            case .granted: "Allowed"
            case .notAsked: "Checking"
            case .denied, .appNotRunning: "Off"
            }
        }
        return (
            word("com.apple.Music"),
            word("com.spotify.client"),
            word("com.apple.iWork.Keynote"),
            word("com.microsoft.Powerpoint")
        )
    }

    private func scriptSetupLine() -> String {
        let parts = scriptSetupParts()
        return ScriptSetupAsk.line(music: parts.music, spotify: parts.spotify, keynote: parts.keynote, powerpoint: parts.powerpoint)
    }

    /// Offered agents, or a spoken "which agents are offered", say Claude Code and Codex. Nothing is connected or changed.
    func sayOfferSetup() {
        presentOfferSetup(speak: true)
    }

    func answerOfferSetup(speak: Bool) -> TurnResult {
        presentOfferSetup(speak: speak)
        return TurnResult(spoken: offerSetupLine())
    }

    private func presentOfferSetup(speak: Bool) {
        let parts = offerSetupParts()
        let line = OfferSetupAsk.line(claude: parts.claude, claudeLink: parts.claudeLink, codex: parts.codex, codexLink: parts.codexLink)
        let plan = OfferSetupDraw.plan(claude: parts.claude, claudeLink: parts.claudeLink, codex: parts.codex, codexLink: parts.codexLink)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether each agent is offered, and whether its connection is already in place. Reading them does not connect anything.
    private func offerSetupParts() -> (claude: String, claudeLink: String, codex: String, codexLink: String) {
        let store = SettingsStore.shared
        func offer(_ id: String) -> String { store.bool(id) ? "On" : "Off" }
        func link(_ on: Bool) -> String { on ? "Connected" : "Not connected" }
        return (
            offer("integrations.offerClaude"),
            link(OfferSetupVoice.claudeConnected()),
            offer("integrations.offerCodex"),
            link(OfferSetupVoice.codexConnected())
        )
    }

    private func offerSetupLine() -> String {
        let parts = offerSetupParts()
        return OfferSetupAsk.line(claude: parts.claude, claudeLink: parts.claudeLink, codex: parts.codex, codexLink: parts.codexLink)
    }

    /// Shared details, or a spoken "what does Zeus share", say project details, lyrics, and Chrome media. Nothing is fetched or changed.
    func sayShareSetup() {
        presentShareSetup(speak: true)
    }

    func answerShareSetup(speak: Bool) -> TurnResult {
        presentShareSetup(speak: speak)
        return TurnResult(spoken: shareSetupLine())
    }

    private func presentShareSetup(speak: Bool) {
        let parts = shareSetupParts()
        let line = ShareSetupAsk.line(details: parts.details, lyrics: parts.lyrics, chrome: parts.chrome)
        let plan = ShareSetupDraw.plan(details: parts.details, lyrics: parts.lyrics, chrome: parts.chrome)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether project details, synced lyrics, and Chrome media are on. Reading them does not fetch lyrics or open Chrome.
    private func shareSetupParts() -> (details: String, lyrics: String, chrome: String) {
        let store = SettingsStore.shared
        func bit(_ id: String) -> String { store.bool(id) ? "On" : "Off" }
        return (bit("privacy.details"), bit("privacy.lyrics"), bit("music.browserMedia"))
    }

    private func shareSetupLine() -> String {
        let parts = shareSetupParts()
        return ShareSetupAsk.line(details: parts.details, lyrics: parts.lyrics, chrome: parts.chrome)
    }

    /// Approval words, or a spoken "how are approval words set", say listening and whether each list is still the default. Custom words stay unspoken.
    func sayKeywordSetup() {
        presentKeywordSetup(speak: true)
    }

    func answerKeywordSetup(speak: Bool) -> TurnResult {
        presentKeywordSetup(speak: speak)
        return TurnResult(spoken: keywordSetupLine())
    }

    private func presentKeywordSetup(speak: Bool) {
        let parts = keywordSetupParts()
        let line = KeywordSetupAsk.line(listen: parts.listen, approve: parts.approve, deny: parts.deny, open: parts.open)
        let plan = KeywordSetupDraw.plan(listen: parts.listen, approve: parts.approve, deny: parts.deny, open: parts.open)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether listening is on, and whether each list still matches the catalog default. Reading them does not open the microphone.
    private func keywordSetupParts() -> (listen: String, approve: String, deny: String, open: String) {
        let store = SettingsStore.shared
        return (
            store.bool("voice.answers") ? "On" : "Off",
            KeywordSetupAsk.wordState(store.string("voice.approveWords"), default: KeywordSetupAsk.approveDefault),
            KeywordSetupAsk.wordState(store.string("voice.denyWords"), default: KeywordSetupAsk.denyDefault),
            KeywordSetupAsk.wordState(store.string("voice.openWords"), default: KeywordSetupAsk.openDefault)
        )
    }

    private func keywordSetupLine() -> String {
        let parts = keywordSetupParts()
        return KeywordSetupAsk.line(listen: parts.listen, approve: parts.approve, deny: parts.deny, open: parts.open)
    }

    /// System banners, or a spoken "how are system notifications set", say the Zeus switch, dismiss, and whether any apps are chosen. Nothing is requested.
    func sayBannerSetup() {
        presentBannerSetup(speak: true)
    }

    func answerBannerSetup(speak: Bool) -> TurnResult {
        presentBannerSetup(speak: speak)
        return TurnResult(spoken: bannerSetupLine())
    }

    private func presentBannerSetup(speak: Bool) {
        let parts = bannerSetupParts()
        let line = BannerSetupAsk.line(system: parts.system, dismiss: parts.dismiss, apps: parts.apps)
        let plan = BannerSetupDraw.plan(system: parts.system, dismiss: parts.dismiss, apps: parts.apps)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The system-notification switch, banner dismiss, and whether any apps are listed. Reading them does not ask macOS or name the apps.
    private func bannerSetupParts() -> (system: String, dismiss: String, apps: String) {
        let store = SettingsStore.shared
        func bit(_ id: String) -> String { store.bool(id) ? "On" : "Off" }
        let listed = store.string("notify.dismissApps").trimmingCharacters(in: .whitespacesAndNewlines)
        return (bit("notify.system"), bit("notify.replaceBanners"), listed.isEmpty ? "None" : "Chosen")
    }

    private func bannerSetupLine() -> String {
        let parts = bannerSetupParts()
        return BannerSetupAsk.line(system: parts.system, dismiss: parts.dismiss, apps: parts.apps)
    }

    /// Sound feedback, or a spoken "how is sound feedback set", says the master switch and the cue volume. Nothing is played.
    func sayFeedbackSetup() {
        presentFeedbackSetup(speak: true)
    }

    func answerFeedbackSetup(speak: Bool) -> TurnResult {
        presentFeedbackSetup(speak: speak)
        return TurnResult(spoken: feedbackSetupLine())
    }

    private func presentFeedbackSetup(speak: Bool) {
        let parts = feedbackSetupParts()
        let line = FeedbackSetupAsk.line(feedback: parts.feedback, volume: parts.volume)
        let plan = FeedbackSetupDraw.plan(feedback: parts.feedback, volume: parts.volume)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether cues play, and the percent the volume slider shows. Reading them does not play a sound.
    private func feedbackSetupParts() -> (feedback: String, volume: String) {
        let prefs = ExtraPreferences.shared
        let shown = min(max(prefs.soundVolume, 0), 100)
        return (prefs.soundsOn ? "On" : "Off", String(shown))
    }

    private func feedbackSetupLine() -> String {
        let parts = feedbackSetupParts()
        return FeedbackSetupAsk.line(feedback: parts.feedback, volume: parts.volume)
    }

    /// Dictation switches, or a spoken "is dictation enabled", say the switch, the sounds, and voice commands. Nothing is started.
    func sayDictateSwitch() {
        presentDictateSwitch(speak: true)
    }

    func answerDictateSwitch(speak: Bool) -> TurnResult {
        presentDictateSwitch(speak: speak)
        return TurnResult(spoken: dictateSwitchLine())
    }

    private func presentDictateSwitch(speak: Bool) {
        let parts = dictateSwitchParts()
        let line = DictateSwitchAsk.line(enabled: parts.enabled, sounds: parts.sounds, voice: parts.voice)
        let plan = DictateSwitchDraw.plan(enabled: parts.enabled, sounds: parts.sounds, voice: parts.voice)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether dictation is enabled, whether its sounds play, and whether voice commands use that engine. Reading them does not start dictation.
    private func dictateSwitchParts() -> (enabled: String, sounds: String, voice: String) {
        let settings = DictationSettings.shared
        func bit(_ on: Bool) -> String { on ? "On" : "Off" }
        return (bit(settings.enabled), bit(settings.sounds), bit(settings.engineForVoice))
    }

    private func dictateSwitchLine() -> String {
        let parts = dictateSwitchParts()
        return DictateSwitchAsk.line(enabled: parts.enabled, sounds: parts.sounds, voice: parts.voice)
    }

    /// Arrival lights, or a spoken "are airdrop lights on", say the two cues and whether the folders were asked. Nothing is listed.
    func sayArrivalLights() {
        presentArrivalLights(speak: true)
    }

    func answerArrivalLights(speak: Bool) -> TurnResult {
        presentArrivalLights(speak: speak)
        return TurnResult(spoken: arrivalLightsLine())
    }

    private func presentArrivalLights(speak: Bool) {
        let parts = arrivalLightsParts()
        let line = ArrivalLightsAsk.line(air: parts.air, downloads: parts.downloads, shot: parts.shot, desktop: parts.desktop)
        let plan = ArrivalLightsDraw.plan(air: parts.air, downloads: parts.downloads, shot: parts.shot, desktop: parts.desktop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The two switches, and the folder status that does not list a folder until the owner has already asked. Reading them does not ask macOS.
    private func arrivalLightsParts() -> (air: String, downloads: String, shot: String, desktop: String) {
        let store = SettingsStore.shared
        func bit(_ id: String) -> String { store.bool(id) ? "On" : "Off" }
        func folder(_ status: FolderAccess.Status) -> String {
            switch status {
            case .granted: "Allowed"
            case .notDetermined: "Not asked"
            case .denied: "Not allowed"
            }
        }
        return (
            bit("lights.airDrop"),
            folder(FolderAccess.status(for: .downloads)),
            bit("lights.screenshot"),
            folder(FolderAccess.status(for: .desktop))
        )
    }

    private func arrivalLightsLine() -> String {
        let parts = arrivalLightsParts()
        return ArrivalLightsAsk.line(air: parts.air, downloads: parts.downloads, shot: parts.shot, desktop: parts.desktop)
    }

    /// The halo wash, or a spoken "does the halo match the wallpaper", says the match and the edge wave. Nothing is sampled or flashed.
    func sayHaloWash() {
        presentHaloWash(speak: true)
    }

    func answerHaloWash(speak: Bool) -> TurnResult {
        presentHaloWash(speak: speak)
        return TurnResult(spoken: haloWashLine())
    }

    private func presentHaloWash(speak: Bool) {
        let parts = haloWashParts()
        let line = HaloWashAsk.line(wallpaper: parts.wallpaper, edge: parts.edge)
        let plan = HaloWashDraw.plan(wallpaper: parts.wallpaper, edge: parts.edge)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether the halo matches the wallpaper, and whether the edge wave is on. Reading them does not sample the desktop.
    private func haloWashParts() -> (wallpaper: String, edge: String) {
        let store = SettingsStore.shared
        func bit(_ id: String) -> String { store.bool(id) ? "On" : "Off" }
        return (bit("halo.wallpaper"), bit("halo.edgeWave"))
    }

    private func haloWashLine() -> String {
        let parts = haloWashParts()
        return HaloWashAsk.line(wallpaper: parts.wallpaper, edge: parts.edge)
    }

    /// Per-app sound, or a spoken "is per-app sound on", says the switch and whether any saved apps are shaped. Nothing is tapped.
    func sayBandSetup() {
        presentBandSetup(speak: true)
    }

    func answerBandSetup(speak: Bool) -> TurnResult {
        presentBandSetup(speak: speak)
        return TurnResult(spoken: bandSetupLine())
    }

    private func presentBandSetup(speak: Bool) {
        let parts = bandSetupParts()
        let line = BandSetupAsk.line(shape: parts.shape, saved: parts.saved, shaped: parts.shaped)
        let plan = BandSetupDraw.plan(shape: parts.shape, saved: parts.saved, shaped: parts.shaped)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The switch and the saved book. Reading the book does not start a tap or speak an app name.
    private func bandSetupParts() -> (shape: String, saved: String, shaped: String) {
        let shape = SettingsStore.shared.bool("audio.equaliser") ? "On" : "Off"
        let decoded = AppSoundBook.decode(UserDefaults.standard.data(forKey: AppSoundBook.storageKey))
        if decoded.failed { return (shape, "Unreadable", "None") }
        if decoded.book.apps.isEmpty { return (shape, "None", "None") }
        let shaped = decoded.book.apps.values.contains { $0.shapes } ? "Some" : "None"
        return (shape, "Chosen", shaped)
    }

    private func bandSetupLine() -> String {
        let parts = bandSetupParts()
        return BandSetupAsk.line(shape: parts.shape, saved: parts.saved, shaped: parts.shaped)
    }

    /// Halo measures, or a spoken "how strong is the entrance", say strength, speed, and thickness. Nothing is played.
    func sayHaloMeasure() {
        presentHaloMeasure(speak: true)
    }

    func answerHaloMeasure(speak: Bool) -> TurnResult {
        presentHaloMeasure(speak: speak)
        return TurnResult(spoken: haloMeasureLine())
    }

    private func presentHaloMeasure(speak: Bool) {
        let parts = haloMeasureParts()
        let line = HaloMeasureAsk.line(strength: parts.strength, speed: parts.speed, thick: parts.thick)
        let plan = HaloMeasureDraw.plan(strength: parts.strength, speed: parts.speed, thick: parts.thick)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The three slider values, clamped to the ranges the controls show. Reading them does not play the entrance.
    private func haloMeasureParts() -> (strength: String, speed: String, thick: String) {
        let store = SettingsStore.shared
        func shown(_ id: String, _ low: Double, _ high: Double) -> String {
            String(Int(min(max(store.double(id), low), high)))
        }
        return (shown("halo.intensity", 50, 150), shown("halo.speed", 50, 200), shown("halo.thickness", 100, 200))
    }

    private func haloMeasureLine() -> String {
        let parts = haloMeasureParts()
        return HaloMeasureAsk.line(strength: parts.strength, speed: parts.speed, thick: parts.thick)
    }

    /// Tiling gaps, or a spoken "how are the tiling gaps", say the two gaps and the split. Nothing is moved.
    func sayTilingGaps() {
        presentTilingGaps(speak: true)
    }

    func answerTilingGaps(speak: Bool) -> TurnResult {
        presentTilingGaps(speak: speak)
        return TurnResult(spoken: tilingGapLine())
    }

    private func presentTilingGaps(speak: Bool) {
        let parts = tilingGapParts()
        let line = TilingGapAsk.line(between: parts.between, edge: parts.edge, split: parts.split)
        let plan = TilingGapDraw.plan(between: parts.between, edge: parts.edge, split: parts.split)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The three layout sliders, clamped to the ranges the controls show. Reading them does not move a window.
    private func tilingGapParts() -> (between: String, edge: String, split: String) {
        let store = SettingsStore.shared
        func shown(_ id: String, _ low: Double, _ high: Double, _ fallback: Double) -> String {
            let raw = Double(store.string(id)).flatMap { $0.isFinite ? $0 : nil } ?? fallback
            return String(Int(min(max(raw, low), high)))
        }
        return (shown("tiling.innerGap", 0, 64, 8), shown("tiling.outerGap", 0, 64, 8), shown("tiling.splitRatio", 30, 70, 50))
    }

    private func tilingGapLine() -> String {
        let parts = tilingGapParts()
        return TilingGapAsk.line(between: parts.between, edge: parts.edge, split: parts.split)
    }

    /// The hotspot, or a spoken "how is the hotspot set", says whether a name and a password are saved. Neither is spoken.
    func sayHotspotSetup() {
        presentHotspotSetup(speak: true)
    }

    func answerHotspotSetup(speak: Bool) -> TurnResult {
        presentHotspotSetup(speak: speak)
        return TurnResult(spoken: hotspotSetupLine())
    }

    private func presentHotspotSetup(speak: Bool) {
        let parts = hotspotSetupParts()
        let line = HotspotSetupAsk.line(name: parts.name, password: parts.password)
        let plan = HotspotSetupDraw.plan(name: parts.name, password: parts.password)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether a name is stored, and whether launch already found a password. Reading them does not join a network or open the Keychain.
    private func hotspotSetupParts() -> (name: String, password: String) {
        let insomnia = InsomniaController.shared
        let named = insomnia.hotspotSSID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "None" : "Chosen"
        return (named, insomnia.hasHotspotPassword ? "Saved" : "None")
    }

    private func hotspotSetupLine() -> String {
        let parts = hotspotSetupParts()
        return HotspotSetupAsk.line(name: parts.name, password: parts.password)
    }

    /// The world clock and countdown, or a spoken "how is the world clock set", say the city choice, the title, and the day. The title and the city list stay unspoken.
    func sayHomeLater() {
        presentHomeLater(speak: true)
    }

    func answerHomeLater(speak: Bool) -> TurnResult {
        presentHomeLater(speak: speak)
        return TurnResult(spoken: homeLaterLine())
    }

    private func presentHomeLater(speak: Bool) {
        let parts = homeLaterParts()
        let line = HomeLaterAsk.line(cities: parts.cities, title: parts.title, day: parts.day)
        let plan = HomeLaterDraw.plan(cities: parts.cities, title: parts.title, day: parts.day)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The stored city list, title, and day. Reading them does not change Home or speak the title.
    private func homeLaterParts() -> (cities: String, title: String, day: String) {
        let store = SettingsStore.shared
        let zones = store.string("home.worldClock.zones").trimmingCharacters(in: .whitespacesAndNewlines)
        let cities: String
        if zones.isEmpty { cities = "None" }
        else if zones == HomeLaterAsk.defaultCities { cities = "Default" }
        else { cities = "Custom" }
        let title = store.string("home.countdown.title").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "None" : "Set"
        let dayRaw = store.string("home.countdown.date").trimmingCharacters(in: .whitespacesAndNewlines)
        return (cities, title, dayRaw.isEmpty ? "None" : dayRaw)
    }

    private func homeLaterLine() -> String {
        let parts = homeLaterParts()
        return HomeLaterAsk.line(cities: parts.cities, title: parts.title, day: parts.day)
    }

    /// Voice keys, or a spoken "which voice keys are saved", say whether each cloud voice has a key. The keys stay unspoken.
    func sayVoiceKeys() {
        presentVoiceKeys(speak: true)
    }

    func answerVoiceKeys(speak: Bool) -> TurnResult {
        presentVoiceKeys(speak: speak)
        return TurnResult(spoken: voiceKeyLine())
    }

    private func presentVoiceKeys(speak: Bool) {
        let parts = voiceKeyParts()
        let line = VoiceKeyAsk.line(eleven: parts.eleven, openAI: parts.openAI, gemini: parts.gemini)
        let plan = VoiceKeyDraw.plan(eleven: parts.eleven, openAI: parts.openAI, gemini: parts.gemini)
        deliverCardPlayhead(plan, kind: .voice, line: line, title: "Keys", speak: speak)
    }

    /// The saved flags the voice page already shows. Reading them does not save, remove, or speak a key.
    private func voiceKeyParts() -> (eleven: String, openAI: String, gemini: String) {
        let voice = VoiceSettings.shared
        func mark(_ saved: Bool) -> String { saved ? "Saved" : "None" }
        return (mark(voice.elevenKeySaved), mark(voice.openAIKeySaved), mark(voice.geminiKeySaved))
    }

    private func voiceKeyLine() -> String {
        let parts = voiceKeyParts()
        return VoiceKeyAsk.line(eleven: parts.eleven, openAI: parts.openAI, gemini: parts.gemini)
    }

    /// Update settings, or a spoken "are automatic updates on", say the check and whether a feed is set. Nothing is fetched.
    func sayUpdateSetup() {
        presentUpdateSetup(speak: true)
    }

    func answerUpdateSetup(speak: Bool) -> TurnResult {
        presentUpdateSetup(speak: speak)
        return TurnResult(spoken: updateSetupLine())
    }

    private func presentUpdateSetup(speak: Bool) {
        let parts = updateSetupParts()
        let line = UpdateSetupAsk.line(check: parts.check, feed: parts.feed)
        let plan = UpdateSetupDraw.plan(check: parts.check, feed: parts.feed)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether automatic checks are on, and whether a feed address is stored. Reading them does not fetch or speak the address.
    private func updateSetupParts() -> (check: String, feed: String) {
        let store = SettingsStore.shared
        let feed = store.string("about.updateFeedURL").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "None" : "Set"
        return (store.bool("about.autoUpdate") ? "On" : "Off", feed)
    }

    private func updateSetupLine() -> String {
        let parts = updateSetupParts()
        return UpdateSetupAsk.line(check: parts.check, feed: parts.feed)
    }

    /// Voice tuning, or a spoken "how is the voice tuned", says quality, effect strength, and Kokoro pace. Nothing is played.
    func sayVoiceTune() {
        presentVoiceTune(speak: true)
    }

    func answerVoiceTune(speak: Bool) -> TurnResult {
        presentVoiceTune(speak: speak)
        return TurnResult(spoken: voiceTuneLine())
    }

    private func presentVoiceTune(speak: Bool) {
        let parts = voiceTuneParts()
        let line = VoiceTuneAsk.line(quality: parts.quality, effect: parts.effect, pace: parts.pace)
        let plan = VoiceTuneDraw.plan(quality: parts.quality, effect: parts.effect, pace: parts.pace)
        deliverCardPlayhead(plan, kind: .voice, line: line, title: "Tune", speak: speak)
    }

    /// The quality menu, the effect percent, and the Kokoro pace. Reading them does not play a voice or open a key.
    private func voiceTuneParts() -> (quality: String, effect: String, pace: String) {
        let quality = ElevenLabsQuality.resolve(stored: UserDefaults.standard.string(forKey: ElevenLabsQuality.defaultsKey)).title
        let effect = String(Int(UltronEffectParameters.percent(fromIntensity: UltronVoiceEffect.intensity)))
        let stored = UserDefaults.standard.object(forKey: "voice.kokoro.speed") as? Double
        let pace = min(max(stored ?? 0.88, 0.7), 1.3)
        return (quality, effect, String(format: "%.2f", pace))
    }

    private func voiceTuneLine() -> String {
        let parts = voiceTuneParts()
        return VoiceTuneAsk.line(quality: parts.quality, effect: parts.effect, pace: parts.pace)
    }

    /// Dictation's microphone, or a spoken "which dictation microphone", says the input and the cue volume. Nothing is scanned or played.
    func sayDictateHear() {
        presentDictateHear(speak: true)
    }

    func answerDictateHear(speak: Bool) -> TurnResult {
        presentDictateHear(speak: speak)
        return TurnResult(spoken: dictateHearLine())
    }

    private func presentDictateHear(speak: Bool) {
        let parts = dictateHearParts()
        let line = DictateHearAsk.line(input: parts.input, cue: parts.cue)
        let plan = DictateHearDraw.plan(input: parts.input, cue: parts.cue)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The stored microphone and the cue percent. An unloaded device list is not a scan, and a name is never spoken.
    private func dictateHearParts() -> (input: String, cue: String) {
        let settings = DictationSettings.shared
        let uid = settings.microphoneUID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let input: String
        if uid.isEmpty {
            input = "System default"
        } else {
            let devices = MicrophoneTester.shared.devices
            if devices.isEmpty || devices.contains(where: { $0.uid == uid }) { input = "Chosen" }
            else { input = "Unavailable" }
        }
        return (input, String(DictationCueSynth.clampedVolume(settings.cueVolume)))
    }

    private func dictateHearLine() -> String {
        let parts = dictateHearParts()
        return DictateHearAsk.line(input: parts.input, cue: parts.cue)
    }

    /// Command-line control, or a spoken "how is command line control set", says the switch and the reset notice. Nothing is changed.
    func sayCommandSetup() {
        presentCommandSetup(speak: true)
    }

    func answerCommandSetup(speak: Bool) -> TurnResult {
        presentCommandSetup(speak: speak)
        return TurnResult(spoken: commandSetupLine())
    }

    private func presentCommandSetup(speak: Bool) {
        let parts = commandSetupParts()
        let line = CommandSetupAsk.line(control: parts.control, notice: parts.notice)
        let plan = CommandSetupDraw.plan(control: parts.control, notice: parts.notice)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether the switch is on, and whether the reset notice is still stored. Reading them does not turn it on or dismiss the notice.
    private func commandSetupParts() -> (control: String, notice: String) {
        let control = CLIGateStore.isEnabled(Keychain.store) ? "On" : "Off"
        let notice = CLIGateStore.noticePending(defaults: .standard) ? "Waiting" : "Clear"
        return (control, notice)
    }

    private func commandSetupLine() -> String {
        let parts = commandSetupParts()
        return CommandSetupAsk.line(control: parts.control, notice: parts.notice)
    }

    /// The closed notch, or a spoken "how low is the top bar", says the drop and the waves' sensitivity. Nothing is moved.
    func sayNotchFit() {
        presentNotchFit(speak: true)
    }

    func answerNotchFit(speak: Bool) -> TurnResult {
        presentNotchFit(speak: speak)
        return TurnResult(spoken: notchFitLine())
    }

    private func presentNotchFit(speak: Bool) {
        let parts = notchFitParts()
        let line = NotchFitAsk.line(bar: parts.bar, waves: parts.waves)
        let plan = NotchFitDraw.plan(bar: parts.bar, waves: parts.waves)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The drop the top-bar slider shows, and the waves sensitivity. Reading them does not move the bar.
    private func notchFitParts() -> (bar: String, waves: String) {
        let drop = Int(TopBarPosition.clamped(TopBarPositionModel.shared.offset))
        let waves = Int(min(max(SettingsStore.shared.double("waves.sensitivity"), 50), 200))
        return (String(drop), String(waves))
    }

    private func notchFitLine() -> String {
        let parts = notchFitParts()
        return NotchFitAsk.line(bar: parts.bar, waves: parts.waves)
    }

    /// Muted apps and trusted chats, or a spoken "how many apps are muted", say the two counts. Names stay unspoken.
    func sayQuietSetup() {
        presentQuietSetup(speak: true)
    }

    func answerQuietSetup(speak: Bool) -> TurnResult {
        presentQuietSetup(speak: speak)
        return TurnResult(spoken: quietSetupLine())
    }

    private func presentQuietSetup(speak: Bool) {
        let parts = quietSetupParts()
        let line = QuietSetupAsk.line(muted: parts.muted, trusted: parts.trusted)
        let plan = QuietSetupDraw.plan(muted: parts.muted, trusted: parts.trusted)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// How many apps are muted, and how many chats are trusted. Reading them does not unmute, clear, or speak a name.
    private func quietSetupParts() -> (muted: String, trusted: String) {
        let muted = NotificationPeekRules.mutedSet(SettingsStore.shared.string("notify.mutedApps")).count
        let trusted = TrustedChatStore.shared.entries.count
        return (String(muted), String(trusted))
    }

    private func quietSetupLine() -> String {
        let parts = quietSetupParts()
        return QuietSetupAsk.line(muted: parts.muted, trusted: parts.trusted)
    }

    /// The lid-closed rule, or a spoken "how is the admin rule set", says whether it is ready and how many apps freeze. Names stay unspoken.
    func sayFreezeSetup() {
        presentFreezeSetup(speak: true)
    }

    func answerFreezeSetup(speak: Bool) -> TurnResult {
        presentFreezeSetup(speak: speak)
        return TurnResult(spoken: freezeSetupLine())
    }

    private func presentFreezeSetup(speak: Bool) {
        let parts = freezeSetupParts()
        let line = FreezeSetupAsk.line(rule: parts.rule, frozen: parts.frozen)
        let plan = FreezeSetupDraw.plan(rule: parts.rule, frozen: parts.frozen)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The cached rule status and the frozen count. Reading them does not install the rule or list app names.
    private func freezeSetupParts() -> (rule: String, frozen: String) {
        let insomnia = InsomniaController.shared
        let rule: String
        switch insomnia.setup {
        case .installed: rule = "Ready"
        case .notInstalled: rule = "Not set up"
        case .needsRepair: rule = "Needs repair"
        }
        return (rule, String(min(insomnia.freezeBundleIDs.count, 999)))
    }

    private func freezeSetupLine() -> String {
        let parts = freezeSetupParts()
        return FreezeSetupAsk.line(rule: parts.rule, frozen: parts.frozen)
    }

    /// What always asks, or a spoken "what always asks", says the extra-word count and the built-in list. The words stay unspoken.
    func sayAskWords() {
        presentAskWords(speak: true)
    }

    func answerAskWords(speak: Bool) -> TurnResult {
        presentAskWords(speak: speak)
        return TurnResult(spoken: askWordsLine())
    }

    private func presentAskWords(speak: Bool) {
        let parts = askWordsParts()
        let line = AskWordsAsk.line(extra: parts.extra, builtIn: parts.builtIn)
        let plan = AskWordsDraw.plan(extra: parts.extra, builtIn: parts.builtIn)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// How many extra words are stored. Reading them does not start a web task or speak the words.
    private func askWordsParts() -> (extra: String, builtIn: String) {
        let count = min(AskWordsAsk.extraCount(SettingsStore.shared.string("browserAgent.alwaysAsk")), 99)
        return (String(count), "Always")
    }

    private func askWordsLine() -> String {
        let parts = askWordsParts()
        return AskWordsAsk.line(extra: parts.extra, builtIn: parts.builtIn)
    }

    /// Apps tiling leaves out, or a spoken "which apps does tiling leave out", says whether any are listed and how many. Bundle ids stay unspoken.
    func sayLeftOut() {
        presentLeftOut(speak: true)
    }

    func answerLeftOut(speak: Bool) -> TurnResult {
        presentLeftOut(speak: speak)
        return TurnResult(spoken: leftOutLine())
    }

    private func presentLeftOut(speak: Bool) {
        let parts = leftOutParts()
        let line = LeftOutAsk.line(list: parts.list, count: parts.count)
        let plan = LeftOutDraw.plan(list: parts.list, count: parts.count)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// How many bundle ids are listed. Reading them does not move a window or speak an id.
    private func leftOutParts() -> (list: String, count: String) {
        let count = min(LeftOutAsk.appCount(SettingsStore.shared.string("tiling.excludedApps")), 99)
        return (count == 0 ? "None" : "Some", String(count))
    }

    private func leftOutLine() -> String {
        let parts = leftOutParts()
        return LeftOutAsk.line(list: parts.list, count: parts.count)
    }

    /// The separate browser, or a spoken "how is the separate browser set", says uv, browser-use, Chromium, and the site limit. Nothing is downloaded.
    func saySeparateBrowser() {
        presentSeparateBrowser(speak: true)
    }

    func answerSeparateBrowser(speak: Bool) -> TurnResult {
        presentSeparateBrowser(speak: speak)
        return TurnResult(spoken: separateBrowserLine())
    }

    private func presentSeparateBrowser(speak: Bool) {
        let parts = separateBrowserParts()
        let line = SeparateBrowserAsk.line(uv: parts.uv, package: parts.package, browser: parts.browser, sites: parts.sites)
        let plan = SeparateBrowserDraw.plan(uv: parts.uv, package: parts.package, browser: parts.browser, sites: parts.sites)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The status already on the page, and the site count. Reading them does not download, launch, or speak a path or a site.
    private func separateBrowserParts() -> (uv: String, package: String, browser: String, sites: String) {
        let tool: (Bool) -> String = { $0 ? "Ready" : "Missing" }
        let uv: String
        let package: String
        let browser: String
        if let status = BrowserUseSetupModel.shared.status {
            uv = tool(status.uvPath != nil)
            package = tool(status.packageCached)
            browser = tool(status.browserPath != nil)
        } else {
            uv = "Not checked"
            package = "Not checked"
            browser = "Not checked"
        }
        let count = SeparateBrowserAsk.siteCount(SettingsStore.shared.string("browserAgent.allowedDomains"))
        let sites = count == 0 ? "Any" : String(min(count, 99))
        return (uv, package, browser, sites)
    }

    private func separateBrowserLine() -> String {
        let parts = separateBrowserParts()
        return SeparateBrowserAsk.line(uv: parts.uv, package: parts.package, browser: parts.browser, sites: parts.sites)
    }

    /// The vocabulary, or a spoken "how is the vocabulary set", says how many words and replacements are saved. The words stay unspoken.
    func sayVocabSetup() {
        presentVocabSetup(speak: true)
    }

    func answerVocabSetup(speak: Bool) -> TurnResult {
        presentVocabSetup(speak: speak)
        return TurnResult(spoken: vocabSetupLine())
    }

    private func presentVocabSetup(speak: Bool) {
        let parts = vocabSetupParts()
        let line = VocabSetupAsk.line(words: parts.words, fixes: parts.fixes)
        let plan = VocabSetupDraw.plan(words: parts.words, fixes: parts.fixes)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved word count and replacement count. Reading them does not save the vocabulary or speak a word.
    private func vocabSetupParts() -> (words: String, fixes: String) {
        let vocabulary = DictationHub.shared.controller?.vocabulary ?? Vocabulary()
        return (String(min(vocabulary.words.count, 999)), String(min(vocabulary.replacements.count, 999)))
    }

    private func vocabSetupLine() -> String {
        let parts = vocabSetupParts()
        return VocabSetupAsk.line(words: parts.words, fixes: parts.fixes)
    }

    /// Narration, or a spoken "how is narration set", says the voice, microphone, caption mode, and Whisper. Names stay unspoken.
    func sayExplainHear() {
        presentExplainHear(speak: true)
    }

    func answerExplainHear(speak: Bool) -> TurnResult {
        presentExplainHear(speak: speak)
        return TurnResult(spoken: explainHearLine())
    }

    private func presentExplainHear(speak: Bool) {
        let parts = explainHearParts()
        let line = ExplainHearAsk.line(voice: parts.voice, mic: parts.mic, caption: parts.caption, whisper: parts.whisper)
        let plan = ExplainHearDraw.plan(voice: parts.voice, mic: parts.mic, caption: parts.caption, whisper: parts.whisper)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved narration voice, the open explanation's microphone, caption mode, and Whisper.
    /// An empty device list is not a scan. A voice name and a device name are never spoken.
    private func explainHearParts() -> (voice: String, mic: String, caption: String, whisper: String) {
        let stored = UserDefaults.standard.string(forKey: ExplanationSystemVoices.preferenceKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let voice: String
        if stored.isEmpty {
            voice = "System default"
        } else if ExplanationSystemVoices.installed().contains(where: { $0.id == stored }) {
            voice = "Chosen"
        } else {
            voice = "Unavailable"
        }
        let uid = ExplainHearVoice.microphoneUID()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let mic: String
        if uid.isEmpty {
            mic = "System default"
        } else {
            let devices = MicrophoneListModel.shared.devices
            if devices.isEmpty || devices.contains(where: { $0.uid == uid }) { mic = "Chosen" }
            else { mic = "Unavailable" }
        }
        return (voice, mic, ExplainHearVoice.captionOn() ? "On" : "Off", ExplainHearVoice.whisperOn() ? "On" : "Off")
    }

    private func explainHearLine() -> String {
        let parts = explainHearParts()
        return ExplainHearAsk.line(voice: parts.voice, mic: parts.mic, caption: parts.caption, whisper: parts.whisper)
    }

    /// The pointing trail, or a spoken "how is the pointing trail set", says pointing, the ink, screenshots, and typed questions.
    func sayPointTrail() {
        presentPointTrail(speak: true)
    }

    func answerPointTrail(speak: Bool) -> TurnResult {
        presentPointTrail(speak: speak)
        return TurnResult(spoken: pointTrailLine())
    }

    private func presentPointTrail(speak: Bool) {
        let parts = pointTrailParts()
        let line = PointTrailAsk.line(point: parts.point, ink: parts.ink, shot: parts.shot, type: parts.type)
        let plan = PointTrailDraw.plan(point: parts.point, ink: parts.ink, shot: parts.shot, type: parts.type)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Pointing, the trail, screenshots, and typed questions. Reading them does not start a turn or send a picture.
    private func pointTrailParts() -> (point: String, ink: String, shot: String, type: String) {
        func flag(_ on: Bool) -> String { on ? "On" : "Off" }
        return (flag(PointingSettings.enabled), flag(PointingSettings.drawWhileHeld),
                flag(PointingSettings.sendScreenshot), flag(PointingSettings.textEntry))
    }

    private func pointTrailLine() -> String {
        let parts = pointTrailParts()
        return PointTrailAsk.line(point: parts.point, ink: parts.ink, shot: parts.shot, type: parts.type)
    }

    /// Talk sight, or a spoken "how is talk sight set", says whether talk can see the screen and draw on it.
    func sayTalkSight() {
        presentTalkSight(speak: true)
    }

    func answerTalkSight(speak: Bool) -> TurnResult {
        presentTalkSight(speak: speak)
        return TurnResult(spoken: talkSightLine())
    }

    private func presentTalkSight(speak: Bool) {
        let parts = talkSightParts()
        let line = TalkSightAsk.line(see: parts.see, draw: parts.draw)
        let plan = TalkSightDraw.plan(see: parts.see, draw: parts.draw)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Seeing the screen, and drawing while an answer is spoken. Reading them does not capture or draw.
    private func talkSightParts() -> (see: String, draw: String) {
        func flag(_ on: Bool) -> String { on ? "On" : "Off" }
        return (flag(FeatureSettings.talkSeeScreen()), flag(FeatureSettings.talkDrawOnScreen()))
    }

    private func talkSightLine() -> String {
        let parts = talkSightParts()
        return TalkSightAsk.line(see: parts.see, draw: parts.draw)
    }

    /// The drawn notch size, or a spoken "how big is the drawn notch", says the width, height, and place. Calibration does not start.
    func sayDrawnSize() {
        presentDrawnSize(speak: true)
    }

    func answerDrawnSize(speak: Bool) -> TurnResult {
        presentDrawnSize(speak: speak)
        return TurnResult(spoken: drawnSizeLine())
    }

    private func presentDrawnSize(speak: Bool) {
        let parts = drawnSizeParts()
        let line = DrawnSizeAsk.line(width: parts.width, height: parts.height, place: parts.place)
        let plan = DrawnSizeDraw.plan(width: parts.width, height: parts.height, place: parts.place)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The shape on the card, or the saved shape when nothing is being adjusted. Reading it does not calibrate.
    private func drawnSizeParts() -> (width: String, height: String, place: String) {
        let shape = DrawnNotchModel.shared.shown
        return (String(Int(shape.width)), String(Int(shape.height)), DrawnNotchLimits.positionText(shape.offset))
    }

    private func drawnSizeLine() -> String {
        let parts = drawnSizeParts()
        return DrawnSizeAsk.line(width: parts.width, height: parts.height, place: parts.place)
    }

    /// Who pointing asks, or a spoken "which pointing provider", says the provider and whether dictation uses Fn and Control.
    func sayPointRoute() {
        presentPointRoute(speak: true)
    }

    func answerPointRoute(speak: Bool) -> TurnResult {
        presentPointRoute(speak: speak)
        return TurnResult(spoken: pointRouteLine())
    }

    private func presentPointRoute(speak: Bool) {
        let parts = pointRouteParts()
        let line = PointRouteAsk.line(who: parts.who, fn: parts.fn)
        let plan = PointRouteDraw.plan(who: parts.who, fn: parts.fn)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The provider menu and the Fn Control switch. An unknown provider is Auto, the same as the menu's reader.
    /// Reading them does not probe a provider or change the dictation key.
    private func pointRouteParts() -> (who: String, fn: String) {
        let stored = FeatureSettings.string("pointing.provider", default: "Auto")
        let choice = PointingProviderChoice(setting: stored)
        let who = PointingProviderChoice.settingTitles.first { $0.value == choice }?.key ?? "Auto"
        return (who, PointingSettings.dictationFnControl ? "On" : "Off")
    }

    private func pointRouteLine() -> String {
        let parts = pointRouteParts()
        return PointRouteAsk.line(who: parts.who, fn: parts.fn)
    }

    /// The companion, or a spoken "how is the companion set", says Classic or Orb and whether the notch shows Glyphs or Zeus.
    func sayCompanion() {
        presentCompanion(speak: true)
    }

    func answerCompanion(speak: Bool) -> TurnResult {
        presentCompanion(speak: speak)
        return TurnResult(spoken: companionLine())
    }

    private func presentCompanion(speak: Bool) {
        let parts = companionParts()
        let line = CompanionAsk.line(look: parts.look, face: parts.face)
        let plan = CompanionDraw.plan(look: parts.look, face: parts.face)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved persona and the agent face. An unknown persona is Classic. Reading them does not change either.
    private func companionParts() -> (look: String, face: String) {
        let look = PersonaCatalog.current().displayName
        let mascot = UserDefaults.standard.object(forKey: "avatar.alwaysInNotch") as? Bool ?? true
        return (look, mascot ? "Zeus" : "Glyphs")
    }

    private func companionLine() -> String {
        let parts = companionParts()
        return CompanionAsk.line(look: parts.look, face: parts.face)
    }

    /// Any LLM, or a spoken "how is any llm set", says whether an address, a model, and a key are set, and where the link goes.
    func sayGateway() {
        presentGateway(speak: true)
    }

    func answerGateway(speak: Bool) -> TurnResult {
        presentGateway(speak: speak)
        return TurnResult(spoken: gatewayLine())
    }

    private func presentGateway(speak: Bool) {
        let parts = gatewayParts()
        let line = GatewayAsk.line(address: parts.address, model: parts.model, key: parts.key, link: parts.link)
        let plan = GatewayDraw.plan(address: parts.address, model: parts.model, key: parts.key, link: parts.link)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved endpoint. The address, the model name, and the key are never spoken. Reading them does not test or save.
    private func gatewayParts() -> (address: String, model: String, key: String, link: String) {
        let config = UserDefaults.standard.data(forKey: AnyLLMConfig.defaultsKey)
            .flatMap { try? JSONDecoder().decode(AnyLLMConfig.self, from: $0) } ?? AnyLLMConfig()
        let address = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "None" : "Set"
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "None" : "Set"
        let state = AnyLLMConfig.credentialState(secret: Keychain.get(AnyLLMConfig.keyAccount),
                                                 boundOrigin: Keychain.get(AnyLLMConfig.originAccount), config: config)
        let key: String
        switch state {
        case .ready: key = "Saved"
        case .needsReentry: key = "Again"
        case .absent: key = "None"
        }
        let link: String
        if config.isInsecureRemote {
            link = "Blocked"
        } else if let host = config.chatURL?.host, AnyLLMEndpointPolicy.isLoopback(host) {
            link = "Local"
        } else if config.chatURL != nil {
            link = "Remote"
        } else {
            link = "Off"
        }
        return (address, model, key, link)
    }

    private func gatewayLine() -> String {
        let parts = gatewayParts()
        return GatewayAsk.line(address: parts.address, model: parts.model, key: parts.key, link: parts.link)
    }

    /// The chat model, or a spoken "which chat model", says the menu's model and whether that provider has a key.
    func sayChatModel() {
        presentChatModel(speak: true)
    }

    func answerChatModel(speak: Bool) -> TurnResult {
        presentChatModel(speak: speak)
        return TurnResult(spoken: chatModelLine())
    }

    private func presentChatModel(speak: Bool) {
        let parts = chatModelParts()
        let line = ChatModelAsk.line(model: parts.model, key: parts.key)
        let plan = ChatModelDraw.plan(model: parts.model, key: parts.key)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The model the menu shows, and whether its provider has a saved key. Claude needs none. The key is never spoken.
    private func chatModelParts() -> (model: String, key: String) {
        let store = SettingsStore.shared
        let provider = store.string("assistant.provider")
        let choices: [String]
        let key: String
        switch provider {
        case "OpenAI":
            choices = AssistantAccount.Provider.openAI.models
            key = AssistantAccount.shared.saved.contains(.openAI) ? "Saved" : "None"
        case "Anthropic":
            choices = AssistantAccount.Provider.anthropic.models
            key = AssistantAccount.shared.saved.contains(.anthropic) ? "Saved" : "None"
        default:
            choices = ["Claude Code default"]
            key = "Built-in"
        }
        let stored = store.string("assistant.model")
        return (choices.contains(stored) ? stored : choices[0], key)
    }

    private func chatModelLine() -> String {
        let parts = chatModelParts()
        return ChatModelAsk.line(model: parts.model, key: parts.key)
    }

    /// Kokoro, or a spoken "how is kokoro set", says whether the model is on this Mac and which voice is chosen.
    func sayKokoroSetup() {
        presentKokoroSetup(speak: true)
    }

    func answerKokoroSetup(speak: Bool) -> TurnResult {
        presentKokoroSetup(speak: speak)
        return TurnResult(spoken: kokoroSetupLine())
    }

    private func presentKokoroSetup(speak: Bool) {
        let parts = kokoroSetupParts()
        let line = KokoroSetupAsk.line(setup: parts.setup, voice: parts.voice)
        let plan = KokoroSetupDraw.plan(setup: parts.setup, voice: parts.voice)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The model files and the saved voice. An unknown voice is Michael. Reading them does not download or play.
    private func kokoroSetupParts() -> (setup: String, voice: String) {
        let id = UserDefaults.standard.string(forKey: "voice.kokoro.voice") ?? UltronCloudVoice.kokoroVoice
        let voice = VoiceSettings.kokoroVoices.first { $0.id == id }.map {
            KokoroVoiceLabels.pickerTitle(voiceID: $0.id, longName: $0.name)
        } ?? "Michael (US)"
        return (KokoroWorker.modelFilesPresent() ? "Ready" : "Not set up", voice)
    }

    private func kokoroSetupLine() -> String {
        let parts = kokoroSetupParts()
        return KokoroSetupAsk.line(setup: parts.setup, voice: parts.voice)
    }

    /// The cloud voices, or a spoken "which cloud voices", say the OpenAI and Gemini names. A missing key stays none.
    func sayCloudVoice() {
        presentCloudVoice(speak: true)
    }

    func answerCloudVoice(speak: Bool) -> TurnResult {
        presentCloudVoice(speak: speak)
        return TurnResult(spoken: cloudVoiceLine())
    }

    private func presentCloudVoice(speak: Bool) {
        let parts = cloudVoiceParts()
        let line = CloudVoiceAsk.line(openAI: parts.openAI, gemini: parts.gemini)
        let plan = CloudVoiceDraw.plan(openAI: parts.openAI, gemini: parts.gemini)
        deliverCardPlayhead(plan, kind: .voice, line: line, title: "Cast", speak: speak)
    }

    /// The named voices the pickers show. No key means none. A retired OpenAI model means ended. Nothing is played.
    private func cloudVoiceParts() -> (openAI: String, gemini: String) {
        let openAI: String
        if Keychain.get("openai-tts.api-key") == nil {
            openAI = "None"
        } else {
            let model = UserDefaults.standard.string(forKey: "voice.openai.model") ?? UltronCloudVoice.openAIModel
            let base = UserDefaults.standard.string(forKey: "voice.openai.baseURL")
            if OpenAISpeechRetirement.isRetired(model: model, baseURL: base, at: Date()) {
                openAI = "Ended"
            } else {
                let choices = OpenAIVoiceCatalog.voices(forModel: model, baseURL: base, at: Date())
                let stored = UserDefaults.standard.string(forKey: "voice.openai.voice") ?? UltronCloudVoice.openAIVoice
                let match = choices.first { $0.id.caseInsensitiveCompare(stored) == .orderedSame } ?? choices.first
                openAI = match?.title ?? "Ended"
            }
        }
        let gemini: String
        if Keychain.get("gemini-tts.api-key") == nil {
            gemini = "None"
        } else {
            let id = GeminiVoiceCatalog.resolve(stored: UserDefaults.standard.string(forKey: "voice.gemini.voice"))
            gemini = GeminiVoiceCatalog.voices.first { $0.id == id }?.title ?? "Kore"
        }
        return (openAI, gemini)
    }

    private func cloudVoiceLine() -> String {
        let parts = cloudVoiceParts()
        return CloudVoiceAsk.line(openAI: parts.openAI, gemini: parts.gemini)
    }

    /// The Fling name, or a spoken "how many macs are paired", says whether a name is set and the paired count. Names stay unspoken.
    func sayFlingPeers() {
        presentFlingPeers(speak: true)
    }

    func answerFlingPeers(speak: Bool) -> TurnResult {
        presentFlingPeers(speak: speak)
        return TurnResult(spoken: flingPeerLine())
    }

    private func presentFlingPeers(speak: Bool) {
        let parts = flingPeerParts()
        let line = FlingPeerAsk.line(name: parts.name, macs: parts.macs)
        let plan = FlingPeerDraw.plan(name: parts.name, macs: parts.macs)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether a display name is stored, and how many Macs are already paired. Reading them does not pair, remove, or advertise.
    private func flingPeerParts() -> (name: String, macs: String) {
        let named = !SettingsStore.shared.string("fling.deviceName").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let count = min(FlingService.current?.pairedMacs.count ?? 0, 99)
        return (named ? "Chosen" : "None", String(count))
    }

    private func flingPeerLine() -> String {
        let parts = flingPeerParts()
        return FlingPeerAsk.line(name: parts.name, macs: parts.macs)
    }

    /// Visual explanations, or a spoken "are visual explanations on", say the switch and whether an endpoint is ready.
    func sayVisualReady() {
        presentVisualReady(speak: true)
    }

    func answerVisualReady(speak: Bool) -> TurnResult {
        presentVisualReady(speak: speak)
        return TurnResult(spoken: visualReadyLine())
    }

    private func presentVisualReady(speak: Bool) {
        let parts = visualReadyParts()
        let line = VisualReadyAsk.line(work: parts.work, endpoint: parts.endpoint)
        let plan = VisualReadyDraw.plan(work: parts.work, endpoint: parts.endpoint)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The switch and whether a usable endpoint is saved. The address stays unspoken. Reading them does not start an explanation.
    private func visualReadyParts() -> (work: String, endpoint: String) {
        let work = FeatureSettings.bool("explanation.enabled", default: false) ? "On" : "Off"
        let config = UserDefaults.standard.data(forKey: AnyLLMConfig.defaultsKey)
            .flatMap { try? JSONDecoder().decode(AnyLLMConfig.self, from: $0) } ?? AnyLLMConfig()
        return (work, config.isComplete ? "Ready" : "Missing")
    }

    private func visualReadyLine() -> String {
        let parts = visualReadyParts()
        return VisualReadyAsk.line(work: parts.work, endpoint: parts.endpoint)
    }

    /// Show me, or a spoken "is show me on", says circling and whether safe steps run without asking.
    func sayShowMe() {
        presentShowMe(speak: true)
    }

    func answerShowMe(speak: Bool) -> TurnResult {
        presentShowMe(speak: speak)
        return TurnResult(spoken: showMeLine())
    }

    private func presentShowMe(speak: Bool) {
        let parts = showMeParts()
        let line = ShowMeAsk.line(show: parts.show, steps: parts.steps)
        let plan = ShowMeDraw.plan(show: parts.show, steps: parts.steps)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Circling on the screen, and whether safe steps wait. Reading them does not start a mark or change drive.
    private func showMeParts() -> (show: String, steps: String) {
        let show = (UserDefaults.standard.object(forKey: AnnotationController.enabledKey) as? Bool) ?? true
        let autonomy = DriveAutonomy(rawValue: UserDefaults.standard.string(forKey: DriveAutonomy.settingsKey) ?? "") ?? .default
        return (show ? "On" : "Off", autonomy == .ask ? "Off" : "On")
    }

    private func showMeLine() -> String {
        let parts = showMeParts()
        return ShowMeAsk.line(show: parts.show, steps: parts.steps)
    }

    /// Where Zeus lives, or a spoken "is the menu bar icon on", says the icon and which calendar dates use.
    func sayLives() {
        presentLives(speak: true)
    }

    func answerLives(speak: Bool) -> TurnResult {
        presentLives(speak: speak)
        return TurnResult(spoken: livesLine())
    }

    private func presentLives(speak: Bool) {
        let parts = livesParts()
        let line = LivesAsk.line(menu: parts.menu, dates: parts.dates)
        let plan = LivesDraw.plan(menu: parts.menu, dates: parts.dates)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The menu bar icon and the date calendar. Reading them does not hide the icon or change the calendar.
    private func livesParts() -> (menu: String, dates: String) {
        let menu = (UserDefaults.standard.object(forKey: "showMenuBarIcon") as? Bool) ?? true
        let dates = ZeusDates.followsSystem() ? "Mac" : "Gregorian"
        return (menu ? "On" : "Off", dates)
    }

    private func livesLine() -> String {
        let parts = livesParts()
        return LivesAsk.line(menu: parts.menu, dates: parts.dates)
    }

    /// The talk key, or a spoken "what is the talk key", says whether it is still Control and Option and whether captions are on.
    func sayTalkHold() {
        presentTalkHold(speak: true)
    }

    func answerTalkHold(speak: Bool) -> TurnResult {
        presentTalkHold(speak: speak)
        return TurnResult(spoken: talkHoldLine())
    }

    private func presentTalkHold(speak: Bool) {
        let parts = talkHoldParts()
        let line = TalkHoldAsk.line(key: parts.key, captions: parts.captions)
        let plan = TalkHoldDraw.plan(key: parts.key, captions: parts.captions)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved talk key and bolt captions. A custom chord stays unspoken. Reading them does not change the key.
    private func talkHoldParts() -> (key: String, captions: String) {
        let stored = UserDefaults.standard.string(forKey: ShortcutStore.talkKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let key: String
        if stored.isEmpty {
            key = "Default"
        } else if let parsed = Shortcut.parse(stored), parsed == ShortcutStore.talkDefault {
            key = "Default"
        } else {
            key = "Chosen"
        }
        let captions = (UserDefaults.standard.object(forKey: "showCaptions") as? Bool) ?? true
        return (key, captions ? "On" : "Off")
    }

    private func talkHoldLine() -> String {
        let parts = talkHoldParts()
        return TalkHoldAsk.line(key: parts.key, captions: parts.captions)
    }

    /// The second talk key, or a spoken "what is the second talk key", says that key and the dictation shortcut. Custom chords stay unspoken.
    func sayExtraKey() {
        presentExtraKey(speak: true)
    }

    func answerExtraKey(speak: Bool) -> TurnResult {
        presentExtraKey(speak: speak)
        return TurnResult(spoken: extraKeyLine())
    }

    private func presentExtraKey(speak: Bool) {
        let parts = extraKeyParts()
        let line = ExtraKeyAsk.line(second: parts.second, dictate: parts.dictate)
        let plan = ExtraKeyDraw.plan(second: parts.second, dictate: parts.dictate)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The second talk key and the dictation shortcut. Reading them does not record a key. Dictation's loader is not called, so nothing is written.
    private func extraKeyParts() -> (second: String, dictate: String) {
        let second = ShortcutStore.loadSecondTalk(.standard)
        let secondWord: String
        if second.key == nil {
            secondWord = "Off"
        } else if second.key == ShortcutStore.secondTalkDefault {
            secondWord = "Default"
        } else {
            secondWord = "Chosen"
        }
        return (secondWord, extraDictationWord())
    }

    private func extraDictationWord() -> String {
        if let text = UserDefaults.standard.string(forKey: ShortcutStore.dictationKey), !text.isEmpty {
            if text == "off" { return "Off" }
            if let saved = Shortcut.parse(text) { return saved == .rightCommand ? "Default" : "Chosen" }
            return "Chosen"
        }
        if let name = UserDefaults.standard.string(forKey: ShortcutStore.legacyDictation) {
            if name == "off" { return "Off" }
            if let old = Shortcut.legacy(name) { return old == .rightCommand ? "Default" : "Chosen" }
        }
        return "Default"
    }

    private func extraKeyLine() -> String {
        let parts = extraKeyParts()
        return ExtraKeyAsk.line(second: parts.second, dictate: parts.dictate)
    }

    /// To-do settings, or a spoken "how are to-dos set", say the notch tab, the Reminders mirror, and learning.
    func sayTodoSetup() {
        presentTodoSetup(speak: true)
    }

    func answerTodoSetup(speak: Bool) -> TurnResult {
        presentTodoSetup(speak: speak)
        return TurnResult(spoken: todoSetupLine())
    }

    private func presentTodoSetup(speak: Bool) {
        let parts = todoSetupParts()
        let line = TodoSetupAsk.line(tab: parts.tab, mirror: parts.mirror, learn: parts.learn)
        let plan = TodoSetupDraw.plan(tab: parts.tab, mirror: parts.mirror, learn: parts.learn)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved tab, mirror, and learning switches. Reading them does not add a to-do, ask for Reminders, or clear learning.
    private func todoSetupParts() -> (tab: String, mirror: String, learn: String) {
        let layout = TopBarLayout.decode(UserDefaults.standard.string(forKey: "topBar.tabs"),
                                         known: UserDefaults.standard.string(forKey: "topBar.tabs.known"))
        let mirror = UserDefaults.standard.bool(forKey: "todo.reminders")
        let learn = UserDefaults.standard.object(forKey: "todo.learning") == nil || UserDefaults.standard.bool(forKey: "todo.learning")
        return (layout.contains(.todo) ? "On" : "Off", mirror ? "On" : "Off", learn ? "On" : "Off")
    }

    private func todoSetupLine() -> String {
        let parts = todoSetupParts()
        return TodoSetupAsk.line(tab: parts.tab, mirror: parts.mirror, learn: parts.learn)
    }

    /// The second brain, or a spoken "how is the second brain set", says whether a vault is connected and how it may be used.
    func sayBrainSetup() {
        presentBrainSetup(speak: true)
    }

    func answerBrainSetup(speak: Bool) -> TurnResult {
        presentBrainSetup(speak: speak)
        return TurnResult(spoken: brainSetupLine())
    }

    private func presentBrainSetup(speak: Bool) {
        let parts = brainSetupParts()
        let line = BrainSetupAsk.line(link: parts.link, access: parts.access)
        let plan = BrainSetupDraw.plan(link: parts.link, access: parts.access)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved vault connection. The name and the path stay unspoken. Reading it does not connect or disconnect.
    private func brainSetupParts() -> (link: String, access: String) {
        guard let data = UserDefaults.standard.data(forKey: "todo.connection"),
              let connection = try? JSONDecoder().decode(BrainConnection.self, from: data) else {
            return ("None", "None")
        }
        let access = connection.access == .readWrite ? "Write" : "Read"
        return ("Set", access)
    }

    private func brainSetupLine() -> String {
        let parts = brainSetupParts()
        return BrainSetupAsk.line(link: parts.link, access: parts.access)
    }

    /// Finished agents, or a spoken "how are finished agents shown", say the card, the sound, full-screen quiet, and voice stop.
    func sayAgentFinish() {
        presentAgentFinish(speak: true)
    }

    func answerAgentFinish(speak: Bool) -> TurnResult {
        presentAgentFinish(speak: speak)
        return TurnResult(spoken: agentFinishLine())
    }

    private func presentAgentFinish(speak: Bool) {
        let parts = agentFinishParts()
        let line = AgentFinishAsk.line(card: parts.card, sound: parts.sound, quiet: parts.quiet, voice: parts.voice)
        let plan = AgentFinishDraw.plan(card: parts.card, sound: parts.sound, quiet: parts.quiet, voice: parts.voice)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The four agent switches. A missing value uses the same default as the page. Reading them does not stop an agent.
    private func agentFinishParts() -> (card: String, sound: String, quiet: String, voice: String) {
        func flag(_ key: String, missing: Bool) -> String {
            let value = (UserDefaults.standard.object(forKey: key) as? Bool) ?? missing
            return value ? "On" : "Off"
        }
        return (flag("agents.completionCards", missing: true), flag("agents.completionSound", missing: true),
                flag("agents.quietFullScreen", missing: true), flag("agents.voiceStop", missing: false))
    }

    private func agentFinishLine() -> String {
        let parts = agentFinishParts()
        return AgentFinishAsk.line(card: parts.card, sound: parts.sound, quiet: parts.quiet, voice: parts.voice)
    }

    /// Cursor and Gemini offers, or a spoken "are cursor and gemini offered", say whether each can start a new chat.
    func sayExtraOffer() {
        presentExtraOffer(speak: true)
    }

    func answerExtraOffer(speak: Bool) -> TurnResult {
        presentExtraOffer(speak: speak)
        return TurnResult(spoken: extraOfferLine())
    }

    private func presentExtraOffer(speak: Bool) {
        let parts = extraOfferParts()
        let line = ExtraOfferAsk.line(cursor: parts.cursor, gemini: parts.gemini)
        let plan = ExtraOfferDraw.plan(cursor: parts.cursor, gemini: parts.gemini)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The two extra offers. A missing value is on, the same as the page, and a tool that is not on this Mac stays off.
    /// Looking for the app or command does not connect it, and the path is not spoken.
    private func extraOfferParts() -> (cursor: String, gemini: String) {
        func shown(_ provider: AIProvider) -> String {
            let stored = (UserDefaults.standard.object(forKey: provider.offerKey) as? Bool) ?? true
            let present = AIProviderDetector.detect(provider).isInstalled
            return stored && present ? "On" : "Off"
        }
        return (shown(.cursor), shown(.gemini))
    }

    private func extraOfferLine() -> String {
        let parts = extraOfferParts()
        return ExtraOfferAsk.line(cursor: parts.cursor, gemini: parts.gemini)
    }

    /// Other agents, or a spoken "which other agents show in the notch", say Codex, Gemini CLI, and Cursor Agent.
    func sayHookShow() {
        presentHookShow(speak: true)
    }

    func answerHookShow(speak: Bool) -> TurnResult {
        presentHookShow(speak: speak)
        return TurnResult(spoken: hookShowLine())
    }

    private func presentHookShow(speak: Bool) {
        let parts = hookShowParts()
        let line = HookShowAsk.line(codex: parts.codex, gemini: parts.gemini, cursor: parts.cursor)
        let plan = HookShowDraw.plan(codex: parts.codex, gemini: parts.gemini, cursor: parts.cursor)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The three hook switches. A missing file is off, the same as the row. Reading them does not connect or remove a hook.
    private func hookShowParts() -> (codex: String, gemini: String, cursor: String) {
        func flag(_ agent: AgentHookConfig.Agent) -> String {
            AgentHookInstaller.isInstalled(agent) ? "On" : "Off"
        }
        return (flag(.codex), flag(.gemini), flag(.cursor))
    }

    private func hookShowLine() -> String {
        let parts = hookShowParts()
        return HookShowAsk.line(codex: parts.codex, gemini: parts.gemini, cursor: parts.cursor)
    }

    /// Recordly export, or a spoken "how is recordly export set", says the format, size, quality, and cursor follow.
    func sayRecordlyExport() {
        presentRecordlyExport(speak: true)
    }

    func answerRecordlyExport(speak: Bool) -> TurnResult {
        presentRecordlyExport(speak: speak)
        return TurnResult(spoken: recordlyExportLine())
    }

    private func presentRecordlyExport(speak: Bool) {
        let parts = recordlyExportParts()
        let line = RecordlyExportAsk.line(format: parts.format, size: parts.size, quality: parts.quality, follow: parts.follow)
        let plan = RecordlyExportDraw.plan(format: parts.format, size: parts.size, quality: parts.quality, follow: parts.follow)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The export chips on the Recordly page. Reading them does not export or start a recording.
    private func recordlyExportParts() -> (format: String, size: String, quality: String, follow: String) {
        let settings = RecordlyController.shared.exportSettings
        let format: String
        if settings.formats.contains(.mp4), settings.formats.contains(.gif) { format = "Both" }
        else if settings.formats.contains(.mp4) { format = "MP4" }
        else if settings.formats.contains(.gif) { format = "GIF" }
        else { format = "None" }
        let quality = settings.quality.rawValue.prefix(1).uppercased() + settings.quality.rawValue.dropFirst()
        return (format, settings.preset.label, quality, settings.followCursor ? "On" : "Off")
    }

    private func recordlyExportLine() -> String {
        let parts = recordlyExportParts()
        return RecordlyExportAsk.line(format: parts.format, size: parts.size, quality: parts.quality, follow: parts.follow)
    }

    /// Dictation paste, or a spoken "how does dictation paste", says the clipboard and how many apps are typed into.
    func sayPasteSetup() {
        presentPasteSetup(speak: true)
    }

    func answerPasteSetup(speak: Bool) -> TurnResult {
        presentPasteSetup(speak: speak)
        return TurnResult(spoken: pasteSetupLine())
    }

    private func presentPasteSetup(speak: Bool) {
        let parts = pasteSetupParts()
        let line = PasteSetupAsk.line(restore: parts.restore, apps: parts.apps)
        let plan = PasteSetupDraw.plan(restore: parts.restore, apps: parts.apps)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The clipboard switch and the typed-app count. A missing clipboard value is on, and a missing list uses the built-in apps.
    /// Reading them does not write, and the app names stay unspoken.
    private func pasteSetupParts() -> (restore: String, apps: String) {
        let restore = (UserDefaults.standard.object(forKey: "dictation.restoreClipboard") as? Bool) ?? true
        let stored = UserDefaults.standard.stringArray(forKey: "dictation.typedApps") ?? KeystrokeTyping.defaultBundleIDs
        let count = min(max(stored.count, 0), 999)
        return (restore ? "On" : "Off", String(count))
    }

    private func pasteSetupLine() -> String {
        let parts = pasteSetupParts()
        return PasteSetupAsk.line(restore: parts.restore, apps: parts.apps)
    }

    /// The Polyglot shortcut, or a spoken "what is the polyglot key", says the key and which engine hears.
    func sayPolyglotChord() {
        presentPolyglotChord(speak: true)
    }

    func answerPolyglotChord(speak: Bool) -> TurnResult {
        presentPolyglotChord(speak: speak)
        return TurnResult(spoken: polyglotChordLine())
    }

    private func presentPolyglotChord(speak: Bool) {
        let parts = polyglotChordParts()
        let line = PolyglotChordAsk.line(key: parts.key, engine: parts.engine)
        let plan = PolyglotChordDraw.plan(key: parts.key, engine: parts.engine)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved shortcut and the engine the page shows. A missing shortcut is the default. Reading them does not start Polyglot or speak the chord.
    private func polyglotChordParts() -> (key: String, engine: String) {
        let key: String
        if let text = UserDefaults.standard.string(forKey: "polyglot.hotkey") {
            if text == "off" { key = "Off" }
            else if let parsed = Shortcut.parse(text), parsed != PolyglotSettings.defaultHotkey { key = "Chosen" }
            else { key = "Default" }
        } else {
            key = "Default"
        }
        let engine: String
        switch PolyglotController.shared.engineName {
        case "": engine = "Start"
        case "Parakeet v3": engine = "Parakeet"
        case "Apple on-device": engine = "Apple"
        default: engine = "Other"
        }
        return (key, engine)
    }

    private func polyglotChordLine() -> String {
        let parts = polyglotChordParts()
        return PolyglotChordAsk.line(key: parts.key, engine: parts.engine)
    }

    /// The keep-awake options, or a spoken "does a session keep the display awake", say the display hold and the agent hold.
    func sayAwakeHold() {
        presentAwakeHold(speak: true)
    }

    func answerAwakeHold(speak: Bool) -> TurnResult {
        presentAwakeHold(speak: speak)
        return TurnResult(spoken: awakeHoldLine())
    }

    private func presentAwakeHold(speak: Bool) {
        let parts = awakeHoldParts()
        let line = AwakeHoldAsk.line(screen: parts.screen, agents: parts.agents)
        let plan = AwakeHoldDraw.plan(screen: parts.screen, agents: parts.agents)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The two option switches. A missing display value is off, and a missing agent value follows the catalog. Reading them does not start a session.
    private func awakeHoldParts() -> (screen: String, agents: String) {
        let screen = UserDefaults.standard.bool(forKey: "keepAwake.display")
        let agents = SettingsStore.shared.bool("general.keepAwake")
        return (screen ? "On" : "Off", agents ? "On" : "Off")
    }

    private func awakeHoldLine() -> String {
        let parts = awakeHoldParts()
        return AwakeHoldAsk.line(screen: parts.screen, agents: parts.agents)
    }

    /// Quick cues, or a spoken "are quick cues on", say the cue flashes and whether Zeus sits next to the cursor.
    func sayLiveTouch() {
        presentLiveTouch(speak: true)
    }

    func answerLiveTouch(speak: Bool) -> TurnResult {
        presentLiveTouch(speak: speak)
        return TurnResult(spoken: liveTouchLine())
    }

    private func presentLiveTouch(speak: Bool) {
        let parts = liveTouchParts()
        let line = LiveTouchAsk.line(cues: parts.cues, cursor: parts.cursor)
        let plan = LiveTouchDraw.plan(cues: parts.cues, cursor: parts.cursor)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The two switches. A missing cue value is on, and a missing cursor value follows the catalog. Reading them does not move Zeus.
    private func liveTouchParts() -> (cues: String, cursor: String) {
        let cues = (UserDefaults.standard.object(forKey: "topBar.cues") as? Bool) ?? true
        let cursor = SettingsStore.shared.bool("presence.nearCursor")
        return (cues ? "On" : "Off", cursor ? "On" : "Off")
    }

    private func liveTouchLine() -> String {
        let parts = liveTouchParts()
        return LiveTouchAsk.line(cues: parts.cues, cursor: parts.cursor)
    }

    /// The system pointer, or a spoken "does zeus move the system pointer", says the switch and the engine.
    func sayPointerGlide() {
        presentPointerGlide(speak: true)
    }

    func answerPointerGlide(speak: Bool) -> TurnResult {
        presentPointerGlide(speak: speak)
        return TurnResult(spoken: pointerGlideLine())
    }

    private func presentPointerGlide(speak: Bool) {
        let parts = pointerGlideParts()
        let line = PointerGlideAsk.line(shown: parts.shown, engine: parts.engine)
        let plan = PointerGlideDraw.plan(shown: parts.shown, engine: parts.engine)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The catalog switch and the engine flag. A missing value is off in both places. Reading them does not move the pointer.
    private func pointerGlideParts() -> (shown: String, engine: String) {
        let shown = SettingsStore.shared.bool("present.physicalPointer")
        let engine = PhysicalPointerSettings.enabled
        return (shown ? "On" : "Off", engine ? "On" : "Off")
    }

    private func pointerGlideLine() -> String {
        let parts = pointerGlideParts()
        return PointerGlideAsk.line(shown: parts.shown, engine: parts.engine)
    }

    /// Saved routines, or a spoken "how are routines set", say how many are saved and how many are on.
    func sayRoutineList() {
        presentRoutineList(speak: true)
    }

    func answerRoutineList(speak: Bool) -> TurnResult {
        presentRoutineList(speak: speak)
        return TurnResult(spoken: routineListLine())
    }

    private func presentRoutineList(speak: Bool) {
        let parts = routineListParts()
        let line = RoutineListAsk.line(saved: parts.saved, on: parts.on)
        let plan = RoutineListDraw.plan(saved: parts.saved, on: parts.on)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved list. An unreadable file stays unread. Reading it does not run a routine, and names stay unspoken.
    private func routineListParts() -> (saved: String, on: String) {
        let checked = RoutineStore.standard.loadChecked()
        guard !checked.unreadable else { return ("Bad", "0") }
        let saved = min(checked.contents.routines.count, 999)
        let on = min(checked.contents.routines.filter(\.enabled).count, saved)
        return (String(saved), String(on))
    }

    private func routineListLine() -> String {
        let parts = routineListParts()
        return RoutineListAsk.line(saved: parts.saved, on: parts.on)
    }

    /// Recordly capture, or a spoken "what does recordly capture", says the source and system audio.
    func sayRecordlyCapture() {
        presentRecordlyCapture(speak: true)
    }

    func answerRecordlyCapture(speak: Bool) -> TurnResult {
        presentRecordlyCapture(speak: speak)
        return TurnResult(spoken: recordlyCaptureLine())
    }

    private func presentRecordlyCapture(speak: Bool) {
        let parts = recordlyCaptureParts()
        let line = RecordlyCaptureAsk.line(source: parts.source, sound: parts.sound)
        let plan = RecordlyCaptureDraw.plan(source: parts.source, sound: parts.sound)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The source switch and the system-audio chip. Reading them does not start a recording or list windows.
    private func recordlyCaptureParts() -> (source: String, sound: String) {
        let recordly = RecordlyController.shared
        let source: String
        switch recordly.sourceKind {
        case .window: source = "Window"
        case .region: source = "Area"
        case .display: source = "Display"
        }
        return (source, recordly.audio.systemAudio ? "On" : "Off")
    }

    private func recordlyCaptureLine() -> String {
        let parts = recordlyCaptureParts()
        return RecordlyCaptureAsk.line(source: parts.source, sound: parts.sound)
    }

    /// Question answers, or a spoken "how do question answers go back", say the way back and whether try again is shown.
    func sayAnswerPath() {
        presentAnswerPath(speak: true)
    }

    func answerAnswerPath(speak: Bool) -> TurnResult {
        presentAnswerPath(speak: speak)
        return TurnResult(spoken: answerPathLine())
    }

    private func presentAnswerPath(speak: Bool) {
        let parts = answerPathParts()
        let line = AnswerPathAsk.line(way: parts.way, again: parts.again)
        let plan = AnswerPathDraw.plan(way: parts.way, again: parts.again)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The question-answer row. A missing or unknown value is filled in, the same as the page. Reading it does not reset the path.
    private func answerPathParts() -> (way: String, again: String) {
        let stored = UserDefaults.standard.string(forKey: "agents.answerPath")
        let message = stored == QuestionAnswerPath.denyWithAnswer.rawValue
        return (message ? "Message" : "Filled", message ? "On" : "Off")
    }

    private func answerPathLine() -> String {
        let parts = answerPathParts()
        return AnswerPathAsk.line(way: parts.way, again: parts.again)
    }

    /// Permission requests and finished agents, or a spoken "do permission requests always show", say those two rows.
    func sayAskFinish() {
        presentAskFinish(speak: true)
    }

    func answerAskFinish(speak: Bool) -> TurnResult {
        presentAskFinish(speak: speak)
        return TurnResult(spoken: askFinishLine())
    }

    private func presentAskFinish(speak: Bool) {
        let parts = askFinishParts()
        let line = AskFinishAsk.line(asks: parts.asks, done: parts.done)
        let plan = AskFinishDraw.plan(asks: parts.asks, done: parts.done)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Permission requests always show. A finished agent banners only when system notifications are on.
    /// Reading the switch does not ask macOS for permission.
    private func askFinishParts() -> (asks: String, done: String) {
        let done = SettingsStore.shared.bool("notify.system")
        return ("Always", done ? "On" : "Off")
    }

    private func askFinishLine() -> String {
        let parts = askFinishParts()
        return AskFinishAsk.line(asks: parts.asks, done: parts.done)
    }

    /// Screen sharing, or a spoken "do screen shares show zeus", says the two switches and what shares show.
    func sayShareSeen() {
        presentShareSeen(speak: true)
    }

    func answerShareSeen(speak: Bool) -> TurnResult {
        presentShareSeen(speak: speak)
        return TurnResult(spoken: shareSeenLine())
    }

    private func presentShareSeen(speak: Bool) {
        let parts = shareSeenParts()
        let line = ShareSeenAsk.line(share: parts.share, hide: parts.hide, seen: parts.seen)
        let plan = ShareSeenDraw.plan(share: parts.share, hide: parts.hide, seen: parts.seen)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The share switch, the hide switch, and whether shares show Zeus. Reading them does not change either switch.
    private func shareSeenParts() -> (share: String, hide: String, seen: String) {
        let share = SettingsStore.shared.bool("general.showInScreenSharing")
        let hide = (UserDefaults.standard.object(forKey: "interview.hide") as? Bool) ?? false
        let seen = ZeusScreenSharePolicy.showInScreenSharing(from: .standard)
        return (share ? "On" : "Off", hide ? "On" : "Off", seen ? "Shown" : "Hidden")
    }

    private func shareSeenLine() -> String {
        let parts = shareSeenParts()
        return ShareSeenAsk.line(share: parts.share, hide: parts.hide, seen: parts.seen)
    }

    /// The model cap, or a spoken "which models does zeus use", says the ceiling and whether a pin is saved.
    func sayModelCap() {
        presentModelCap(speak: true)
    }

    func answerModelCap(speak: Bool) -> TurnResult {
        presentModelCap(speak: speak)
        return TurnResult(spoken: modelCapLine())
    }

    private func presentModelCap(speak: Bool) {
        let parts = modelCapParts()
        let line = ModelCapAsk.line(size: parts.size, pin: parts.pin)
        let plan = ModelCapDraw.plan(size: parts.size, pin: parts.pin)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Sonnet ceiling, and whether any engine pin is saved or was refused. The pin text stays unspoken. Nothing is launched.
    private func modelCapParts() -> (size: String, pin: String) {
        var allowed = false
        var refused = false
        for engine in RouterEngine.allCases {
            for tier in [ModelTier.fast, ModelTier.deep] {
                let key = "modelCap.\(engine.rawValue).\(tier.rawValue)"
                guard let value = UserDefaults.standard.string(forKey: key)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !value.isEmpty else { continue }
                if ModelCap.isAllowed(value) { allowed = true } else { refused = true }
            }
        }
        let pin = refused ? "Refused" : (allowed ? "Set" : "None")
        return ("Sonnet", pin)
    }

    private func modelCapLine() -> String {
        let parts = modelCapParts()
        return ModelCapAsk.line(size: parts.size, pin: parts.pin)
    }

    /// The focus lengths, or a spoken "how long is a focus round", say the round and the break. Nothing is started.
    func sayFocusLength() {
        presentFocusLength(speak: true)
    }

    func answerFocusLength(speak: Bool) -> TurnResult {
        presentFocusLength(speak: speak)
        return TurnResult(spoken: focusLengthLine())
    }

    private func presentFocusLength(speak: Bool) {
        let parts = focusLengthParts()
        let line = FocusLengthAsk.line(focus: parts.focus, rest: parts.rest)
        let plan = FocusLengthDraw.plan(focus: parts.focus, rest: parts.rest)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved round and break. A missing clock uses 25 and 5 minutes. Reading them does not start a round.
    private func focusLengthParts() -> (focus: String, rest: String) {
        func minutes(_ seconds: TimeInterval) -> Int {
            min(max(Int((seconds / 60).rounded()), 1), FocusTimer.longestMinutes)
        }
        let clock = notch.topBar?.focus
        let focus = minutes(clock?.focusLength ?? FocusTimerBox.defaultFocusLength)
        let rest = minutes(clock?.restLength ?? FocusTimerBox.defaultRestLength)
        return (String(focus), String(rest))
    }

    private func focusLengthLine() -> String {
        let parts = focusLengthParts()
        return FocusLengthAsk.line(focus: parts.focus, rest: parts.rest)
    }

    /// Shuffle and repeat, or a spoken "is shuffle on", say the modes the player has already reported.
    func sayPlaybackMode() {
        presentPlaybackMode(speak: true)
    }

    func answerPlaybackMode(speak: Bool) -> TurnResult {
        presentPlaybackMode(speak: speak)
        return TurnResult(spoken: playbackModeLine())
    }

    private func presentPlaybackMode(speak: Bool) {
        let parts = playbackModeParts()
        let line = PlaybackModeAsk.line(shuffle: parts.shuffle, repeatMode: parts.repeatMode)
        let plan = PlaybackModeDraw.plan(shuffle: parts.shuffle, repeatMode: parts.repeatMode)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The cached shuffle and repeat. A missing report stays unknown. Reading them does not change playback or ask Automation.
    private func playbackModeParts() -> (shuffle: String, repeatMode: String) {
        let modes = notch.topBar?.musicModes ?? MusicModes()
        let shuffle: String
        switch modes.shuffle {
        case true: shuffle = "On"
        case false: shuffle = "Off"
        case nil: shuffle = "Unknown"
        }
        let repeatMode: String
        switch modes.repeatMode {
        case .off: repeatMode = "Off"
        case .all: repeatMode = "All"
        case .one: repeatMode = "One"
        case nil: repeatMode = "Unknown"
        }
        return (shuffle, repeatMode)
    }

    private func playbackModeLine() -> String {
        let parts = playbackModeParts()
        return PlaybackModeAsk.line(shuffle: parts.shuffle, repeatMode: parts.repeatMode)
    }

    /// The reminder chips, or a spoken "which reminders are showing", say the open list and a waiting due time.
    func sayReminderList() {
        presentReminderList(speak: true)
    }

    func answerReminderList(speak: Bool) -> TurnResult {
        presentReminderList(speak: speak)
        return TurnResult(spoken: reminderListLine())
    }

    private func presentReminderList(speak: Bool) {
        let parts = reminderListParts()
        let line = ReminderListAsk.line(list: parts.list, due: parts.due)
        let plan = ReminderListDraw.plan(list: parts.list, due: parts.due)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The chips already on the Reminders page. Reading them does not fetch reminders or ask for access.
    private func reminderListParts() -> (list: String, due: String) {
        let reminders = RemindersController.shared
        return (reminders.filter.rawValue, reminders.pendingDue?.rawValue ?? "None")
    }

    private func reminderListLine() -> String {
        let parts = reminderListParts()
        return ReminderListAsk.line(list: parts.list, due: parts.due)
    }

    /// The clipboard chips, or a spoken "which clips are showing", say the open chip and how many clips are pinned.
    func sayClipboardFilter() {
        presentClipboardFilter(speak: true)
    }

    func answerClipboardFilter(speak: Bool) -> TurnResult {
        presentClipboardFilter(speak: speak)
        return TurnResult(spoken: clipboardFilterLine())
    }

    private func presentClipboardFilter(speak: Bool) {
        let parts = clipboardFilterParts()
        let line = ClipboardFilterAsk.line(chip: parts.chip, pins: parts.pins)
        let plan = ClipboardFilterDraw.plan(chip: parts.chip, pins: parts.pins)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The chip on the Clipboard page, and how many clips are pinned. Reading them does not copy or clear.
    private func clipboardFilterParts() -> (chip: String, pins: String) {
        let bar = notch.topBar
        let chip = bar?.clipboardFilter.rawValue ?? "All"
        let pins = min(bar?.clipboard.entries.filter(\.pinned).count ?? 0, 999)
        return (chip, String(pins))
    }

    private func clipboardFilterLine() -> String {
        let parts = clipboardFilterParts()
        return ClipboardFilterAsk.line(chip: parts.chip, pins: parts.pins)
    }

    /// The Chrome card, or a spoken "is Chrome connected", says the bridge and the extension already checked.
    func sayChromeLink() {
        presentChromeLink(speak: true)
    }

    func answerChromeLink(speak: Bool) -> TurnResult {
        presentChromeLink(speak: speak)
        return TurnResult(spoken: chromeLinkLine())
    }

    private func presentChromeLink(speak: Bool) {
        let parts = chromeLinkParts()
        let line = ChromeLinkAsk.line(bridge: parts.bridge, loaded: parts.loaded)
        let plan = ChromeLinkDraw.plan(bridge: parts.bridge, loaded: parts.loaded)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The bridge and extension the Chrome card already shows. Reading them does not connect Chrome or ping the extension.
    private func chromeLinkParts() -> (bridge: String, loaded: String) {
        let bridge = ChromeLinkVoice.bridgeOn() ? "Registered" : "Off"
        let loaded = ChromeLinkVoice.extensionOn() ? "Connected" : "Not loaded"
        return (bridge, loaded)
    }

    private func chromeLinkLine() -> String {
        let parts = chromeLinkParts()
        return ChromeLinkAsk.line(bridge: parts.bridge, loaded: parts.loaded)
    }

    /// Memory learning, or a spoken "is memory learning on", says whether it is paused and how many meetings are forgotten.
    func sayMemoryLearn() {
        presentMemoryLearn(speak: true)
    }

    func answerMemoryLearn(speak: Bool) -> TurnResult {
        presentMemoryLearn(speak: speak)
        return TurnResult(spoken: memoryLearnLine())
    }

    private func presentMemoryLearn(speak: Bool) {
        let parts = memoryLearnParts()
        let line = MemoryLearnAsk.line(state: parts.state, forgotten: parts.forgotten)
        let plan = MemoryLearnDraw.plan(state: parts.state, forgotten: parts.forgotten)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The learning switch and the forgotten-meeting count. A bad settings file stays unread. Reading them does not learn, reset, or open a page.
    private func memoryLearnParts() -> (state: String, forgotten: String) {
        let recovered = WikiStore.standard.loadStateRecovering()
        guard recovered.error == nil else { return ("Bad", "0") }
        let state = recovered.state.learningPaused ? "Paused" : "On"
        let count = recovered.state.forgottenMeetings.count
        guard (0...999).contains(count) else { return ("On", "1000") }
        return (state, String(count))
    }

    private func memoryLearnLine() -> String {
        let parts = memoryLearnParts()
        return MemoryLearnAsk.line(state: parts.state, forgotten: parts.forgotten)
    }

    /// The chat hub, or a spoken "is chat history showing", says whether history is open and whether a new chat is open.
    func sayChatHub() {
        presentChatHub(speak: true)
    }

    func answerChatHub(speak: Bool) -> TurnResult {
        presentChatHub(speak: speak)
        return TurnResult(spoken: chatHubLine())
    }

    private func presentChatHub(speak: Bool) {
        let parts = chatHubParts()
        let line = ChatHubAsk.line(history: parts.history, fresh: parts.fresh)
        let plan = ChatHubDraw.plan(history: parts.history, fresh: parts.fresh)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The History chip and the New chat form. Reading them does not start a chat or read a title.
    private func chatHubParts() -> (history: String, fresh: String) {
        let history = UserDefaults.standard.bool(forKey: "chat.page.showHistory") ? "On" : "Off"
        let fresh = AgentHub.shared.creating ? "On" : "Off"
        return (history, fresh)
    }

    private func chatHubLine() -> String {
        let parts = chatHubParts()
        return ChatHubAsk.line(history: parts.history, fresh: parts.fresh)
    }

    /// The calendar page, or a spoken "is the calendar on today", says the picked day and whether an event is open.
    func sayCalendarPage() {
        presentCalendarPage(speak: true)
    }

    func answerCalendarPage(speak: Bool) -> TurnResult {
        presentCalendarPage(speak: speak)
        return TurnResult(spoken: calendarPageLine())
    }

    private func presentCalendarPage(speak: Bool) {
        let parts = calendarPageParts()
        let line = CalendarPageAsk.line(day: parts.day, panel: parts.panel)
        let plan = CalendarPageDraw.plan(day: parts.day, panel: parts.panel)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The picked day and the open event panel. Reading them does not fetch events or add one.
    private func calendarPageParts() -> (day: String, panel: String) {
        guard let bar = notch.topBar else { return ("Today", "Closed") }
        let today = ZeusDates.calendar().isDate(bar.calendarDay, inSameDayAs: Date())
        return (today ? "Today" : "Other", bar.calendarDetailID == nil ? "Closed" : "Open")
    }

    private func calendarPageLine() -> String {
        let parts = calendarPageParts()
        return CalendarPageAsk.line(day: parts.day, panel: parts.panel)
    }

    /// Shelf verification, or a spoken "how many shelf files are verified", says the verified count and the stack count.
    func sayShelfStacks() {
        presentShelfStacks(speak: true)
    }

    func answerShelfStacks(speak: Bool) -> TurnResult {
        presentShelfStacks(speak: speak)
        return TurnResult(spoken: shelfStacksLine())
    }

    private func presentShelfStacks(speak: Bool) {
        let parts = shelfStacksParts()
        let line = ShelfStackAsk.line(verified: parts.verified, stacks: parts.stacks)
        let plan = ShelfStackDraw.plan(verified: parts.verified, stacks: parts.stacks)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Verified files and groups of two or more. Reading them does not move a file or say its name.
    private func shelfStacksParts() -> (verified: String, stacks: String) {
        let shelf = notch.topBar?.shelf ?? []
        let verified = shelf.filter(\.verified).count
        let stacks = ShelfStacks.cells(shelf).reduce(into: 0) { count, cell in
            if case .stack = cell { count += 1 }
        }
        guard (0...999).contains(verified), (0...999).contains(stacks) else { return ("1000", "0") }
        return (String(verified), String(stacks))
    }

    private func shelfStacksLine() -> String {
        let parts = shelfStacksParts()
        return ShelfStackAsk.line(verified: parts.verified, stacks: parts.stacks)
    }

    /// The open notch, or a spoken "which tab is open", says the page, the more menu, and tab editing.
    func sayOpenPage() {
        presentOpenPage(speak: true)
    }

    func answerOpenPage(speak: Bool) -> TurnResult {
        presentOpenPage(speak: speak)
        return TurnResult(spoken: openPageLine())
    }

    private func presentOpenPage(speak: Bool) {
        let parts = openPageParts()
        let line = OpenPageAsk.line(page: parts.page, menu: parts.menu, edit: parts.edit)
        let plan = OpenPageDraw.plan(page: parts.page, menu: parts.menu, edit: parts.edit)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The selected page, the more menu, and tab editing. Reading them does not switch a tab or open the menu.
    private func openPageParts() -> (page: String, menu: String, edit: String) {
        guard let bar = notch.topBar else { return ("Home", "Off", "Off") }
        return (bar.selectedTab.title, bar.menuOpen ? "On" : "Off", bar.tabEditing ? "On" : "Off")
    }

    private func openPageLine() -> String {
        let parts = openPageParts()
        return OpenPageAsk.line(page: parts.page, menu: parts.menu, edit: parts.edit)
    }

    /// The to-do list, or a spoken "are done to-dos shown", says whether finished ones are visible and whether voice add is on.
    func sayTodoShown() {
        presentTodoShown(speak: true)
    }

    func answerTodoShown(speak: Bool) -> TurnResult {
        presentTodoShown(speak: speak)
        return TurnResult(spoken: todoShownLine())
    }

    private func presentTodoShown(speak: Bool) {
        let parts = todoShownParts()
        let line = TodoShownAsk.line(done: parts.done, voice: parts.voice)
        let plan = TodoShownDraw.plan(done: parts.done, voice: parts.voice)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether done to-dos are listed, and whether the mic is adding one. Reading them does not add, clear, or start the mic.
    private func todoShownParts() -> (done: String, voice: String) {
        let todo = TodoController.shared
        return (todo.showDone ? "Shown" : "Hidden", todo.listening ? "On" : "Off")
    }

    private func todoShownLine() -> String {
        let parts = todoShownParts()
        return TodoShownAsk.line(done: parts.done, voice: parts.voice)
    }

    /// The focus clock, or a spoken "is focus running", says whether it is going and what kind of round is on.
    func sayFocusClock() {
        presentFocusClock(speak: true)
    }

    func answerFocusClock(speak: Bool) -> TurnResult {
        presentFocusClock(speak: speak)
        return TurnResult(spoken: focusClockLine())
    }

    private func presentFocusClock(speak: Bool) {
        let parts = focusClockParts()
        let line = FocusClockAsk.line(clock: parts.clock, kind: parts.kind)
        let plan = FocusClockDraw.plan(clock: parts.clock, kind: parts.kind)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The clock already on the Focus page. Reading it does not start, pause, or change a round.
    private func focusClockParts() -> (clock: String, kind: String) {
        guard let focus = notch.topBar?.focus else { return ("Idle", "None") }
        let clock = focus.isRunning ? "Running" : (focus.isPaused ? "Paused" : "Idle")
        let kind: String
        if clock == "Idle" {
            kind = "None"
        } else if focus.isPlainTimer {
            kind = "Timer"
        } else {
            switch focus.phase {
            case .focus: kind = "Focus"
            case .rest: kind = "Break"
            case .idle: kind = "None"
            }
        }
        return (clock, kind)
    }

    private func focusClockLine() -> String {
        let parts = focusClockParts()
        return FocusClockAsk.line(clock: parts.clock, kind: parts.kind)
    }

    /// The quick to-do key, or a spoken "what is the quick to-do key", says the shortcut and whether it matches the agent picker.
    func sayQuickTodo() {
        presentQuickTodo(speak: true)
    }

    func answerQuickTodo(speak: Bool) -> TurnResult {
        presentQuickTodo(speak: speak)
        return TurnResult(spoken: quickTodoLine())
    }

    private func presentQuickTodo(speak: Bool) {
        let parts = quickTodoParts()
        let line = QuickTodoAsk.line(key: parts.key, match: parts.match)
        let plan = QuickTodoDraw.plan(key: parts.key, match: parts.match)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved quick to-do key and the agent picker key. Reading them does not register or change a shortcut.
    private func quickTodoParts() -> (key: String, match: String) {
        let prefs = ExtraPreferences.shared
        let same = prefs.quickTodo != .off && prefs.quickTodo == prefs.openNotch
        return (prefs.quickTodo.title, same ? "Same" : "Clear")
    }

    private func quickTodoLine() -> String {
        let parts = quickTodoParts()
        return QuickTodoAsk.line(key: parts.key, match: parts.match)
    }

    /// The prompter script, or a spoken "how is the prompter script set", says the mode, the type, and the speed.
    func sayPrompterRoll() {
        presentPrompterRoll(speak: true)
    }

    func answerPrompterRoll(speak: Bool) -> TurnResult {
        presentPrompterRoll(speak: speak)
        return TurnResult(spoken: prompterRollLine())
    }

    private func presentPrompterRoll(speak: Bool) {
        let parts = prompterRollParts()
        let line = PrompterRollAsk.line(mode: parts.mode, size: parts.size, speed: parts.speed)
        let plan = PrompterRollDraw.plan(mode: parts.mode, size: parts.size, speed: parts.speed)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved scroll mode, type size, and speed. Reading them does not open the prompter or read the script.
    private func prompterRollParts() -> (mode: String, size: String, speed: String) {
        let defaults = UserDefaults.standard
        let mode = PrompterFollowMode(rawValue: defaults.string(forKey: "prompterWindow.mode") ?? "") ?? .words
        let storedSize = defaults.object(forKey: "prompterWindow.font") as? Double ?? 32
        let storedSpeed = defaults.object(forKey: "prompterWindow.speed") as? Double ?? 40
        let size = Int((storedSize.isFinite ? min(max(storedSize, 18), 72) : 32).rounded())
        let speed = Int((storedSpeed.isFinite ? min(max(storedSpeed, 8), 120) : 40).rounded())
        return (mode.title, String(size), String(speed))
    }

    private func prompterRollLine() -> String {
        let parts = prompterRollParts()
        return PrompterRollAsk.line(mode: parts.mode, size: parts.size, speed: parts.speed)
    }

    /// The nearby strip, or a spoken "how many Macs are nearby", says whether Fling is looking and the counts.
    func sayFlingNearby() {
        presentFlingNearby(speak: true)
    }

    func answerFlingNearby(speak: Bool) -> TurnResult {
        presentFlingNearby(speak: speak)
        return TurnResult(spoken: flingNearbyLine())
    }

    private func presentFlingNearby(speak: Bool) {
        let parts = flingNearbyParts()
        let line = FlingNearbyAsk.line(state: parts.state, nearby: parts.nearby, ready: parts.ready)
        let plan = FlingNearbyDraw.plan(state: parts.state, nearby: parts.nearby, ready: parts.ready)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The strip already on the Shelf. Reading it does not turn Fling on or say a Mac's name.
    private func flingNearbyParts() -> (state: String, nearby: String, ready: String) {
        guard let fling = FlingService.current, fling.isEnabled else { return ("Off", "0", "0") }
        if fling.localNetworkDenied { return ("Denied", "0", "0") }
        let seen = fling.nearby.count
        let paired = fling.nearby.filter(\.paired).count
        guard (0...99).contains(seen), paired <= seen else { return ("Looking", "100", "0") }
        return ("Looking", String(seen), String(paired))
    }

    private func flingNearbyLine() -> String {
        let parts = flingNearbyParts()
        return FlingNearbyAsk.line(state: parts.state, nearby: parts.nearby, ready: parts.ready)
    }

    /// The prompter window, or a spoken "how dim is the prompter", says the dim and where the window sits.
    func sayPrompterWindow() {
        presentPrompterWindow(speak: true)
    }

    func answerPrompterWindow(speak: Bool) -> TurnResult {
        presentPrompterWindow(speak: speak)
        return TurnResult(spoken: prompterWindowLine())
    }

    private func presentPrompterWindow(speak: Bool) {
        let parts = prompterWindowParts()
        let line = PrompterWindowAsk.line(dim: parts.dim, place: parts.place)
        let plan = PrompterWindowDraw.plan(dim: parts.dim, place: parts.place)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved dim and display. Reading them does not dim the window, move it, or say a display name.
    private func prompterWindowParts() -> (dim: String, place: String) {
        let defaults = UserDefaults.standard
        let stored = defaults.object(forKey: "prompterWindow.opacity") as? Double ?? 1
        let opacity = stored.isFinite ? min(max(stored, 0.3), 1) : 1
        let dim = Int((opacity * 100).rounded())
        let display = defaults.string(forKey: "prompterWindow.display") ?? PrompterPlacement.camera
        let place = display == PrompterPlacement.camera ? "Camera" : "Chosen"
        return (String(dim), place)
    }

    private func prompterWindowLine() -> String {
        let parts = prompterWindowParts()
        return PrompterWindowAsk.line(dim: parts.dim, place: parts.place)
    }

    /// Teach Zeus About You, or a spoken "has Zeus been taught about you", says whether a name and a notes folder are saved.
    func sayTeachYou() {
        presentTeachYou(speak: true)
    }

    func answerTeachYou(speak: Bool) -> TurnResult {
        presentTeachYou(speak: speak)
        return TurnResult(spoken: teachYouLine())
    }

    private func presentTeachYou(speak: Bool) {
        let parts = teachYouParts()
        let line = TeachYouAsk.line(name: parts.name, notes: parts.notes)
        let plan = TeachYouDraw.plan(name: parts.name, notes: parts.notes)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether a name and a notes folder were saved. Reading them does not say the name, open the folder, or start the flow.
    private func teachYouParts() -> (name: String, notes: String) {
        let defaults = UserDefaults.standard
        let savedName = defaults.string(forKey: "aboutYou.name")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let notes = defaults.data(forKey: AboutYouModel.bookmarkKey)?.isEmpty == false
        return (savedName.isEmpty ? "None" : "Set", notes ? "Set" : "None")
    }

    private func teachYouLine() -> String {
        let parts = teachYouParts()
        return TeachYouAsk.line(name: parts.name, notes: parts.notes)
    }

    /// The floating chat window, or a spoken "is the chat window open", says whether it is open and how many chats are pinned.
    func sayChatPane() {
        presentChatPane(speak: true)
    }

    func answerChatPane(speak: Bool) -> TurnResult {
        presentChatPane(speak: speak)
        return TurnResult(spoken: chatPaneLine())
    }

    private func presentChatPane(speak: Bool) {
        let parts = chatPaneParts()
        let line = ChatPaneAsk.line(window: parts.window, pins: parts.pins)
        let plan = ChatPaneDraw.plan(window: parts.window, pins: parts.pins)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The window already created, and the pinned chats. Reading them does not open the window or say a title.
    private func chatPaneParts() -> (window: String, pins: String) {
        let window = ChatPaneVoice.windowOpen() ? "Open" : "Closed"
        let count = ChatPaneVoice.pinnedCount()
        guard (0...999).contains(count) else { return (window, "1000") }
        return (window, String(count))
    }

    private func chatPaneLine() -> String {
        let parts = chatPaneParts()
        return ChatPaneAsk.line(window: parts.window, pins: parts.pins)
    }

    /// The music lyrics, or a spoken "are the lyrics showing", says whether they are on screen and whether the playhead is being dragged.
    func sayLyricShow() {
        presentLyricShow(speak: true)
    }

    func answerLyricShow(speak: Bool) -> TurnResult {
        presentLyricShow(speak: speak)
        return TurnResult(spoken: lyricShowLine())
    }

    private func presentLyricShow(speak: Bool) {
        let parts = lyricShowParts()
        let line = LyricShowAsk.line(show: parts.show, scrub: parts.scrub)
        let plan = LyricShowDraw.plan(show: parts.show, scrub: parts.scrub)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether lyrics are on the Music page, and whether a finger is on the playhead. Reading them does not seek or toggle lyrics.
    private func lyricShowParts() -> (show: String, scrub: String) {
        (LyricsToggle.liveShow ? "On" : "Off", ScrubState.shared.fraction == nil ? "Off" : "On")
    }

    private func lyricShowLine() -> String {
        let parts = lyricShowParts()
        return LyricShowAsk.line(show: parts.show, scrub: parts.scrub)
    }

    /// The usage meter, or a spoken "how is the usage meter set", says the comparison and whether alerts are on.
    func sayUsageMeter() {
        presentUsageMeter(speak: true)
    }

    func answerUsageMeter(speak: Bool) -> TurnResult {
        presentUsageMeter(speak: speak)
        return TurnResult(spoken: usageMeterLine())
    }

    private func presentUsageMeter(speak: Bool) {
        let parts = usageMeterParts()
        let line = UsageMeterAsk.line(meter: parts.meter, alerts: parts.alerts)
        let plan = UsageMeterDraw.plan(meter: parts.meter, alerts: parts.alerts)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The comparison the Usage card shows, and whether limit alerts are on. Reading them does not scan logs or say a token count.
    private func usageMeterParts() -> (meter: String, alerts: String) {
        let limit = UserDefaults.standard.integer(forKey: "usage.claudeBlockLimit")
        let alerts = UserDefaults.standard.object(forKey: "usage.alerts") as? Bool ?? true
        return (limit > 0 ? "Custom" : "Busiest", alerts ? "On" : "Off")
    }

    private func usageMeterLine() -> String {
        let parts = usageMeterParts()
        return UsageMeterAsk.line(meter: parts.meter, alerts: parts.alerts)
    }

    /// The Polyglot bar, or a spoken "is the polyglot bar pinned", says the pin and the floating captions.
    func sayPolyglotBar() {
        presentPolyglotBar(speak: true)
    }

    func answerPolyglotBar(speak: Bool) -> TurnResult {
        presentPolyglotBar(speak: speak)
        return TurnResult(spoken: polyglotBarLine())
    }

    private func presentPolyglotBar(speak: Bool) {
        let parts = polyglotBarParts()
        let line = PolyglotBarAsk.line(pin: parts.pin, float: parts.float)
        let plan = PolyglotBarDraw.plan(pin: parts.pin, float: parts.float)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The pin and the floating strip the Polyglot page shows. Reading them does not start a translation or copy a line.
    private func polyglotBarParts() -> (pin: String, float: String) {
        let bar = PolyglotController.shared
        return (bar.isPinned ? "On" : "Off", bar.isPoppedOut ? "Open" : "Closed")
    }

    private func polyglotBarLine() -> String {
        let parts = polyglotBarParts()
        return PolyglotBarAsk.line(pin: parts.pin, float: parts.float)
    }

    /// Extra dictation modes, or a spoken "how many extra dictation modes", says the count and which kind is in use.
    func sayExtraMode() {
        presentExtraMode(speak: true)
    }

    func answerExtraMode(speak: Bool) -> TurnResult {
        presentExtraMode(speak: speak)
        return TurnResult(spoken: extraModeLine())
    }

    private func presentExtraMode(speak: Bool) {
        let parts = extraModeParts()
        let line = ExtraModeAsk.line(extra: parts.extra, using: parts.using)
        let plan = ExtraModeDraw.plan(extra: parts.extra, using: parts.using)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Modes saved beside the built-in set, and whether the chosen key is one of them. A mode's instructions stay unread.
    /// Reading the folder does not start dictation or add a mode. A file that will not decode is skipped, as the Modes card skips it.
    private func extraModeParts() -> (extra: String, using: String) {
        let folder = ZeusPaths.supportDirectory.appendingPathComponent("Dictation/modes", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let built = Set(DictationMode.builtIns.map(\.key))
        var yours = Set<String>()
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let mode = try? JSONDecoder().decode(DictationMode.self, from: data),
                  !built.contains(mode.key) else { continue }
            yours.insert(mode.key)
        }
        guard yours.count <= 99 else { return ("100", "Built-in") }
        let key = UserDefaults.standard.string(forKey: "dictation.mode") ?? "voice"
        if built.contains(key) { return (String(yours.count), "Built-in") }
        if yours.contains(key) { return (String(yours.count), "Yours") }
        return ("0", "Missing")
    }

    private func extraModeLine() -> String {
        let parts = extraModeParts()
        return ExtraModeAsk.line(extra: parts.extra, using: parts.using)
    }

    /// The stickies, or a spoken "how many stickies are saved", says the count and how many sit on an edge.
    func sayStickyBoard() {
        presentStickyBoard(speak: true)
    }

    func answerStickyBoard(speak: Bool) -> TurnResult {
        presentStickyBoard(speak: speak)
        return TurnResult(spoken: stickyBoardLine())
    }

    private func presentStickyBoard(speak: Bool) {
        let parts = stickyBoardParts()
        let line = StickyBoardAsk.line(saved: parts.saved, edge: parts.edge)
        let plan = StickyBoardDraw.plan(saved: parts.saved, edge: parts.edge)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved notes, and how many are tucked on a screen edge. A missing file is none.
    /// A file that will not decode stays unread. Reading it does not open a note or speak its words.
    private func stickyBoardParts() -> (saved: String, edge: String) {
        let url = ZeusPaths.supportDirectory.appendingPathComponent("stickies.json")
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) else { return ("0", "0") }
        guard !directory.boolValue,
              let data = try? Data(contentsOf: url), !data.isEmpty else { return ("Bad", "0") }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let notes = try? decoder.decode([StickyNote].self, from: data), notes.count <= 999 else {
            return ("1000", "0")
        }
        return (String(notes.count), String(notes.filter(\.isOnEdge).count))
    }

    private func stickyBoardLine() -> String {
        let parts = stickyBoardParts()
        return StickyBoardAsk.line(saved: parts.saved, edge: parts.edge)
    }

    /// The live equaliser, or a spoken "what is the equaliser doing", says the state and how many apps are being shaped.
    func sayBandLive() {
        presentBandLive(speak: true)
    }

    func answerBandLive(speak: Bool) -> TurnResult {
        presentBandLive(speak: speak)
        return TurnResult(spoken: bandLiveLine())
    }

    private func presentBandLive(speak: Bool) {
        let parts = bandLiveParts()
        let line = BandLiveAsk.line(live: parts.live, apps: parts.apps)
        let plan = BandLiveDraw.plan(live: parts.live, apps: parts.apps)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The equaliser's current state. A missing controller has not been checked. Reading it does not start a tap or say an app name.
    private func bandLiveParts() -> (live: String, apps: String) {
        BandLiveVoice.snapshot()
    }

    private func bandLiveLine() -> String {
        let parts = bandLiveParts()
        return BandLiveAsk.line(live: parts.live, apps: parts.apps)
    }

    /// The music display hold, or a spoken "is music keeping the display awake", says the switch and the live hold.
    func sayMusicHold() {
        presentMusicHold(speak: true)
    }

    func answerMusicHold(speak: Bool) -> TurnResult {
        presentMusicHold(speak: speak)
        return TurnResult(spoken: musicHoldLine())
    }

    private func presentMusicHold(speak: Bool) {
        let parts = musicHoldParts()
        let line = MusicHoldAsk.line(ask: parts.ask, hold: parts.hold)
        let plan = MusicHoldDraw.plan(ask: parts.ask, hold: parts.hold)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Day to day switch, and whether the display assertion is held. Reading them does not start a hold or change the switch.
    private func musicHoldParts() -> (ask: String, hold: String) {
        let ask = SettingsStore.shared.bool(MusicAwakeHold.settingID) ? "On" : "Off"
        let hold = MusicAwakeHold.shared.isHolding ? "On" : "Off"
        return (ask, hold)
    }

    private func musicHoldLine() -> String {
        let parts = musicHoldParts()
        return MusicHoldAsk.line(ask: parts.ask, hold: parts.hold)
    }

    /// The notch alerts, or a spoken "are notch alerts on", says the mirror and whether older alerts were cleared.
    func sayAlertMirror() {
        presentAlertMirror(speak: true)
    }

    func answerAlertMirror(speak: Bool) -> TurnResult {
        presentAlertMirror(speak: speak)
        return TurnResult(spoken: alertMirrorLine())
    }

    private func presentAlertMirror(speak: Bool) {
        let parts = alertMirrorParts()
        let line = AlertMirrorAsk.line(show: parts.show, cleared: parts.cleared)
        let plan = AlertMirrorDraw.plan(show: parts.show, cleared: parts.cleared)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The mirror switch and the clear-all mark. Reading them does not open Notification Center or clear an alert.
    private func alertMirrorParts() -> (show: String, cleared: String) {
        let show = UserDefaults.standard.bool(forKey: "notifications.mirror")
        let cleared = UserDefaults.standard.integer(forKey: "notifications.clearedThrough")
        return (show ? "On" : "Off", cleared > 0 ? "Marked" : "None")
    }

    private func alertMirrorLine() -> String {
        let parts = alertMirrorParts()
        return AlertMirrorAsk.line(show: parts.show, cleared: parts.cleared)
    }

    /// The lock chimes, or a spoken "how loud are the lock chimes", says the volume and whether sound feedback lets them play.
    func sayChimeLoud() {
        presentChimeLoud(speak: true)
    }

    func answerChimeLoud(speak: Bool) -> TurnResult {
        presentChimeLoud(speak: speak)
        return TurnResult(spoken: chimeLoudLine())
    }

    private func presentChimeLoud(speak: Bool) {
        let parts = chimeLoudParts()
        let line = ChimeLoudAsk.line(loud: parts.loud, hear: parts.hear)
        let plan = ChimeLoudDraw.plan(loud: parts.loud, hear: parts.hear)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The volume the Lock and wake slider shows, and whether sound feedback is on. Reading them does not play a chime.
    private func chimeLoudParts() -> (loud: String, hear: String) {
        let raw = SettingsStore.shared.double(ChimeSettingsKey.volume)
        let loud = Int(min(max(raw, 0), 100).rounded())
        let hear = (UserDefaults.standard.object(forKey: "sound.on") as? Bool) ?? true
        return (String(loud), hear ? "On" : "Off")
    }

    private func chimeLoudLine() -> String {
        let parts = chimeLoudParts()
        return ChimeLoudAsk.line(loud: parts.loud, hear: parts.hear)
    }

    /// The clipboard search, or a spoken "is the clipboard search empty", says the field and whether it narrows the list.
    func sayClipSearch() {
        presentClipSearch(speak: true)
    }

    func answerClipSearch(speak: Bool) -> TurnResult {
        presentClipSearch(speak: speak)
        return TurnResult(spoken: clipSearchLine())
    }

    private func presentClipSearch(speak: Bool) {
        let parts = clipSearchParts()
        let line = ClipSearchAsk.line(field: parts.field, reach: parts.reach)
        let plan = ClipSearchDraw.plan(field: parts.field, reach: parts.reach)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The search field, and whether it keeps every clip, some, or none. The words stay unread. Nothing is copied or cleared.
    private func clipSearchParts() -> (field: String, reach: String) {
        guard let bar = notch.topBar else { return ("Missing", "All") }
        let query = ClipboardSearchState.shared.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return ("Empty", "All") }
        let total = bar.clipboard.entries.count
        let found = bar.clipboard.search(query).count
        if total == 0 || found == 0 { return ("Typed", "None") }
        if found >= total { return ("Typed", "All") }
        return ("Typed", "Some")
    }

    private func clipSearchLine() -> String {
        let parts = clipSearchParts()
        return ClipSearchAsk.line(field: parts.field, reach: parts.reach)
    }

    /// The Recordly screen, or a spoken "which recordly screen is open", says capture or editor and whether a recording is open.
    func sayRecordlyScreen() {
        presentRecordlyScreen(speak: true)
    }

    func answerRecordlyScreen(speak: Bool) -> TurnResult {
        presentRecordlyScreen(speak: speak)
        return TurnResult(spoken: recordlyScreenLine())
    }

    private func presentRecordlyScreen(speak: Bool) {
        let parts = recordlyScreenParts()
        let line = RecordlyScreenAsk.line(screen: parts.screen, reel: parts.reel)
        let plan = RecordlyScreenDraw.plan(screen: parts.screen, reel: parts.reel)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The screen the Recordly page is showing, and whether a project is open. A failure reason and a file stay unread.
    /// Reading them does not start a recording or list windows.
    private func recordlyScreenParts() -> (screen: String, reel: String) {
        let recordly = RecordlyController.shared
        let reel = recordly.project == nil ? "None" : "Saved"
        switch recordly.phase {
        case .editor: return ("Editor", reel)
        case .failed: return ("Failed", reel)
        default: return ("Capture", reel)
        }
    }

    private func recordlyScreenLine() -> String {
        let parts = recordlyScreenParts()
        return RecordlyScreenAsk.line(screen: parts.screen, reel: parts.reel)
    }

    /// The calendar grid, or a spoken "which month is the calendar showing", says the month and whether a quick add is typed.
    func sayCalendarGrid() {
        presentCalendarGrid(speak: true)
    }

    func answerCalendarGrid(speak: Bool) -> TurnResult {
        presentCalendarGrid(speak: speak)
        return TurnResult(spoken: calendarGridLine())
    }

    private func presentCalendarGrid(speak: Bool) {
        let parts = calendarGridParts()
        let line = CalendarGridAsk.line(month: parts.month, draft: parts.draft)
        let plan = CalendarGridDraw.plan(month: parts.month, draft: parts.draft)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The month on the grid, and whether the quick-add field has text. The words stay unread. Nothing is added.
    private func calendarGridParts() -> (month: String, draft: String) {
        guard let bar = notch.topBar else { return ("Missing", "Empty") }
        let month = ZeusDates.calendar().isDate(bar.calendarMonth, equalTo: Date(), toGranularity: .month) ? "This" : "Other"
        let draft = bar.quickAddText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Empty" : "Typed"
        return (month, draft)
    }

    private func calendarGridLine() -> String {
        let parts = calendarGridParts()
        return CalendarGridAsk.line(month: parts.month, draft: parts.draft)
    }

    /// The live spectrum, or a spoken "is the spectrum running", says whether it is running and whether a track is playing.
    func sayWavesLive() {
        presentWavesLive(speak: true)
    }

    func answerWavesLive(speak: Bool) -> TurnResult {
        presentWavesLive(speak: speak)
        return TurnResult(spoken: wavesLiveLine())
    }

    private func presentWavesLive(speak: Bool) {
        let parts = wavesLiveParts()
        let line = WavesLiveAsk.line(run: parts.run, track: parts.track)
        let plan = WavesLiveDraw.plan(run: parts.run, track: parts.track)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether the spectrum tap is running, and whether a track is playing. The song stays unread. Nothing is started.
    private func wavesLiveParts() -> (run: String, track: String) {
        let run = AudioSpectrumService.shared.running
        let track = notch.topBar?.nowPlaying?.isPlaying == true
        return (run ? "On" : "Off", track ? "On" : "Off")
    }

    private func wavesLiveLine() -> String {
        let parts = wavesLiveParts()
        return WavesLiveAsk.line(run: parts.run, track: parts.track)
    }

    /// Learned shortcuts, or a spoken "how many learned shortcuts are saved", says the count and whether one was saved today.
    func sayLearnedBoard() {
        presentLearnedBoard(speak: true)
    }

    func answerLearnedBoard(speak: Bool) -> TurnResult {
        presentLearnedBoard(speak: speak)
        return TurnResult(spoken: learnedBoardLine())
    }

    private func presentLearnedBoard(speak: Bool) {
        let parts = learnedBoardParts()
        let line = LearnedBoardAsk.line(saved: parts.saved, today: parts.today)
        let plan = LearnedBoardDraw.plan(saved: parts.saved, today: parts.today)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved shortcuts, and whether one was saved today. A missing file is none. A file that will not decode stays unread.
    /// The phrases stay unread. Nothing is learned or undone.
    private func learnedBoardParts() -> (saved: String, today: String) {
        let url = ZeusPaths.learnedShortcuts
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) else { return ("0", "None") }
        guard !directory.boolValue, let data = try? Data(contentsOf: url), !data.isEmpty,
              let book = try? JSONDecoder().decode(LearnedBook.self, from: data), book.items.count <= 999 else {
            return ("Bad", "None")
        }
        let today = book.items.contains { ZeusDates.calendar().isDateInToday($0.savedAt) }
        return (String(book.items.count), today ? "Today" : "None")
    }

    private func learnedBoardLine() -> String {
        let parts = learnedBoardParts()
        return LearnedBoardAsk.line(saved: parts.saved, today: parts.today)
    }

    /// The chat search, or a spoken "is the chat search empty", says the field and whether it narrows the list.
    func sayChatSearch() {
        presentChatSearch(speak: true)
    }

    func answerChatSearch(speak: Bool) -> TurnResult {
        presentChatSearch(speak: speak)
        return TurnResult(spoken: chatSearchLine())
    }

    private func presentChatSearch(speak: Bool) {
        let parts = chatSearchParts()
        let line = ChatSearchAsk.line(field: parts.field, reach: parts.reach)
        let plan = ChatSearchDraw.plan(field: parts.field, reach: parts.reach)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The search field, and whether it keeps every chat, some, or none. Titles stay unread. Nothing is opened.
    private func chatSearchParts() -> (field: String, reach: String) {
        let chat = ChatModel.shared
        let query = chat.search.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return ("Empty", "All") }
        let total = chat.conversations.count
        let found = chat.filtered.count
        if total == 0 || found == 0 { return ("Typed", "None") }
        if found >= total { return ("Typed", "All") }
        return ("Typed", "Some")
    }

    private func chatSearchLine() -> String {
        let parts = chatSearchParts()
        return ChatSearchAsk.line(field: parts.field, reach: parts.reach)
    }

    /// The weather page, or a spoken "is the forecast ready", says the forecast and whether the rain banner is showing.
    func sayWeatherPage() {
        presentWeatherPage(speak: true)
    }

    func answerWeatherPage(speak: Bool) -> TurnResult {
        presentWeatherPage(speak: speak)
        return TurnResult(spoken: weatherPageLine())
    }

    private func presentWeatherPage(speak: Bool) {
        let parts = weatherPageParts()
        let line = WeatherPageAsk.line(forecast: parts.forecast, banner: parts.banner)
        let plan = WeatherPageDraw.plan(forecast: parts.forecast, banner: parts.banner)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same states the Weather page shows. The sky, the city, and the rain time stay unread. Nothing is fetched.
    private func weatherPageParts() -> (forecast: String, banner: String) {
        guard let bar = notch.topBar else { return ("Missing", "Hidden") }
        if let weather = bar.weather {
            return ("Ready", weather.rainSoon() == nil ? "Hidden" : "Shown")
        }
        let city = bar.weatherCity.trimmingCharacters(in: .whitespaces)
        if city.isEmpty, !TimeZone.current.identifier.contains("/") { return ("Needs", "Hidden") }
        return ("Waiting", "Hidden")
    }

    private func weatherPageLine() -> String {
        let parts = weatherPageParts()
        return WeatherPageAsk.line(forecast: parts.forecast, banner: parts.banner)
    }

    /// The Home note, or a spoken "is a home note saved", says whether one is saved and whether its card is on Home.
    func sayHomeNote() {
        presentHomeNote(speak: true)
    }

    func answerHomeNote(speak: Bool) -> TurnResult {
        presentHomeNote(speak: speak)
        return TurnResult(spoken: homeNoteLine())
    }

    private func presentHomeNote(speak: Bool) {
        let parts = homeNoteParts()
        let line = HomeNoteAsk.line(saved: parts.saved, card: parts.card)
        let plan = HomeNoteDraw.plan(saved: parts.saved, card: parts.card)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether the pinned note has text, and whether a Home slot is the note card. The words stay unread. Nothing is written.
    private func homeNoteParts() -> (saved: String, card: String) {
        let text = (notch.topBar?.note ?? UserDefaults.standard.string(forKey: "topBar.note") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let stored = (1...HomeSlots.count).map { SettingsStore.shared.string(HomeSlots.settingID(slot: $0)) }
        let on = HomeSlots(stored).kinds.contains(.note)
        return (text.isEmpty ? "None" : "Set", on ? "On" : "Off")
    }

    private func homeNoteLine() -> String {
        let parts = homeNoteParts()
        return HomeNoteAsk.line(saved: parts.saved, card: parts.card)
    }

    /// The agent queue, or a spoken "how many agents are working", says the working count and who needs you.
    func sayAgentWork() {
        presentAgentWork(speak: true)
    }

    func answerAgentWork(speak: Bool) -> TurnResult {
        presentAgentWork(speak: speak)
        return TurnResult(spoken: agentWorkLine())
    }

    private func presentAgentWork(speak: Bool) {
        let parts = agentWorkParts()
        let line = AgentWorkAsk.line(work: parts.work, need: parts.need)
        let plan = AgentWorkDraw.plan(work: parts.work, need: parts.need)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// How many sessions are working, and how many need you. Names stay unread. Nothing is started or stopped.
    private func agentWorkParts() -> (work: String, need: String) {
        let sessions = notch.model.sessions
        let working = sessions.filter { $0.status == .working }.count
        let needing = sessions.filter { $0.status == .needsYou }.count
        if working > 99 || needing > 99 { return ("100", "0") }
        return (String(working), String(needing))
    }

    private func agentWorkLine() -> String {
        let parts = agentWorkParts()
        return AgentWorkAsk.line(work: parts.work, need: parts.need)
    }

    /// Saved dictations, or a spoken "how many dictations are saved", says the count and how many were saved today.
    func sayDictationList() {
        presentDictationList(speak: true)
    }

    func answerDictationList(speak: Bool) -> TurnResult {
        presentDictationList(speak: speak)
        return TurnResult(spoken: dictationListLine())
    }

    private func presentDictationList(speak: Bool) {
        let parts = dictationListParts()
        let line = DictationListAsk.line(saved: parts.saved, today: parts.today)
        let plan = DictationListDraw.plan(saved: parts.saved, today: parts.today)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Folders under the dictation history. Dates come from the folder, not the words inside. Nothing is deleted.
    private func dictationListParts() -> (saved: String, today: String) {
        let folder = ZeusPaths.supportDirectory.appendingPathComponent("Dictation/history", isDirectory: true)
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &directory) else { return ("0", "0") }
        guard directory.boolValue else { return ("Bad", "0") }
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey], options: [.skipsHiddenFiles])
        } catch {
            return ("Bad", "0")
        }
        let dirs = urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        guard dirs.count <= 999 else { return ("1000", "0") }
        let calendar = ZeusDates.calendar()
        let today = dirs.filter { url in
            guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
            return calendar.isDateInToday(date)
        }.count
        return (String(dirs.count), String(today))
    }

    private func dictationListLine() -> String {
        let parts = dictationListParts()
        return DictationListAsk.line(saved: parts.saved, today: parts.today)
    }

    /// The to-do line, or a spoken "is the to-do line empty", says whether a to-do is typed and how many suggestions are showing.
    func sayTodoLine() {
        presentTodoLine(speak: true)
    }

    func answerTodoLine(speak: Bool) -> TurnResult {
        presentTodoLine(speak: speak)
        return TurnResult(spoken: todoLineLine())
    }

    private func presentTodoLine(speak: Bool) {
        let parts = todoLineParts()
        let line = TodoLineAsk.line(draft: parts.draft, ideas: parts.ideas)
        let plan = TodoLineDraw.plan(draft: parts.draft, ideas: parts.ideas)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The typed line and the suggestions the page can show. The words stay unread. Nothing is added.
    private func todoLineParts() -> (draft: String, ideas: String) {
        let todo = TodoController.shared
        let typed = !todo.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let ideas = min(todo.suggestions.count, 3)
        return (typed ? "Typed" : "Empty", String(ideas))
    }

    private func todoLineLine() -> String {
        let parts = todoLineParts()
        return TodoLineAsk.line(draft: parts.draft, ideas: parts.ideas)
    }

    /// Saved meetings, or a spoken "how many meetings are saved", says the count and how many were saved today.
    func sayMeetingList() {
        presentMeetingList(speak: true)
    }

    func answerMeetingList(speak: Bool) -> TurnResult {
        presentMeetingList(speak: speak)
        return TurnResult(spoken: meetingListLine())
    }

    private func presentMeetingList(speak: Bool) {
        let parts = meetingListParts()
        let line = MeetingListAsk.line(saved: parts.saved, today: parts.today)
        let plan = MeetingListDraw.plan(saved: parts.saved, today: parts.today)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Meeting files on this Mac. Dates come from the file, not the notes inside. Nothing is started or opened.
    private func meetingListParts() -> (saved: String, today: String) {
        let folder = ScribeMeetingStore.standard.directory
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &directory) else { return ("0", "0") }
        guard directory.boolValue else { return ("Bad", "0") }
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey], options: [.skipsHiddenFiles])
        } catch {
            return ("Bad", "0")
        }
        let files = urls.filter { url in
            url.pathExtension == "json" && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) != false
        }
        guard files.count <= 999 else { return ("1000", "0") }
        let calendar = ZeusDates.calendar()
        let today = files.filter { url in
            guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
            return calendar.isDateInToday(date)
        }.count
        return (String(files.count), String(today))
    }

    private func meetingListLine() -> String {
        let parts = meetingListParts()
        return MeetingListAsk.line(saved: parts.saved, today: parts.today)
    }

    /// The tiling picture, or a spoken "how many windows are tiled", says the window count and the screen count.
    func sayTileLayout() {
        presentTileLayout(speak: true)
    }

    func answerTileLayout(speak: Bool) -> TurnResult {
        presentTileLayout(speak: speak)
        return TurnResult(spoken: tileLayoutLine())
    }

    private func presentTileLayout(speak: Bool) {
        let parts = tileLayoutParts()
        let line = TileLayoutAsk.line(windows: parts.windows, screens: parts.screens)
        let plan = TileLayoutDraw.plan(windows: parts.windows, screens: parts.screens)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The picture already on the controller. Reading it does not refresh Accessibility or move a window.
    private func tileLayoutParts() -> (windows: String, screens: String) {
        let picture = TilingController.shared.picture
        let windows = picture.reduce(0) { $0 + $1.tiles.count }
        let screens = picture.count
        guard windows <= 99, screens <= 99 else { return ("100", "0") }
        if windows == 0 { return ("0", "None") }
        guard screens >= 1 else { return ("Bad", "None") }
        return (String(windows), String(screens))
    }

    private func tileLayoutLine() -> String {
        let parts = tileLayoutParts()
        return TileLayoutAsk.line(windows: parts.windows, screens: parts.screens)
    }

    /// The keep-awake page, or a spoken "is keep awake running", says whether it is running and how it ends.
    func sayAwakeRun() {
        presentAwakeRun(speak: true)
    }

    func answerAwakeRun(speak: Bool) -> TurnResult {
        presentAwakeRun(speak: speak)
        return TurnResult(spoken: awakeRunLine())
    }

    private func presentAwakeRun(speak: Bool) {
        let parts = awakeRunParts()
        let line = AwakeRunAsk.line(run: parts.run, end: parts.end)
        let plan = AwakeRunDraw.plan(run: parts.run, end: parts.end)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The session already on screen. Reading it does not start, stop, or arm lid-closed mode.
    private func awakeRunParts() -> (run: String, end: String) {
        let insomnia = InsomniaController.shared
        let session = insomnia.session
        if session.isActive {
            return ("On", session.isOpenEnded ? "Open" : "Timed")
        }
        switch insomnia.entryMode {
        case .until:
            return InsomniaDuration.parseClock(insomnia.untilText) == nil ? ("Off", "Needs") : ("Off", "Until")
        case .length:
            return insomnia.duration.indefinite ? ("Off", "Open") : ("Off", "Timed")
        }
    }

    private func awakeRunLine() -> String {
        let parts = awakeRunParts()
        return AwakeRunAsk.line(run: parts.run, end: parts.end)
    }

    /// The picked day, or a spoken "how many events are on this day", says the count and how many are all day.
    func sayDayEvents() {
        presentDayEvents(speak: true)
    }

    func answerDayEvents(speak: Bool) -> TurnResult {
        presentDayEvents(speak: speak)
        return TurnResult(spoken: dayEventsLine())
    }

    private func presentDayEvents(speak: Bool) {
        let parts = dayEventsParts()
        let line = DayEventsAsk.line(see: parts.see, count: parts.count, all: parts.all)
        let plan = DayEventsDraw.plan(see: parts.see, count: parts.count, all: parts.all)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The list already on the calendar page. Reading it does not fetch events or add one.
    private func dayEventsParts() -> (see: String, count: String, all: String) {
        guard let bar = notch.topBar else { return ("Missing", "0", "None") }
        if bar.calendarAccess == .denied { return ("Off", "Hidden", "Hidden") }
        let events = bar.events(on: bar.calendarDay)
        guard events.count <= 99 else { return (bar.calendarAccess == .granted ? "Ready" : "Waiting", "100", "0") }
        if events.isEmpty {
            return (bar.calendarAccess == .granted ? "Ready" : "Waiting", "0", "None")
        }
        let all = events.filter(\.isAllDay).count
        return (bar.calendarAccess == .granted ? "Ready" : "Waiting", String(events.count), String(all))
    }

    private func dayEventsLine() -> String {
        let parts = dayEventsParts()
        return DayEventsAsk.line(see: parts.see, count: parts.count, all: parts.all)
    }

    /// The reminders page, or a spoken "how many reminders are showing", says the count and how many are flagged.
    func sayReminderCount() {
        presentReminderCount(speak: true)
    }

    func answerReminderCount(speak: Bool) -> TurnResult {
        presentReminderCount(speak: speak)
        return TurnResult(spoken: reminderCountLine())
    }

    private func presentReminderCount(speak: Bool) {
        let parts = reminderCountParts()
        let line = ReminderCountAsk.line(see: parts.see, shown: parts.shown, mark: parts.mark)
        let plan = ReminderCountDraw.plan(see: parts.see, shown: parts.shown, mark: parts.mark)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The list already loaded. Reading it does not fetch reminders, ask for access, or tick one.
    private func reminderCountParts() -> (see: String, shown: String, mark: String) {
        let reminders = RemindersController.shared
        if !reminders.allowed { return ("Off", "Hidden", "Hidden") }
        let shown = reminders.visibleItems
        if !reminders.loaded, shown.isEmpty { return ("Loading", "Hidden", "Hidden") }
        guard shown.count <= 99 else { return ("Ready", "100", "0") }
        if shown.isEmpty { return ("Ready", "0", reminders.items.isEmpty ? "Clear" : "Narrow") }
        return ("Ready", String(shown.count), String(shown.filter(\.flagged).count))
    }

    private func reminderCountLine() -> String {
        let parts = reminderCountParts()
        return ReminderCountAsk.line(see: parts.see, shown: parts.shown, mark: parts.mark)
    }

    /// The shelf, or a spoken "how many shelf files are media", says the media count and the other-file count.
    func sayShelfMedia() {
        presentShelfMedia(speak: true)
    }

    func answerShelfMedia(speak: Bool) -> TurnResult {
        presentShelfMedia(speak: speak)
        return TurnResult(spoken: shelfMediaLine())
    }

    private func presentShelfMedia(speak: Bool) {
        let parts = shelfMediaParts()
        let line = ShelfMediaAsk.line(media: parts.media, other: parts.other)
        let plan = ShelfMediaDraw.plan(media: parts.media, other: parts.other)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The files already on the shelf. Extensions decide media. Names stay unspoken, and nothing is opened.
    private func shelfMediaParts() -> (media: String, other: String) {
        guard let shelf = notch.topBar?.shelf else { return ("Missing", "0") }
        let media = shelf.filter(\.isMedia).count
        let other = shelf.count - media
        guard media <= 999, other <= 999 else { return ("1000", "0") }
        return (String(media), String(other))
    }

    private func shelfMediaLine() -> String {
        let parts = shelfMediaParts()
        return ShelfMediaAsk.line(media: parts.media, other: parts.other)
    }

    /// The Continuity list, or a spoken "how many machines are paired", says the count and whether every name fits.
    func sayPairList() {
        presentPairList(speak: true)
    }

    func answerPairList(speak: Bool) -> TurnResult {
        presentPairList(speak: speak)
        return TurnResult(spoken: pairListLine())
    }

    private func presentPairList(speak: Bool) {
        let parts = pairListParts()
        let line = PairListAsk.line(count: parts.count, list: parts.list)
        let plan = PairListDraw.plan(count: parts.count, list: parts.list)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The machines already on the Continuity tab. Reading them does not refresh Beamer or speak a name.
    private func pairListParts() -> (count: String, list: String) {
        let count = BeamerModel.shared.status.machines.count
        guard count <= 99 else { return ("100", "Some") }
        return (String(count), count > PairListAsk.shown ? "Some" : "All")
    }

    private func pairListLine() -> String {
        let parts = pairListParts()
        return PairListAsk.line(count: parts.count, list: parts.list)
    }

    /// Routine history, or a spoken "how many routines have run", says the count and how many visible runs failed.
    func sayRoutineHistory() {
        presentRoutineHistory(speak: true)
    }

    func answerRoutineHistory(speak: Bool) -> TurnResult {
        presentRoutineHistory(speak: speak)
        return TurnResult(spoken: routineHistoryLine())
    }

    private func presentRoutineHistory(speak: Bool) {
        let parts = routineHistoryParts()
        let line = RoutineHistoryAsk.line(kept: parts.kept, list: parts.list, fail: parts.fail)
        let plan = RoutineHistoryDraw.plan(kept: parts.kept, list: parts.list, fail: parts.fail)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The history file. An unreadable file stays unread. Reading it does not run a routine, and names stay unspoken.
    private func routineHistoryParts() -> (kept: String, list: String, fail: String) {
        let checked = RoutineStore.standard.loadChecked()
        guard !checked.unreadable else { return ("Bad", "All", "0") }
        let runs = checked.contents.runs
        guard runs.count <= 999 else { return ("1000", "Some", "0") }
        let failed = runs.prefix(RoutineHistoryAsk.shownLimit).filter(\.failed).count
        let list = runs.count > RoutineHistoryAsk.shownLimit ? "Some" : "All"
        return (String(runs.count), list, String(failed))
    }

    private func routineHistoryLine() -> String {
        let parts = routineHistoryParts()
        return RoutineHistoryAsk.line(kept: parts.kept, list: parts.list, fail: parts.fail)
    }

    /// The clipboard, or a spoken "how many clipboard images", says the image count and the link count.
    func sayClipKinds() {
        presentClipKinds(speak: true)
    }

    func answerClipKinds(speak: Bool) -> TurnResult {
        presentClipKinds(speak: speak)
        return TurnResult(spoken: clipKindsLine())
    }

    private func presentClipKinds(speak: Bool) {
        let parts = clipKindsParts()
        let line = ClipKindsAsk.line(images: parts.images, links: parts.links)
        let plan = ClipKindsDraw.plan(images: parts.images, links: parts.links)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The clips already kept. Kinds match the Images and Links chips. Words, paths, and apps stay unspoken.
    private func clipKindsParts() -> (images: String, links: String) {
        guard let entries = notch.topBar?.clipboard.entries else { return ("Missing", "0") }
        let images = entries.filter { ClipboardFilter.images.includes($0) }.count
        let links = entries.filter { ClipboardFilter.links.includes($0) }.count
        guard images <= 99, links <= 99 else { return ("100", "0") }
        return (String(images), String(links))
    }

    private func clipKindsLine() -> String {
        let parts = clipKindsParts()
        return ClipKindsAsk.line(images: parts.images, links: parts.links)
    }

    /// The alerts page, or a spoken "how many apps have alerts", says the waiting count and the app count.
    func sayAlertGroups() {
        presentAlertGroups(speak: true)
    }

    func answerAlertGroups(speak: Bool) -> TurnResult {
        presentAlertGroups(speak: speak)
        return TurnResult(spoken: alertGroupsLine())
    }

    private func presentAlertGroups(speak: Bool) {
        let parts = alertGroupsParts()
        let line = AlertGroupsAsk.line(see: parts.see, alerts: parts.alerts, apps: parts.apps)
        let plan = AlertGroupsDraw.plan(see: parts.see, alerts: parts.alerts, apps: parts.apps)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The alerts already loaded. Grouping drops the names. Nothing is refreshed, cleared, or opened.
    private func alertGroupsParts() -> (see: String, alerts: String, apps: String) {
        let alerts = NotificationsController.shared
        if !alerts.enabled { return ("Off", "Hidden", "Hidden") }
        if alerts.failure == .noAccess, alerts.visibleItems.isEmpty { return ("Access", "Hidden", "Hidden") }
        if alerts.failure != nil, alerts.visibleItems.isEmpty { return ("Failed", "Hidden", "Hidden") }
        let visible = alerts.visibleItems
        if visible.isEmpty { return ("Clear", "Hidden", "Hidden") }
        let groups = AlertGrouping.groups(visible) { _ in "" }
        guard visible.count <= 99, groups.count <= 99, groups.count >= 1 else { return ("Ready", "100", "0") }
        return ("Ready", String(visible.count), String(groups.count))
    }

    private func alertGroupsLine() -> String {
        let parts = alertGroupsParts()
        return AlertGroupsAsk.line(see: parts.see, alerts: parts.alerts, apps: parts.apps)
    }

    /// Memory, or a spoken "how many memory pages", says the saved count and how many are pinned.
    func sayMemoryPages() {
        presentMemoryPages(speak: true)
    }

    func answerMemoryPages(speak: Bool) -> TurnResult {
        presentMemoryPages(speak: speak)
        return TurnResult(spoken: memoryPagesLine())
    }

    private func presentMemoryPages(speak: Bool) {
        let parts = memoryPagesParts()
        let line = MemoryPagesAsk.line(saved: parts.saved, pinned: parts.pinned)
        let plan = MemoryPagesDraw.plan(saved: parts.saved, pinned: parts.pinned)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved pages. A file that cannot be read stays unread. Titles stay unspoken, and nothing is opened.
    private func memoryPagesParts() -> (saved: String, pinned: String) {
        let loaded = WikiStore.standard.loadPages()
        guard loaded.failures.isEmpty else { return ("Bad", "0") }
        guard loaded.pages.count <= 999 else { return ("1000", "0") }
        return (String(loaded.pages.count), String(loaded.pages.filter(\.pinned).count))
    }

    private func memoryPagesLine() -> String {
        let parts = memoryPagesParts()
        return MemoryPagesAsk.line(saved: parts.saved, pinned: parts.pinned)
    }

    /// The Recordly button, or a spoken "what does the recordly button say", says that word and any countdown digit.
    func sayRecordlyButton() {
        presentRecordlyButton(speak: true)
    }

    func answerRecordlyButton(speak: Bool) -> TurnResult {
        presentRecordlyButton(speak: speak)
        return TurnResult(spoken: recordlyButtonLine())
    }

    private func presentRecordlyButton(speak: Bool) {
        let parts = recordlyButtonParts()
        let line = RecordlyButtonAsk.line(place: parts.place, word: parts.word, left: parts.left)
        let plan = RecordlyButtonDraw.plan(place: parts.place, word: parts.word, left: parts.left)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same word the capture button shows. Reading it does not start, stop, or name a source.
    private func recordlyButtonParts() -> (place: String, word: String, left: String) {
        let recordly = RecordlyController.shared
        if case .editor = recordly.phase { return ("Hidden", "Hidden", "Hidden") }
        if recordly.isCountingDown {
            guard let left = recordly.countdownRemaining, (1...3).contains(left) else { return ("Shown", "Bad", "0") }
            return ("Shown", "Countdown", String(left))
        }
        if recordly.isStopping { return ("Shown", "Saving", "None") }
        if recordly.isRecording { return ("Shown", "Stop", "None") }
        if recordly.isStarting { return ("Shown", "Starting", "None") }
        return ("Shown", "Record", "None")
    }

    private func recordlyButtonLine() -> String {
        let parts = recordlyButtonParts()
        return RecordlyButtonAsk.line(place: parts.place, word: parts.word, left: parts.left)
    }

    /// The new chat form, or a spoken "is the new chat form open", says whether it is filled. Nothing is started.
    func sayNewChatForm() {
        presentNewChatForm(speak: true)
    }

    func answerNewChatForm(speak: Bool) -> TurnResult {
        presentNewChatForm(speak: speak)
        return TurnResult(spoken: newChatFormLine())
    }

    private func presentNewChatForm(speak: Bool) {
        let parts = newChatFormParts()
        let line = NewChatFormAsk.line(form: parts.form, line: parts.line, folder: parts.folder)
        let plan = NewChatFormDraw.plan(form: parts.form, line: parts.line, folder: parts.folder)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The form already on the chat page. The instruction and the folder name stay unspoken, and nothing is launched.
    private func newChatFormParts() -> (form: String, line: String, folder: String) {
        let hub = AgentHub.shared
        guard hub.creating else { return ("Closed", "Hidden", "Hidden") }
        let typed = !hub.newInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let name = URL(fileURLWithPath: hub.newDirectory).lastPathComponent
        return ("Open", typed ? "Typed" : "Empty", name.isEmpty ? "None" : "Set")
    }

    private func newChatFormLine() -> String {
        let parts = newChatFormParts()
        return NewChatFormAsk.line(form: parts.form, line: parts.line, folder: parts.folder)
    }

    /// The usage page, or a spoken "how many usage cards are showing", says the card count and how many have sessions.
    func sayUsageCards() {
        presentUsageCards(speak: true)
    }

    func answerUsageCards(speak: Bool) -> TurnResult {
        presentUsageCards(speak: speak)
        return TurnResult(spoken: usageCardsLine())
    }

    private func presentUsageCards(speak: Bool) {
        let parts = usageCardsParts()
        let line = UsageCardsAsk.line(shown: parts.shown, week: parts.week)
        let plan = UsageCardsDraw.plan(shown: parts.shown, week: parts.week)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The cards already loaded. Reading them does not scan logs or speak token counts.
    private func usageCardsParts() -> (shown: String, week: String) {
        let providers = UsageModel.shared.providers
        guard providers.count <= 99 else { return ("100", "0") }
        let week = providers.filter(\.hasData).count
        return (String(providers.count), String(week))
    }

    private func usageCardsLine() -> String {
        let parts = usageCardsParts()
        return UsageCardsAsk.line(shown: parts.shown, week: parts.week)
    }

    /// Downloads and Desktop, or a spoken "is downloads access allowed", says each folder's access. Nothing is requested.
    func sayFolderScope() {
        presentFolderScope(speak: true)
    }

    func answerFolderScope(speak: Bool) -> TurnResult {
        presentFolderScope(speak: speak)
        return TurnResult(spoken: folderScopeLine())
    }

    private func presentFolderScope(speak: Bool) {
        let parts = folderScopeParts()
        let line = FolderScopeAsk.line(downloads: parts.downloads, desktop: parts.desktop)
        let plan = FolderScopeDraw.plan(downloads: parts.downloads, desktop: parts.desktop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same states the two rows show. A folder that has not been asked is not probed, and nothing is requested.
    private func folderScopeParts() -> (downloads: String, desktop: String) {
        (folderScopeWord(FolderAccess.status(for: .downloads)), folderScopeWord(FolderAccess.status(for: .desktop)))
    }

    private func folderScopeWord(_ status: FolderAccess.Status) -> String {
        switch status {
        case .granted: "Allowed"
        case .denied: "Off"
        case .notDetermined: "Not asked"
        }
    }

    private func folderScopeLine() -> String {
        let parts = folderScopeParts()
        return FolderScopeAsk.line(downloads: parts.downloads, desktop: parts.desktop)
    }

    /// A session reply, or a spoken "is a session reply open", says whether it is typed and sending. Nothing is sent.
    func saySessionReply() {
        presentSessionReply(speak: true)
    }

    func answerSessionReply(speak: Bool) -> TurnResult {
        presentSessionReply(speak: speak)
        return TurnResult(spoken: sessionReplyLine())
    }

    private func presentSessionReply(speak: Bool) {
        let parts = sessionReplyParts()
        let line = SessionReplyAsk.line(pane: parts.pane, line: parts.line, send: parts.send)
        let plan = SessionReplyDraw.plan(pane: parts.pane, line: parts.line, send: parts.send)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The reply already on the selected session. The words stay unspoken, and nothing is sent.
    private func sessionReplyParts() -> (pane: String, line: String, send: String) {
        let hub = AgentHub.shared
        guard let id = hub.selectedSession, hub.sessions.contains(where: { $0.id == id }) else {
            return ("Hidden", "Hidden", "Hidden")
        }
        let typed = !hub.replyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return ("Open", typed ? "Typed" : "Empty", hub.sending ? "Sending" : "Ready")
    }

    private func sessionReplyLine() -> String {
        let parts = sessionReplyParts()
        return SessionReplyAsk.line(pane: parts.pane, line: parts.line, send: parts.send)
    }

    /// The track, or a spoken "how far through the track", says whether it is playing and the percent. The title stays unspoken.
    func sayTrackPlace() {
        presentTrackPlace(speak: true)
    }

    func answerTrackPlace(speak: Bool) -> TurnResult {
        presentTrackPlace(speak: speak)
        return TurnResult(spoken: trackPlaceLine())
    }

    private func presentTrackPlace(speak: Bool) {
        let parts = trackPlaceParts()
        let line = TrackPlaceAsk.line(play: parts.play, through: parts.through)
        let plan = TrackPlaceDraw.plan(play: parts.play, through: parts.through)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The item already on the music page. The title and artist stay unspoken, and nothing is skipped.
    private func trackPlaceParts() -> (play: String, through: String) {
        guard let item = notch.topBar?.nowPlaying else { return ("None", "Hidden") }
        let play = item.isPlaying ? "Playing" : "Paused"
        guard item.duration > 0, item.duration.isFinite else { return (play, "Hidden") }
        let elapsed = item.elapsed()
        guard elapsed.isFinite else { return (play, "Hidden") }
        let percent = Int((min(max(elapsed / item.duration, 0), 1) * 100).rounded())
        guard (0...100).contains(percent) else { return ("Bad", "0") }
        return (play, String(percent))
    }

    private func trackPlaceLine() -> String {
        let parts = trackPlaceParts()
        return TrackPlaceAsk.line(play: parts.play, through: parts.through)
    }

    /// The open meeting notes, or a spoken "how many meeting decisions", says the two counts. The words stay unspoken.
    func sayMeetingNotes() {
        presentMeetingNotes(speak: true)
    }

    func answerMeetingNotes(speak: Bool) -> TurnResult {
        presentMeetingNotes(speak: speak)
        return TurnResult(spoken: meetingNotesLine())
    }

    private func presentMeetingNotes(speak: Bool) {
        let parts = meetingNotesParts()
        let line = MeetingNotesAsk.line(see: parts.see, decisions: parts.decisions, actions: parts.actions)
        let plan = MeetingNotesDraw.plan(see: parts.see, decisions: parts.decisions, actions: parts.actions)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The notes already on the Scribe page. Reading them does not start a meeting, and the words stay unspoken.
    private func meetingNotesParts() -> (see: String, decisions: String, actions: String) {
        let scribe = ScribeController.shared
        switch scribe.phase {
        case .processing:
            return ("Writing", "Hidden", "Hidden")
        case .complete:
            return meetingNoteCounts(scribe.notes ?? ScribeMeetingNotes())
        case .idle:
            if let recap = scribe.openedRecap { return meetingNoteCounts(recap.notes) }
            return ("Hidden", "Hidden", "Hidden")
        default:
            return ("Hidden", "Hidden", "Hidden")
        }
    }

    private func meetingNoteCounts(_ notes: ScribeMeetingNotes) -> (see: String, decisions: String, actions: String) {
        let decisions = notes.decisions.count
        let actions = notes.actionItems.count
        guard decisions <= 99, actions <= 99 else { return ("Ready", "100", "0") }
        return ("Ready", String(decisions), String(actions))
    }

    private func meetingNotesLine() -> String {
        let parts = meetingNotesParts()
        return MeetingNotesAsk.line(see: parts.see, decisions: parts.decisions, actions: parts.actions)
    }

    /// The world clock card, or a spoken "how many world clock cities", says the count and whether every city fits.
    func sayWorldClockCard() {
        presentWorldClockCard(speak: true)
    }

    func answerWorldClockCard(speak: Bool) -> TurnResult {
        presentWorldClockCard(speak: speak)
        return TurnResult(spoken: worldClockCardLine())
    }

    private func presentWorldClockCard(speak: Bool) {
        let parts = worldClockCardParts()
        let line = WorldClockCardAsk.line(count: parts.count, list: parts.list)
        let plan = WorldClockCardDraw.plan(count: parts.count, list: parts.list)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same cities the card parses. Names and times stay unspoken, and the list is not changed.
    private func worldClockCardParts() -> (count: String, list: String) {
        let zones = WorldClockZones.parse(SettingsStore.shared.string("home.worldClock.zones"))
        guard zones.count <= 99 else { return ("100", "Some") }
        return (String(zones.count), zones.count > WorldClockCardAsk.shown ? "Some" : "All")
    }

    private func worldClockCardLine() -> String {
        let parts = worldClockCardParts()
        return WorldClockCardAsk.line(count: parts.count, list: parts.list)
    }

    /// The notch, or a spoken "is the notch open", says the shape and the card that is showing.
    func sayNotchShape() {
        presentNotchShape(speak: true)
    }

    func answerNotchShape(speak: Bool) -> TurnResult {
        presentNotchShape(speak: speak)
        return TurnResult(spoken: notchShapeLine())
    }

    private func presentNotchShape(speak: Bool) {
        let parts = notchShapeParts()
        let line = NotchShapeAsk.line(shape: parts.shape, face: parts.face)
        let plan = NotchShapeDraw.plan(shape: parts.shape, face: parts.face)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same shape and card the island draws. Page names, alert text, and agent names stay unspoken.
    /// The notch is not opened or closed.
    private func notchShapeParts() -> (shape: String, face: String) {
        let model = notch.model
        switch model.presentation {
        case .panel:
            return ("Panel", "Page")
        case .closed:
            return ("Closed", model.alerts.visible.isEmpty ? "None" : "Alert")
        case .peek:
            return ("Peek", peekFace(model))
        }
    }

    /// The peek card, in the same order the island draws it.
    private func peekFace(_ model: NotchModel) -> String {
        if model.approval != nil { return "Ask" }
        if model.completion != nil { return "Done" }
        if model.failure != nil || model.peekSession?.status == .stalled { return "Trouble" }
        if model.selectionEdit != nil { return "Edit" }
        if model.workBehind?.streaming == true { return "Work" }
        if model.recap != nil { return "Recap" }
        return "None"
    }

    private func notchShapeLine() -> String {
        let parts = notchShapeParts()
        return NotchShapeAsk.line(shape: parts.shape, face: parts.face)
    }

    /// Today's brain list, or a spoken "how many brain tasks are showing", says the count and how many are for today.
    func sayBrainToday() {
        presentBrainToday(speak: true)
    }

    func answerBrainToday(speak: Bool) -> TurnResult {
        presentBrainToday(speak: speak)
        return TurnResult(spoken: brainTodayLine())
    }

    private func presentBrainToday(speak: Bool) {
        let parts = brainTodayParts()
        let line = BrainTodayAsk.line(see: parts.see, shown: parts.shown, today: parts.today)
        let plan = BrainTodayDraw.plan(see: parts.see, shown: parts.shown, today: parts.today)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same list the Today card already drew. Names and paths stay unspoken, and no folder is scanned.
    private func brainTodayParts() -> (see: String, shown: String, today: String) {
        let model = BrainTodayModel.shared
        if model.loadedAt != nil, model.root == nil { return ("Missing", "Hidden", "Hidden") }
        if model.tasks.isEmpty {
            return model.loadedAt == nil ? ("Reading", "Hidden", "Hidden") : ("Clear", "0", "None")
        }
        guard model.tasks.count <= 99 else { return ("100", "100", "100") }
        let today = model.tasks.filter(\.dueToday).count
        return ("Ready", String(model.tasks.count), String(today))
    }

    private func brainTodayLine() -> String {
        let parts = brainTodayParts()
        return BrainTodayAsk.line(see: parts.see, shown: parts.shown, today: parts.today)
    }
}

import AppKit
import AVFoundation
import CoreAudio
import CoreLocation
import EventKit
import Observation
import ServiceManagement
import SwiftUI
import ZeusCore

/// One option in the catalog (`SettingsCatalog.all`, generated from the Glance inventory table).
struct SettingOption: Identifiable, Sendable {
    enum Kind: Sendable { case toggle, choice, slider, text, action, status }
    /// live: wired here. custom: a hand-built row elsewhere on the page. stub: stored and exported, labelled "Coming".
    enum State: Sendable { case live, custom, stub }
    struct Range: Sendable { let min: Double; let max: Double; let step: Double }

    let id: String
    let section: SettingsNavigation.Section
    let group: String
    let title: String
    let note: String
    let kind: Kind
    let choices: [String]
    let range: Range?
    let defaultValue: String
    let state: State
    let todo: String

    /// Words the sidebar search matches.
    var haystack: String { [title, note, group, section.title, todo].joined(separator: " ").lowercased() }

    /// Unfinished options stay stored and exported but never show, in any section.
    var isShown: Bool { state != .stub }
}

extension SettingsCatalog {
    static func option(_ id: String) -> SettingOption? { all.first { $0.id == id } }
    static func options(in section: SettingsNavigation.Section) -> [SettingOption] { all.filter { $0.section == section && $0.isShown } }

    /// Every hit for a sidebar query: each word must appear somewhere in the option.
    static func search(_ query: String) -> [SettingOption] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        return all.filter { option in option.isShown && words.allSatisfy { option.haystack.contains($0) } }
    }
}

/// Values for catalog options, saved as `opt.<id>` strings. Snapshots never write defaults.
@MainActor
@Observable
final class SettingsStore {
    static let shared = SettingsStore()

    private(set) var values: [String: String] = [:]
    /// Extra status text the app fills in (agents, sockets); read by status rows.
    var statusOverrides: [String: (Bool, String)] = [:]
    @ObservationIgnored var onChange: ((String) -> Void)?
    @ObservationIgnored var actions: [String: @MainActor () -> Void] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    /// Background reads of the login-item status. A toggle made while one is in flight invalidates it, so the
    /// old answer cannot put the switch back.
    @ObservationIgnored private var launchReads = LatestRun()
    /// What macOS says about the microphone, and the one way Zeus raises its prompt from a click here. Tests
    /// replace both, so no real prompt is ever raised from a test.
    @ObservationIgnored var microphoneAccess: @MainActor () -> ScribeMicrophoneAccess = {
        ScribeMicrophoneAccess(authorizationRaw: AVCaptureDevice.authorizationStatus(for: .audio).rawValue)
    }
    @ObservationIgnored var askForMicrophone: @MainActor () -> Void = {}
    /// Bumped when the microphone answer may have changed, so a row that shows it reads it again.
    private(set) var microphoneEpoch = 0

    /// Where a change came from. Only the owner's own click may opt in to automatic recording.
    enum ChangeOrigin: Sendable { case person, reset, importFile }

    static func key(_ id: String) -> String { "opt." + id }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // `topBar.halo` (what the notch read) and `halo.style` (what the picker wrote) are one setting now.
        if !TopBarStyle.isSnapshot {
            HaloMigration.run(defaults: defaults)
            SystemHUDMigration.run(defaults: defaults)
            SystemHUDMigration.retireNotchVolumeHUD(defaults: defaults)
            ScreenShareMigration.run(defaults: defaults)
        }
        for option in SettingsCatalog.all where option.state != .custom {
            values[option.id] = defaults.string(forKey: Self.key(option.id)) ?? option.defaultValue
        }
        if defaults.string(forKey: Self.key(PhysicalPointerSettings.defaultsKey)) == nil,
           PhysicalPointerSettings.enabled(storedValue: defaults.object(forKey: PhysicalPointerSettings.defaultsKey) as? Bool) {
            values[PhysicalPointerSettings.defaultsKey] = "true"
        }
        // One shared request per key, so a double click raises one prompt.
        askForMicrophone = { [weak self] in
            Task { @MainActor in
                await PermissionPrompts.shared.run("microphone") { _ = await AVCaptureDevice.requestAccess(for: .audio) }
                self?.microphoneMayHaveChanged()
            }
        }
        refreshLaunchAtLogin()
    }

    func microphoneMayHaveChanged() { microphoneEpoch &+= 1 }

    /// What stops an automatic start, or nil when nothing does or the choice is not automatic. Reads the epoch, so
    /// a row that shows it refreshes when the microphone answer changes.
    func autoStartBlock() -> ScribeAutoStartBlock? {
        _ = microphoneEpoch
        return ScribeAutoStartReadiness.resolve(
            mode: ScribeAutoStartMode.parse(string(ScribeAutoStartMode.settingID)),
            optIn: ScribeAutoStartOptIn.date(defaults: defaults) != nil,
            microphone: microphoneAccess(),
            hasRecorded: ScribeAutoStartOptIn.hasRecorded(defaults: defaults)).block
    }

    /// Shows what macOS has registered, not the stored default. `SMAppService.status` is a synchronous
    /// round trip to the login-items daemon and can take seconds, so it is read off the main thread
    /// (once per call) and the switch draws from `values`, never from the service. Nothing is registered here.
    func refreshLaunchAtLogin() {
        guard !TopBarStyle.isSnapshot, LaunchAtLogin.isBundled else { return }
        let read = launchReads.begin()
        Task { [weak self] in
            let on = await Task.detached(priority: .userInitiated) { LaunchAtLogin.currentStatus() }.value
            guard let self, self.launchReads.isCurrent(read) else { return }
            let text = on ? "true" : "false"
            if self.values[Self.launchAtLoginID] != text { self.values[Self.launchAtLoginID] = text }
        }
    }

    static let launchAtLoginID = "general.launchAtLogin"

    func string(_ id: String) -> String { values[id] ?? defaults.string(forKey: Self.key(id)) ?? SettingsCatalog.option(id)?.defaultValue ?? "" }
    func bool(_ id: String) -> Bool { string(id) == "true" }
    /// Never NaN, infinite or beyond a billion, so `Int(store.double(...))` cannot trap on a hand-edited value.
    func double(_ id: String) -> Double {
        let value = Double(string(id)) ?? 0
        return value.isFinite ? min(max(value, -1_000_000_000), 1_000_000_000) : 0
    }
    func words(_ id: String) -> [String] {
        string(id).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
    }

    func set(_ id: String, _ value: String, origin: ChangeOrigin = .person) {
        if id == ScribeAutoStartMode.settingID { applyAutoStartChoice(value, origin: origin) }
        guard values[id] != value else { return }
        values[id] = value
        if !TopBarStyle.isSnapshot {
            defaults.set(value, forKey: Self.key(id))
            if id == PhysicalPointerSettings.defaultsKey {
                defaults.set(value == "true", forKey: PhysicalPointerSettings.defaultsKey)
            } else if defaults === UserDefaults.standard, id == "dictation.behavior" {
                let mapped: DictationBehavior = DictationBehavior.allCases.first { $0.title == value || $0.rawValue == value } ?? .holdToSpeak
                DictationSettings.shared.behavior = mapped
            } else if defaults === UserDefaults.standard, id == "dictation.language" {
                DictationSettings.shared.language = DictationLanguage(persistedValue: value)
            }
        }
        onChange?(id)
    }

    /// The one seam for the opt-in to automatic recording. It runs before the unchanged-value check, so a click on
    /// the choice already showing still gives the opt-in. A reset or an import can only withdraw it: whatever they
    /// carry, the stamp is written as if "Ask me" was chosen. Only a click asks macOS, and only if it never asked.
    private func applyAutoStartChoice(_ value: String, origin: ChangeOrigin) {
        guard !TopBarStyle.isSnapshot else { return }
        let mode = ScribeAutoStartMode.parse(value)
        ScribeAutoStartOptIn.record(mode: mode == .automatic && origin != .person ? .ask : mode, defaults: defaults)
        if origin == .person, mode == .automatic, microphoneAccess() == .notAsked { askForMicrophone() }
    }

    func boolBinding(_ id: String) -> Binding<Bool> {
        if id == Self.launchAtLoginID, !TopBarStyle.isSnapshot, LaunchAtLogin.isBundled {
            // Drives the real SMAppService state; a refused change shows an alert and the switch stays put.
            // The getter reads the cached value (see `refreshLaunchAtLogin`), never the service.
            return Binding(get: { self.bool(id) }, set: { on in self.applyLaunchAtLogin(on) })
        }
        return Binding(get: { self.bool(id) }, set: { self.set(id, $0 ? "true" : "false") })
    }

    private func applyLaunchAtLogin(_ on: Bool) {
        launchReads.invalidate()
        let problem = LaunchAtLogin.set(on)
        // Store what macOS now says. Changing the stored value makes the switch redraw.
        let actual = LaunchAtLogin.isOn
        values[Self.launchAtLoginID] = actual ? "true" : "false"
        defaults.set(actual ? "true" : "false", forKey: Self.key(Self.launchAtLoginID))
        if let problem {
            let alert = NSAlert()
            alert.messageText = "Launch at login"
            alert.informativeText = problem
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }
    func stringBinding(_ id: String) -> Binding<String> {
        Binding(get: { self.string(id) }, set: { self.set(id, $0) })
    }

    // MARK: Reset

    /// Hand-built rows that live in ExtraPreferences, by section, so a section reset covers them too.
    static let extraKeys: [SettingsNavigation.Section: [String]] = [
        .notifications: ["notify.approvals", "notify.agentDone", "notify.calendarLead", "notify.reminders", "notify.focus", "notify.quietSharing"],
        .sounds: ["sound.on", "sound.volume", "sound.approval", "sound.done", "sound.todo", "sound.voiceStart", "sound.voiceStop", "sound.voiceDone", "sound.voiceError"],
        .shortcuts: ["shortcut.openNotch", "shortcut.quickTodo"],
        .interview: ["interview.hide"],
    ]

    func resettable(_ section: SettingsNavigation.Section) -> Bool {
        Self.extraKeys[section] != nil || SettingsCatalog.options(in: section).contains { $0.state != .custom && Self.isValue($0.kind) }
    }

    func reset(_ section: SettingsNavigation.Section) {
        for option in SettingsCatalog.options(in: section) where option.state != .custom && Self.isValue(option.kind) {
            set(option.id, option.defaultValue, origin: .reset)
        }
        if section == .sounds {
            set(ChimeSettingsKey.closePath, "", origin: .reset)
            set(ChimeSettingsKey.openPath, "", origin: .reset)
            ChimeSettingsPersistence.clearChosenFiles(defaults: defaults)
        }
        if section == .dictation, defaults === UserDefaults.standard {
            DictationSettings.shared.behavior = .holdToSpeak
            DictationSettings.shared.language = .automatic
            DictationSettings.shared.restoreClipboard = true
        }
        if let keys = Self.extraKeys[section] { ExtraPreferences.shared.reset(keys) }
    }

    private static func isValue(_ kind: SettingOption.Kind) -> Bool { kind != .action && kind != .status }

    // MARK: Import and export

    /// How an imported value for a stored ZEUS key is checked before it is applied.
    enum AppRule {
        case bool
        case text(Int)
        case number(ClosedRange<Double>)
        /// A string or a finite number, for keys whose storage type another file owns.
        case scalar
        /// A whole number (no fraction) in the range.
        case whole(ClosedRange<Int>)
        /// A string that names a case of an app enum.
        case named(@Sendable (String) -> Bool)

        func accepts(_ value: Any) -> Bool {
            switch self {
            case .whole(let range):
                guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
                let double = number.doubleValue
                guard double.isFinite, double == double.rounded(), abs(double) < 1e9 else { return false }
                return range.contains(Int(double))
            case .named(let isValid):
                guard let text = value as? String, text.count <= 200 else { return false }
                return isValid(text)
            case .bool:
                guard let number = value as? NSNumber else { return false }
                return CFGetTypeID(number) == CFBooleanGetTypeID()
            case .text(let limit):
                guard let text = value as? String else { return false }
                return text.count <= limit
            case .number(let range):
                guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
                return number.doubleValue.isFinite && range.contains(number.doubleValue)
            case .scalar:
                if let text = value as? String { return text.count <= 200 }
                guard let number = value as? NSNumber else { return false }
                return number.doubleValue.isFinite
            }
        }
    }

    private static let boolKeys = [
        "notify.approvals", "notify.agentDone", "notify.reminders", "notify.focus", "notify.quietSharing",
        "notifications.mirror",
        "sound.on", "sound.approval", "sound.done", "sound.todo", "sound.voiceStart", "sound.voiceStop", "sound.voiceDone", "sound.voiceError",
        "interview.hide", "avatar.alwaysInNotch", "showCaptions", "showMenuBarIcon",
        "topBar.cues", "topBar.musicWings", "topBar.celsius",
        "dictation.enabled", "dictation.autoSwitch", "dictation.pauseMedia", "dictation.restoreClipboard", "dictation.sounds",
        "dictation.preview", "dictation.engineForVoice", "dictation.alwaysType",
        "prompter.voice", "prompter.followPresentation", "prompter.followAdvances",
        "prompterWindow.private", "prompterWindow.mirror", "prompterWindow.countdown",
        "insomnia.lidClosed",
        "agents.completionCards", "agents.completionSound", "agents.quietFullScreen", "agents.voiceStop",
        "todo.reminders", "todo.learning",
        "proactive.brief", "proactive.nudges",
        "meters.menuBar.cpu", "meters.menuBar.memory", "meters.menuBar.battery",
        "meters.menuBar.fans", "meters.menuBar.network", "meters.menuBar.bars",
        "meters.menuBar.temp", "meters.menuBar.gpu",
        "sound.menuBar.microphone", "sound.menuBar.apps",
        "focus.menuBar", "brightness.menuBar", "nightShift.menuBar", "trueTone.menuBar",
        "clipboard.menuBar", "appSwitcher.menuBar", "snap.menuBar",
    ]

    // Left out of an export on purpose: `dictation.typedApps` (a list, and the apps differ per Mac),
    // `voice.engine` (it only counts once confirmed on this Mac, see `voice.engine.userSelected`), the voice
    // pause timers, and every key, which lives in the Keychain. An import never selects a cloud engine or
    // voice (`importWouldSelectCloud`), since this Mac may already hold that service's key.

    private static let otherRules: [String: AppRule] = [
        "notify.calendarLead": .number(0...180),
        "sound.volume": .number(0...100),
        "shortcut.openNotch": .text(40), "shortcut.quickTodo": .text(40),
        "pushToTalk": .scalar, "talk.shortcut": .scalar, ShortcutStore.secondTalkKey: .scalar, "dictation.shortcut": .scalar, "dictation.key": .scalar,
        "topBar.tabs": .text(2000), "topBar.tabs.known": .text(2000), "topBar.weatherCity": .text(120),
        "snap.menuBar.preset": .text(64),
        // 0 is "Forever", so it must survive an export and import.
        "dictation.mode": .text(64), "dictation.keepDays": .whole(0...3650),
        // The keys the dictation and voice models really write (DictationSettings, VoiceSettings).
        "dictation.language": .text(64),
        "dictation.engine": .named { TranscriptionEngineKind(rawValue: $0) != nil },
        "dictation.behavior": .named { DictationBehavior(rawValue: $0) != nil },
        "voice.ttsProvider": .named { VoiceTTSProvider(rawValue: $0) != nil },
        "voice.kokoro.voice": .text(64), "voice.kokoro.speed": .number(0.25...4),
        "prompter.size": .number(8...120), "prompter.speed": .number(1...300),
        "code.tool": .text(64), "code.terminal": .text(64),
    ]

    /// Every stored ZEUS key an export carries, each with the check an import applies. Never secrets: keys live in the keychain.
    static let appRules: [String: AppRule] = {
        var rules = otherRules
        for key in boolKeys { rules[key] = .bool }
        // Privacy and control switches the Settings pages own (they are not `opt.` values).
        rules[WakeWordController.defaultsKey] = .bool
        rules[DriveAutonomy.settingsKey] = .text(64)
        return rules
    }()

    static var appKeys: [String] { appRules.keys.sorted() }

    /// Switches an imported file may leave alone or turn off, never on: they open the camera, microphone,
    /// system audio tap, local network, screen capture, or loosen what Zeus may do. A person turns these on locally.
    static let neverEnabledByImport: Set<String> = [
        "voice.answers", "voice.heyZeus", "privacy.lyrics", "privacy.details", "music.browserMedia",
        "lights.liveSpectrum", "lights.shortcutPeeks", "lights.hud.replaceSystem", "present.physicalPointer",
        "notify.system", "notify.replaceBanners", "notify.mirror", "general.showInScreenSharing", "general.launchAtLogin",
        "lights.airDrop", "lights.screenshot", "lights.earbuds", "lights.focus", "earbuds.listeningMode", "about.autoUpdate",
        "face.presence", "privacy.biometricApproval", "voiceid.enabled", "audio.equaliser", "camera.preview",
        "talk.seeScreen", "talk.drawOnScreen", "pointing.enabled", "pointing.sendScreenshot", "pointing.textEntry", "pointing.dictationFnControl",
        "pointing.memory.enabled", "annotate.enabled",
        "dictation.enabled", "prompter.followPresentation", "prompter.followAdvances",
        "browserAgent.enabled", "browserAgent.watchesEnabled", "explanation.enabled", "insomnia.lidClosed", "beamer.autoStart",
        "lockScreen.enabled", "lockScreen.showTrackDetails", "lockScreen.lyrics",
        // It reads other apps' window frames and moves their windows.
        "tiling.enabled",
        // It listens on the local network and advertises this Mac.
        "fling.enabled", "fling.autoAcceptPaired", "fling.openLinks",
        // Mac utilities: always opt-in on this Mac, never turned on by an imported file.
        "clipboard.autoClear", "clipboard.cleanLinks",
        "clipboard.clearOnSleep", "clipboard.clearOnLock", "clipboard.autoCleanURLs", "clipboard.persistHistory",
        "shelf.nearCursorTray", "quickPanel.enabled", "wallpaper.enabled",
        "notch.downloadsSection", "notch.embeddedCamera", "notch.gestures", "notch.watchRegion",
        "audio.headphoneQuiet", "audio.priorityEnabled",
        "music.blockAutoLaunch", "music.blockMediaKeyOnly", "bluetooth.offDuringSleep",
        "display.cursorKeys", "display.halfStepBrightness", "display.xdrHeadroom",
        "fan.controlEnabled",
        "keepAwake.onSelectedApps", "keepAwake.onACPower", "keepAwake.onExternalDisplay",
        "dock.preview", "dock.clickActions",
        "mouse.reverseWheel", "mouse.reverseHorizontal", "mouse.smoothScroll", "mouse.linearScroll",
        "mouse.scrollZoom",
        "mouse.linearAccel", "mouse.sideButtons", "mouse.buttonShortcuts", "mouse.buttonDragGestures",
        "mouse.threeFingerMiddleClick", "mouse.debounce",
        "keyboard.debounce", "keyboard.superKey", "snippets.autoExpand", "shortcuts.takeoverMacOS",
        "windows.appSwitcher", "windows.edgeSnap", "windows.modifierDrag",
        "windows.greenButtonMaximize", "windows.fixedSpaceOrder", "windows.focusFollowsMouse",
        "windows.quitOnClose", "windows.quitProtection",
        "finder.cutPaste", "finder.f2Rename", "finder.pasteImageAsPNG", "finder.newFile",
        "finder.dmgInstall", "finder.dmgAutoWatch",
        "capture.expiringLink.enabled",
        "utils.cleaner.reminder",
        "machine.alerts",
    ]
    /// Privacy/safety switches an imported file may leave alone or turn on, never off.
    static let neverDisabledByImport: Set<String> = [
        "general.meetingMode",
        "explanation.localOnly",
    ]
    /// Text/URL options an imported file may never set or export, because they direct outbound network
    /// requests, govern safety allowlists, or reference machine-local paths/UIDs.
    static let neverImportedOptionIDs: Set<String> = [
        "about.updateFeedURL",
        "capture.expiringLink.endpointURL",
        "capture.expiringLink.publicBaseURL",
        "audio.preferredInputUID",
        "wallpaper.folderPath",
        "wallpaper.lightImagePath",
        "wallpaper.darkImagePath",
        "notch.downloadsFolder",
        "research.folder",
        "usage.extraCodexHomes",
        "browserAgent.alwaysAsk",
        "browserAgent.allowedDomains",
        "fan.perFanManualRPM",
    ]
    /// Choices an imported file may never make, whatever it says, by option id. A person picks these on this Mac.
    static let neverChosenByImport: [String: Set<String>] = {
        var map: [String: Set<String>] = [
            ScribeAutoStartMode.settingID: [ScribeAutoStartMode.automatic.title],
            "assistant.provider": ["OpenAI", "Anthropic"],
            "pointing.provider": ["Anthropic + ElevenLabs", "OpenAI"],
            "browserAgent.mode": ["Act", "Dev"],
            "browserAgent.backend": ["Separate browser (browser-use)"],
            "fling.visibility": ["Everyone nearby"],
            FanControlPolicy.modeSettingID: ["Manual RPM", "Temperature curve"],
            FanControlPolicy.safetyCutoffSettingID: ["98°C"],
            MouseUtilityTransform.sidewaysModifierSettingID: Set(MouseUtilityTransform.sidewaysModifierChoices.filter { $0 != "Off" }),
            MouseUtilityTransform.scrollSpeedSettingID: Set(MouseUtilityTransform.speedChoices.filter { $0 != "1x" }),
            DisplayDeskHardwarePolicy.brightnessStepSettingID: Set(DisplayDeskHardwarePolicy.brightnessStepChoices.filter { $0 != DisplayDeskHardwarePolicy.defaultBrightnessStepChoice }),
        ]
        for action in UtilityShortcutRegistry.ActionID.allCases {
            map[action.settingID] = Set(action.choices.filter { $0 != "Off" })
        }
        return map
    }()
    private static var neverEnabledAppKeys: Set<String> {
        [
            WakeWordController.defaultsKey,
            "dictation.engineForVoice", "dictation.enabled", "dictation.autoSwitch",
            "prompter.voice", "prompter.followPresentation", "prompter.followAdvances",
            "notifications.mirror", "insomnia.lidClosed", "agents.voiceStop",
            "todo.reminders", "proactive.brief", "proactive.nudges",
            "clipboard.menuBar", "focus.menuBar", "snap.menuBar", "appSwitcher.menuBar",
        ]
    }
    /// App-level privacy switches an imported file may never turn off.
    static var neverDisabledAppKeys: Set<String> {
        [
            "prompterWindow.private",
            "interview.hide",
            "notify.quietSharing",
        ]
    }
    /// A cloud transcription engine or a non-local voice provider is only ever chosen on this Mac, by hand.
    static func importWouldSelectCloud(key: String, value: Any) -> Bool {
        guard let raw = value as? String else { return false }
        switch key {
        case "dictation.engine": return TranscriptionEngineKind(rawValue: raw)?.isCloud ?? false
        case "voice.ttsProvider": return VoiceTTSProvider(rawValue: raw).map { $0 != .kokoro && $0 != .chatterbox } ?? false
        case "topBar.weatherCity": return !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default: return false
        }
    }
    /// Choosing the drawn notch makes the closed window take clicks over its own shape, so only a person at this
    /// Mac chooses it. A file may carry Pill and the size rows like any other row.
    static func importWouldSelectDrawnNotch(id: String, value: String) -> Bool {
        id == DrawnNotchModel.Row.style && NotchlessStyle(label: value) == .drawn
    }
    /// Decided on each Mac, never carried over: how far Zeus may drive or which Core Audio device UID is attached.
    private static var neverImportedAppKeys: Set<String> { [DriveAutonomy.settingsKey, "dictation.microphone"] }

    /// Maximum settings import payload accepted in memory (2 MiB).
    static let maxImportBytes = 2 * 1024 * 1024
    /// Maximum snippets imported from a single dotfiles payload.
    static let maxImportedSnippets = 200

    /// Whether an exported option value fits its option: a switch holds true or false, a choice is one of its
    /// choices, a slider is a finite number in its range.
    static func accepts(_ value: String, for option: SettingOption) -> Bool {
        switch option.kind {
        case .toggle: return value == "true" || value == "false"
        case .choice: return option.choices.contains(value)
        case .slider:
            guard let range = option.range, let number = Double(value), number.isFinite else { return false }
            return range.min <= number && number <= range.max
        case .text: return value.count <= 4096
        case .action, .status: return false
        }
    }

    /// A specific talk microphone is a Core Audio id from this Mac: it is never exported. Automatic and This Mac's
    /// microphone are plain names and travel like any other choice. A chime file path is never exported: it
    /// contains this Mac's account name, and another Mac must not play it.
    static func isExportable(id: String, value: String) -> Bool {
        guard ChimeSettingsExport.includes(id: id) else { return false }
        guard !Self.neverImportedOptionIDs.contains(id) else { return false }
        return !(id == TalkMicrophoneChoice.settingID && TalkMicrophoneChoice(stored: value).isSpecificDevice)
    }

    func exportJSON() throws -> Data {
        var app: [String: Any] = [:]
        for key in Self.appKeys where !Self.neverImportedAppKeys.contains(key) {
            if let value = defaults.object(forKey: key), value is String || value is NSNumber { app[key] = value }
        }
        var optionValues = values
        for option in SettingsCatalog.all where option.state == .custom {
            if let value = defaults.string(forKey: Self.key(option.id)) { optionValues[option.id] = value }
        }
        optionValues = optionValues.filter { Self.isExportable(id: $0.key, value: $0.value) }
        var root: [String: Any] = ["format": "zeus.settings", "version": 1, "options": optionValues, "app": app]
        if !TopBarStyle.isSnapshot && !StartupPolicy.current.isQA {
            var dotfiles: [String: Any] = [:]
            let snippets = SnippetStore.shared.snippets.map { ["trigger": $0.trigger, "body": $0.body] }
            if !snippets.isEmpty { dotfiles["snippets"] = snippets }
            if let tileData = try? Data(contentsOf: ZeusPaths.supportDirectory.appendingPathComponent("quick-panel.json")),
               let decodedTiles = QuickPanelPolicy.decodeTiles(tileData) {
                let safeTiles = QuickPanelPolicy.portableTiles(decodedTiles)
                if !safeTiles.isEmpty,
                   let encodedSafe = QuickPanelPolicy.encodeTiles(safeTiles),
                   let tileObj = try? JSONSerialization.jsonObject(with: encodedSafe) {
                    dotfiles["quickPanelTiles"] = tileObj
                }
            }
            if let radialData = try? Data(contentsOf: ZeusPaths.supportDirectory.appendingPathComponent("radial-profiles.json")) {
                let safeProfiles = RadialMenuProfilePolicy.portableProfiles(
                    RadialMenuProfilePolicy.decodeCustomProfiles(radialData)
                )
                if !safeProfiles.isEmpty,
                   let encodedSafe = RadialMenuProfilePolicy.encodeCustomProfiles(safeProfiles),
                   let radialObj = try? JSONSerialization.jsonObject(with: encodedSafe) {
                    dotfiles["radialProfiles"] = radialObj
                }
            }
            if !dotfiles.isEmpty {
                root["dotfiles"] = dotfiles
            }
        }
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }

    /// Applies a file from `exportJSON`; returns how many values changed. Unknown keys, wrong types, unlisted
    /// choices, out-of-range numbers and privacy switches that would turn on are left out; everything is
    /// checked before anything is applied. Pass `dryRun: true` to preview counts without writing anything.
    @discardableResult
    func importJSON(_ data: Data, dryRun: Bool = false) throws -> Int {
        guard data.count <= Self.maxImportBytes else {
            throw CocoaError(.fileReadTooLarge)
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["format"] as? String == "zeus.settings", root["version"] as? Int == 1 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var optionChanges: [(id: String, value: String)] = []
        for (id, raw) in root["options"] as? [String: Any] ?? [:] {
            guard !Self.neverImportedOptionIDs.contains(id) else { continue }
            guard let option = SettingsCatalog.option(id), option.state != .stub, let value = raw as? String,
                  Self.accepts(value, for: option) else { continue }
            if option.kind == .toggle, value == "true", Self.neverEnabledByImport.contains(id) { continue }
            if option.kind == .toggle, value == "false", Self.neverDisabledByImport.contains(id) { continue }
            if Self.importWouldSelectDrawnNotch(id: id, value: value) { continue }
            if Self.neverChosenByImport[id]?.contains(value) == true { continue }
            // A chime file is chosen in the file picker on this Mac. An import never writes the path.
            if ChimeSettingsKey.event(forPathID: id) != nil { continue }
            if values[id] != value { optionChanges.append((id, value)) }
        }
        var appChanges: [(key: String, value: Any)] = []
        for (key, value) in root["app"] as? [String: Any] ?? [:] {
            let rule = Self.appRules[key] ?? (key == HaloMigration.legacyKey ? AppRule.text(64) : nil)
            guard let rule, rule.accepts(value), !Self.neverImportedAppKeys.contains(key) else { continue }
            if Self.neverEnabledAppKeys.contains(key), (value as? NSNumber)?.boolValue == true { continue }
            if Self.neverDisabledAppKeys.contains(key), (value as? NSNumber)?.boolValue == false { continue }
            // An import never moves speech to a cloud service: this Mac may already hold that service's key.
            if Self.importWouldSelectCloud(key: key, value: value) { continue }
            appChanges.append((key, value))
        }
        var dotfilesCount = 0
        let dotfiles = root["dotfiles"] as? [String: Any]
        let rawSnippets = (dotfiles?["snippets"] as? [[String: Any]] ?? []).prefix(Self.maxImportedSnippets)
        let importedSnippets: [(trigger: String, body: String)] = rawSnippets.compactMap { row in
            guard let trigger = row["trigger"] as? String, !trigger.isEmpty, trigger.count <= 80,
                  let body = row["body"] as? String, body.count <= 4000 else { return nil }
            return (trigger, body)
        }
        dotfilesCount += importedSnippets.count
        var safeTilesData: Data?
        if let rawTiles = dotfiles?["quickPanelTiles"],
           let encoded = try? JSONSerialization.data(withJSONObject: rawTiles),
           let decoded = QuickPanelPolicy.decodeTiles(encoded) {
            let safeTiles = QuickPanelPolicy.portableTiles(decoded)
            if !safeTiles.isEmpty, let encodedSafe = QuickPanelPolicy.encodeTiles(safeTiles) {
                safeTilesData = encodedSafe
                dotfilesCount += 1
            }
        }
        var safeRadialData: Data?
        if let rawRadial = dotfiles?["radialProfiles"],
           let encoded = try? JSONSerialization.data(withJSONObject: rawRadial) {
            let decoded = RadialMenuProfilePolicy.decodeCustomProfiles(encoded)
            // Recursively strip machine-local .app paths and .shortcut invocations at every nesting depth.
            let sanitized = RadialMenuProfilePolicy.portableProfiles(decoded)
            if !sanitized.isEmpty, let encodedSafe = RadialMenuProfilePolicy.encodeCustomProfiles(sanitized) {
                safeRadialData = encodedSafe
                dotfilesCount += 1
            }
        }

        guard !dryRun else {
            return optionChanges.count + appChanges.count + dotfilesCount
        }
        for change in optionChanges { set(change.id, change.value, origin: .importFile) }
        for change in appChanges where !TopBarStyle.isSnapshot { defaults.set(change.value, forKey: change.key) }
        if !TopBarStyle.isSnapshot && !StartupPolicy.current.isQA {
            SnippetStore.shared.saveBatch(importedSnippets)
            if let safeTilesData {
                TopBarServices.writeOwnerOnlyAtomic(
                    safeTilesData,
                    to: ZeusPaths.supportDirectory.appendingPathComponent("quick-panel.json")
                )
                QuickPanelController.shared.loadTilesIfNeeded(force: true)
            }
            if let safeRadialData {
                TopBarServices.writeOwnerOnlyAtomic(
                    safeRadialData,
                    to: ZeusPaths.supportDirectory.appendingPathComponent("radial-profiles.json")
                )
                QuickUtilitiesController.shared.reloadCustomRadialProfiles()
            }
        }
        if !TopBarStyle.isSnapshot, let style = HaloMigration.run(defaults: defaults) { values["halo.style"] = style.rawValue }
        ExtraPreferences.shared.reload()
        return optionChanges.count + appChanges.count + dotfilesCount
    }
}

// MARK: Live behaviour behind catalog options

/// Meeting mode: another app holds the microphone, or the display is mirrored for a projector.
@MainActor
enum MeetingState {
    private(set) static var active = false
    private static var refreshInFlight = false

    static func refresh(ownMicInUse: Bool) {
        guard SettingsStore.shared.bool("general.meetingMode"), !TopBarStyle.isSnapshot else { active = false; return }
        let mirrored = displayMirrored()
        if mirrored { active = true; return }
        // Run Core Audio process/device IPC off MainActor so the 2 s check never stalls UI animations.
        guard !refreshInFlight else { return }
        refreshInFlight = true
        let ownPID = ProcessInfo.processInfo.processIdentifier
        Task.detached(priority: .utility) {
            let otherApp = Self.micInUseByAnotherProcess(ownPID: ownPID) ?? (!ownMicInUse && Self.micInUseSomewhere())
            await MainActor.run {
                refreshInFlight = false
                guard SettingsStore.shared.bool("general.meetingMode"), !TopBarStyle.isSnapshot else {
                    active = false
                    return
                }
                active = otherApp || displayMirrored()
            }
        }
    }

    /// Hide commands and project names on cards when asked, or while a meeting is on.
    static var hideDetails: Bool { !SettingsStore.shared.bool("privacy.details") || active }

    private nonisolated static func micInUseSomewhere() -> Bool {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return false }
        var running = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }

    /// Whether a process other than Zeus is recording from any input; nil when Core Audio cannot say.
    private nonisolated static func micInUseByAnotherProcess(ownPID: pid_t) -> Bool? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard !objects.isEmpty, AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return nil }
        let processes = objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).compactMap { object -> MeetingMicPolicy.InputProcess? in
            var pid = pid_t(0)
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var pidAddress = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID,
                                                        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(object, &pidAddress, 0, nil, &pidSize, &pid) == noErr else { return nil }
            var running = UInt32(0)
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            var runningAddress = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningInput,
                                                            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(object, &runningAddress, 0, nil, &runningSize, &running) == noErr else { return nil }
            return MeetingMicPolicy.InputProcess(pid: pid, recording: running != 0)
        }
        return MeetingMicPolicy.anotherProcessRecords(processes, ownPID: ownPID)
    }

    private static func displayMirrored() -> Bool {
        NSScreen.screens.contains { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
            return CGDisplayIsInMirrorSet(id) != 0
        }
    }
}

/// Launch at login through SMAppService. Only a bundled .app can register.
@MainActor
enum LaunchAtLogin {
    static var isBundled: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    /// Synchronous XPC to the login-items daemon: call it only from a background thread (never from a view body).
    nonisolated static func currentStatus() -> Bool {
        Bundle.main.bundleURL.pathExtension == "app" && SMAppService.mainApp.status == .enabled
    }
    static var isOn: Bool { isBundled && currentStatus() }

    /// Why the last register or unregister did not end as asked; nil when it did.
    private(set) static var lastError: String?

    /// Registers or unregisters, then returns nil on success or a message to show.
    @discardableResult
    static func set(_ on: Bool) -> String? {
        guard isBundled, !TopBarStyle.isSnapshot else { return nil }
        let service = SMAppService.mainApp
        do {
            if on {
                if service.status != .enabled { try service.register() }
            } else if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            }
        } catch {
            lastError = "Zeus couldn't \(on ? "turn on" : "turn off") launch at login: \(error.localizedDescription)"
            return lastError
        }
        if on, service.status == .requiresApproval {
            lastError = "Allow Zeus in System Settings › General › Login Items to launch it at login."
        } else {
            lastError = nil
        }
        return lastError
    }
}

/// Status rows: permissions macOS reports, plus the facts ZEUS knows about itself.
@MainActor
enum SettingStatus {
    static func value(_ id: String) -> (Bool, String) {
        if let override = SettingsStore.shared.statusOverrides[id] { return override }
        if TopBarStyle.isSnapshot { return snapshot(id) }
        switch id {
        case "perm.location":
            let status = CLLocationManager().authorizationStatus
            return status == .authorizedAlways ? (true, "Allowed") : (false, status == .denied ? "Denied" : "Optional")
        case "perm.calendar": return eventKit(.event)
        case "perm.reminders": return eventKit(.reminder)
        case "perm.notifications":
            let active = SettingsStore.shared.bool("notify.system")
            return active ? (true, "Enabled") : (false, "Optional · off")
        case "perm.fullDisk":
            let probe = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Safari/Bookmarks.plist")
            return FileHandle(forReadingAtPath: probe.path) != nil ? (true, "Allowed") : (false, "Not needed yet")
        case "perm.automation": return (true, "Asked per app")
        case "dictation.model": return (true, "Apple on-device · no download")
        case "integrations.codex":
            let cliFound = CLILocator.tools.first { $0.name == "codex" }.flatMap(CLILocator.locate) != nil
            return codexConnectionStatus(cliFound: cliFound, hookInstalled: AgentHookInstaller.isInstalled(.codex))
        case "integrations.antigravity":
            let found = ["/Applications/Antigravity.app", NSHomeDirectory() + "/Applications/Antigravity.app"].contains { FileManager.default.fileExists(atPath: $0) }
            return found ? (true, "App found") : (false, "Not installed")
        case "privacy.analytics": return (true, "Off · Zeus sends nothing")
        case "interview.key": return (true, "Not needed")
        case "perm.trustedChats": return (false, "None")
        default: return (false, "Coming")
        }
    }

    static func codexConnectionStatus(cliFound: Bool, hookInstalled: Bool) -> (Bool, String) {
        if hookInstalled { return (true, "Hook installed · approvals") }
        if cliFound { return (true, "Logs only · hook adds approvals") }
        return (false, "Not installed")
    }

    private static func eventKit(_ type: EKEntityType) -> (Bool, String) {
        switch EKEventStore.authorizationStatus(for: type) {
        case .fullAccess: (true, "Allowed")
        case .writeOnly: (true, "Add only")
        case .denied, .restricted: (false, "Denied")
        default: (false, "Not asked")
        }
    }

    private static func snapshot(_ id: String) -> (Bool, String) {
        switch id {
        case "perm.location": (false, "Optional")
        case "perm.calendar", "perm.reminders": (true, "Allowed")
        case "perm.notifications": (false, "Not used yet")
        case "perm.fullDisk": (false, "Not needed yet")
        case "perm.automation": (true, "Asked per app")
        case "dictation.model": (true, "Apple on-device · no download")
        case "integrations.codex": codexConnectionStatus(cliFound: true, hookInstalled: false)
        case "integrations.antigravity": (false, "Not installed")
        case "privacy.analytics": (true, "Off · Zeus sends nothing")
        case "interview.key": (true, "Not needed")
        case "diag.agents": (true, "Claude Code · 2 sessions")
        case "perm.trustedChats": (false, "None")
        default: (false, "Coming")
        }
    }
}

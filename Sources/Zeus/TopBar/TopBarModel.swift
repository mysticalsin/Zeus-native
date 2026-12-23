import AppKit
import Observation
import SwiftUI
import ZeusCore

/// Everything the notch top bar shows beside agents: Home band, music, calendar, weather,
/// clipboard, shelf, focus and dictation, plus the short cues that light the closed notch.
@MainActor
@Observable
final class TopBarModel {
    @ObservationIgnored private let defaults: UserDefaults
    /// Offscreen snapshots give the Record page its own controller with fake displays; nil in the app.
    @ObservationIgnored var recordlyForSnapshot: RecordlyController?
    /// Offscreen snapshots give the Tiling page a seeded controller that reads and starts nothing; nil in the app.
    @ObservationIgnored var tilingForSnapshot: TilingController?
    struct CalendarItem: Identifiable, Equatable {
        let id: String
        var title: String
        var start: Date
        var end: Date
        var isAllDay: Bool
        var colorHex: UInt32
        var location: String?
        var meetingURL: URL?
        var calendarName: String? = nil
        var notes: String? = nil
    }

    struct ReminderItem: Identifiable, Equatable {
        let id: String
        var title: String
        var due: Date?
        var done: Bool
    }

    struct ShelfItem: Identifiable, Equatable {
        let id = UUID()
        var url: URL
        /// Where it came from. Only Fling items are persisted across a relaunch.
        var origin: ShelfOrigin = .local
        /// The Fling stack it arrived in, so a stack can be shown and moved as one.
        var stackID: UUID? = nil
        /// True once its SHA-256 matched what the sender offered.
        var verified = false
        var addedAt = Date()
        var name: String { url.lastPathComponent }
        var isMedia: Bool {
            ["m4a", "mp3", "wav", "aiff", "aif", "caf", "mp4", "mov", "m4v", "flac", "ogg"].contains(url.pathExtension.lowercased())
        }
    }

    struct Battery: Equatable {
        var level: Int
        var charging: Bool
        var pluggedIn: Bool
    }

    /// The phases live in ZeusCore (`DictationFlow` decides them); the top bar only reads the value.
    typealias DictationPhase = ZeusCore.DictationPhase

    enum Access: Equatable { case unknown, granted, denied }

    /// The halo styles live in ZeusCore (one stable id each); the setting is `halo.style`.
    typealias HaloStyle = ZeusCore.HaloStyle

    // MARK: Home customise, tab editor, Calendar page (kept here: this toolchain has no @State)

    /// Home's customise mode: slots wiggle, a click picks a slot, the bar below sets widget, style and backdrop.
    var homeCustomizing = false
    var homePickerSlot: Int?
    /// The notch row's editor: add, remove and drag tabs.
    var tabEditing = false
    var draggedTab: TopBarTab?
    var tabEditorNote: String?
    /// The Calendar page: the month on show, the day picked, the events of the month grid, the one open in details.
    var calendarMonth = Date()
    var calendarDay = Date()
    var calendarEvents: [CalendarItem] = []
    var calendarDetailID: String?
    var quickAddText = ""
    var quickAddNote: String?
    /// The notch Add button speaks and draws the result. The voice command uses its own path.
    var speakQuickAdd: (QuickAddSpeech) -> Void = { _ in }

    enum QuickAddSpeech {
        case added(CalendarQuickAdd.Parsed)
        case problem(String)
    }
    /// Reads a stretch of days from the calendar (wired by the services; empty without access).
    var fetchEvents: (Date, Date) -> [CalendarItem] = { _, _ in [] }
    /// Saves an event; asks for Calendar access only here, the first time (wired by the services).
    var createEvent: (CalendarQuickAdd.Parsed) async -> EventCreateResult = { _ in .failed("Calendar isn't available.") }

    enum EventCreateResult: Equatable {
        case created(id: String)
        /// Access is off (or refused just now): where to turn it on.
        case needsAccess
        case failed(String)
    }

    /// Extra height under Home's cards: the customise bar, or the status strip.
    var homeExtraHeight: CGFloat { homeCustomizing ? HomeCustomize.barHeight + HomeStrip.gap : homeStrip.extraHeight }

    // MARK: Layout and navigation

    var layout: TopBarLayout {
        didSet {
            defaults.set(layout.encoded(), forKey: "topBar.tabs")
            defaults.set(TopBarLayout.knownEncoded(), forKey: "topBar.tabs.known")
        }
    }
    /// Hover and drop-target state for rows, kept here because the toolchain builds without SwiftUI macros.
    var hovered: String?
    /// Glance Clipboard chips: All / Text / Links / Images. Stored here because @State is not
    /// available to this toolchain (see DictateHold).
    typealias ClipboardFilter = ZeusCore.ClipboardFilter
    var clipboardFilter: ClipboardFilter = .all
    var shelfTargeted = false
    var selectedTab: TopBarTab = .home
    /// Snapshots pin a style per model (the setting is shared by every model).
    private var snapshotHalo: HaloStyle?
    /// The notch halo, read from and written to the single `halo.style` setting that every picker uses.
    var haloStyle: HaloStyle {
        get { snapshotHalo ?? HaloStyle.resolve(SettingsStore.shared.string("halo.style")) }
        set { if TopBarStyle.isSnapshot { snapshotHalo = newValue } else { SettingsStore.shared.set("halo.style", newValue.rawValue) } }
    }
    /// Short cues on the closed notch (copy, caps lock, volume, battery, track change).
    var cuesEnabled: Bool {
        didSet { defaults.set(cuesEnabled, forKey: "topBar.cues") }
    }
    /// Music artwork and the play and pause control beside the closed notch while a track is shown.
    var liveMusicWings: Bool {
        didSet {
            defaults.set(liveMusicWings, forKey: "topBar.musicWings")
            if !liveMusicWings {
                applyMusicWingsHold(.wingsSwitchedOff)
            } else {
                syncMusicWingsHold()
            }
        }
    }
    var weatherCity: String {
        didSet { defaults.set(weatherCity, forKey: "topBar.weatherCity") }
    }
    var useCelsius: Bool {
        didSet { defaults.set(useCelsius, forKey: "topBar.celsius") }
    }

    // MARK: Live data

    /// Default output mute. The Music note and a muted selection use the grayed music icon while this is true.
    var outputMuted = false

    /// State machine controlling how long closed music wings stay up after a track pauses.
    private(set) var musicWingsHoldState: MusicWingsHold.State = .hidden
    @ObservationIgnored private var musicWingsHoldTask: Task<Void, Never>?

    var nowPlaying: NowPlaying? {
        didSet {
            syncMusicWingsHold()
            if !TopBarStyle.isSnapshot, oldValue != nowPlaying {
                LockScreenCoordinator.shared.refreshScene()
            }
            guard oldValue?.isPlaying != nowPlaying?.isPlaying else { return }
            AudioSpectrumService.shared.setMusicPlaying(nowPlaying?.isPlaying == true)
            onMusicPlaying(nowPlaying?.isPlaying == true)
        }
    }

    var showsMusicWings: Bool {
        guard liveMusicWings, let track = nowPlaying else { return false }
        let policy = PauseCollapse(label: SettingsStore.shared.string("lights.musicWingsHold"))
        if policy == .never || track.isPlaying {
            return MusicBarTransport.shows(liveWings: liveMusicWings, hasTrack: true)
        }
        return MusicWingsHold.showsWings(musicWingsHoldState)
    }

    func syncMusicWingsHold(now: Date = Date()) {
        let playback: MusicWingsHold.Playback
        if let track = nowPlaying {
            playback = track.isPlaying ? .playing : .paused
        } else {
            playback = .none
        }
        let wingsOnScreen = liveMusicWings && nowPlaying != nil
        applyMusicWingsHold(.playback(playback, wingsOnScreen: wingsOnScreen, now: now))
    }

    func musicWingsHoldPolicyChanged(now: Date = Date()) {
        let policy = PauseCollapse(label: SettingsStore.shared.string("lights.musicWingsHold"))
        applyMusicWingsHold(.policy(policy, now: now))
    }

    private func applyMusicWingsHold(_ event: MusicWingsHold.Event) {
        let policy = PauseCollapse(label: SettingsStore.shared.string("lights.musicWingsHold"))
        let (next, effects) = MusicWingsHold.reduce(musicWingsHoldState, event, policy: policy)
        musicWingsHoldState = next
        for effect in effects {
            switch effect {
            case .cancelWake:
                musicWingsHoldTask?.cancel()
                musicWingsHoldTask = nil
            case .wake(let target):
                musicWingsHoldTask?.cancel()
                let delay = max(0.05, target.timeIntervalSinceNow)
                musicWingsHoldTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled else { return }
                    self?.applyMusicWingsHold(.deadline(now: Date()))
                }
            }
        }
    }
    /// What the shown source says about shuffle and repeat. Kept apart from `nowPlaying` so a playback
    /// notification never wipes it; unknown when the source has not answered or has no such controls.
    var musicModes = MusicModes()
    /// Where a music command goes: the shown source, else the pinned player, else Music. The hub writes it, only when
    /// it differs, so the Open label redraws when the setting moves while nothing is shown.
    var commandTarget = NowPlayingSource.player(.music)
    /// The Music page is on screen. Set by the page; the hub tells whoever registered with `observeMusicPage`.
    var musicPageVisible = false {
        didSet { if musicPageVisible != oldValue { onMusicPageVisible(musicPageVisible) } }
    }
    /// The hub, so a caller outside the notch (voice, dictation) can ask what the sources are doing.
    @ObservationIgnored weak var nowPlayingHub: NowPlayingHub?
    var events: [CalendarItem] = []
    var reminders: [ReminderItem] = []
    var calendarAccess: Access = .unknown
    var weather: WeatherSnapshot?
    var weatherPlace = ""
    var weatherError: String?
    var battery: Battery?
    /// Connected Bluetooth earbuds and their battery levels for the top bar and Music page.
    var earbudsStatus: TopBarEarbudsStatus?
    /// Active macOS Focus mode shown in the notch when `lights.focus` is enabled.
    var systemFocusShown: SystemFocusShown = .none
    var clipboard = ClipboardHistory() { didSet { onClipboardHistoryChange() } }
    /// Every change to the history, however it was made.
    @ObservationIgnored var onClipboardHistoryChange: () -> Void = {}

    func updateEarbuds(_ facts: EarbudsCueFacts?, hideDetails: Bool = false) {
        let next = facts.flatMap { TopBarEarbudsStatus(facts: $0, hideDetails: hideDetails) }
        if earbudsStatus != next { earbudsStatus = next }
    }
    var shelf: [ShelfItem] = []
    /// Where Fling items are saved (`shelf.json`). Nil in tests and snapshots that do not persist.
    @ObservationIgnored var shelfPersistence: FlingShelfPersistence?
    /// Fling, once the app built it. The Shelf reads it for Nearby Macs and sends through it.
    var fling: (any FlingSending)?
    /// Every change (new timer, +5 min, pause, resume, stop, a focus round) keeps the timer's notification in step.
    var focus = FocusTimer() { didSet { timerRing.apply(focus) } }
    var note: String {
        didSet { defaults.set(note, forKey: "topBar.note") }
    }
    /// The note text Undo puts back. Updated when a note receipt is recorded.
    @ObservationIgnored private var noteBaseline = ""

    // Dictation
    var dictationPhase: DictationPhase = .idle
    var dictationLevel: Double = 0
    var dictationPartial = ""
    /// Settings' vocabulary editor text, saved explicitly so half-typed lines aren't lost.
    var vocabularyDraft = ""
    var dictationModeName = "Voice"
    var dictationModeSymbol = "waveform"
    var dictationHasSelection = false
    var dictationHistory: [DictationRecord] = [] {
        didSet { recordDictationReceipt(previous: oldValue) }
    }
    /// The first assignment is the history load. Receipts start with the next finished dictation.
    @ObservationIgnored private var dictationReceiptsLive = false
    var dictationModes: [DictationMode] = DictationMode.builtIns
    var selectedModeKey: String {
        didSet { defaults.set(selectedModeKey, forKey: "dictation.mode") }
    }

    // Teleprompter
    var script: String {
        didSet { defaults.set(script, forKey: "prompter.script") }
    }
    var roll: PrompterRoll {
        didSet {
            if roll.speed != oldValue.speed { defaults.set(roll.speed, forKey: "prompter.speed") }
            if roll.voiceFollow != oldValue.voiceFollow, !savingVoiceFallback { defaults.set(roll.voiceFollow, forKey: "prompter.voice") }
        }
    }
    private var savingVoiceFallback = false

    /// The mic can't be used for this run: follow turns off now, but your saved choice stays.
    func fallBackFromVoiceFollow() {
        savingVoiceFallback = true
        roll.voiceFollow = false
        savingVoiceFallback = false
    }

    /// A new run starts from the saved voice-follow choice (a fallback lasted one run only).
    func restoreSavedVoiceFollow() {
        roll.voiceFollow = defaults.object(forKey: "prompter.voice") as? Bool ?? true
    }
    var prompterTextSize: Double {
        didSet { defaults.set(prompterTextSize, forKey: "prompter.size") }
    }
    var prompterHovered = false
    var prompterLevel: Double = 0
    var prompterContentHeight: Double = 0
    var prompterCueOffsets: [Int: CGFloat] = [:]
    var prompterNotice: String?
    /// Where the line being read sits, measured from the top of the page (closest to the camera).
    static let prompterReadingLine: Double = 34
    var prompterActive: Bool { roll.phase != .idle }

    /// Display stays awake while on. Not saved across launches on purpose.
    var keepAwake = false {
        didSet { if keepAwake != oldValue { onKeepAwake(keepAwake) } }
    }

    // Private action receipts. The hub decision row keeps bare U while it is showing.
    private(set) var actionReceipts = PrivateActionLedger()
    var decisionRowOwnsUndo = false
    /// The clipboard observer skips one change that Undo itself wrote back.
    var suppressClipboardReceipt = false
    @ObservationIgnored private var receiptTask: Task<Void, Never>?

    // Cues
    private(set) var cue: NotchCue?
    private(set) var cueStartedAt = Date.distantPast
    private var cueTask: Task<Void, Never>?

    // Actions the views call; wired by the services so views stay free of system calls.
    var musicCommand: (MusicCommand) -> Void = { _ in }
    /// Pauses the shown source if it plays and returns it; dictation resumes that same source afterwards.
    var pauseForDictation: () -> NowPlayingSource? = { nil }
    var resumeAfterDictation: (NowPlayingSource) -> Void = { _ in }
    var onMusicPageVisible: (Bool) -> Void = { _ in }
    var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    var copyText: (String) -> Void = { text in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    var requestCalendarAccess: () -> Void = {}
    var refreshWeather: () -> Void = {}
    var transcribeFile: (URL) -> Void = { _ in }
    var insertText: (String) -> Void = { _ in }
    var chooseFileToTranscribe: () -> Void = {}
    var startPrompter: () -> Void = {}
    var stopPrompter: () -> Void = {}
    var editScript: () -> Void = {}
    var setPrompterVoice: (Bool) -> Void = { _ in }
    var onKeepAwake: (Bool) -> Void = { _ in }
    /// A track started or stopped playing (the music display hold listens).
    var onMusicPlaying: (Bool) -> Void = { _ in }
    /// Selects a tab and opens the panel on it (the wings' Stop uses this for Scribe's confirmation).
    var onOpenTab: (TopBarTab) -> Void = { _ in }
    /// Speaks the daily brief in ZEUS's voice.
    var speakBrief: (String) -> Void = { _ in }
    /// The Music page speaks the track that is on, or that nothing is playing.
    var speakNowPlaying: (_ title: String, _ artist: String, _ playing: Bool) -> Void = { _, _, _ in }
    var speakNothingPlaying: () -> Void = {}
    /// The Weather page speaks the forecast that is already loaded.
    var speakWeather: (_ degrees: Int, _ phrase: String, _ place: String) -> Void = { _, _, _ in }
    var speakWeatherNotReady: () -> Void = {}
    /// The Home battery card speaks the charge that is already shown.
    var speakBattery: (_ level: Int, _ charging: Bool, _ pluggedIn: Bool) -> Void = { _, _, _ in }
    var speakNoBattery: () -> Void = {}
    /// Joining a meeting speaks the title and opens the link.
    var speakMeeting: (_ title: String, _ place: String) -> Void = { _, _ in }
    var speakNoMeeting: () -> Void = {}
    /// The Home calendar card speaks the next event.
    var speakNextEvent: (_ title: String, _ when: String, _ allDay: Bool) -> Void = { _, _, _ in }
    var speakNoNextEvent: () -> Void = {}
    /// The Home clock speaks the wall time that is already shown.
    var speakClock: (_ time: String, _ period: String) -> Void = { _, _ in }
    /// The Home world clock speaks the cities that are already shown.
    var speakWorldClock: ([CityTimeReading]) -> Void = { _ in }
    /// The Home countdown speaks the count that is already shown.
    var speakCountdown: (_ title: String, _ days: Int) -> Void = { _, _ in }
    var speakNoCountdown: () -> Void = {}
    /// The month card speaks the calendar date that is already shown.
    var speakDate: (_ weekday: String, _ date: String) -> Void = { _, _ in }
    /// The Home note speaks the words that are already pinned.
    var speakNote: (String) -> Void = { _ in }
    var speakNoNote: () -> Void = {}
    var speakSecretNote: () -> Void = {}
    /// The Home agents card speaks who is running.
    var speakAgents: () -> Void = {}
    /// The focus card speaks the time still left.
    var speakTimeLeft: () -> Void = {}
    /// The Reminders page speaks the next reminder.
    var speakNextReminder: (_ title: String, _ when: String) -> Void = { _, _ in }
    var speakNoNextReminder: () -> Void = {}
    var speakNextReminderAccess: () -> Void = {}
    /// The Alerts page speaks how many notifications are waiting.
    var speakAlerts: () -> Void = {}
    /// The To-do page speaks how many are still open.
    var speakTodoCount: () -> Void = {}
    /// The agenda list speaks what is still coming up.
    var speakAgenda: () -> Void = {}
    /// The shelf page speaks the files that are already sitting there.
    var speakShelf: () -> Void = {}
    /// The weather page speaks whether rain is coming.
    var speakRain: () -> Void = {}
    /// The week grid speaks the week number and how many events it holds.
    var speakWeek: () -> Void = {}
    /// The clipboard page speaks how many clips are kept, never the words on them.
    var speakClipboard: () -> Void = {}
    /// The Focus page speaks how many rounds finished today.
    var speakRounds: () -> Void = {}
    /// The dictation page speaks how many words were dictated today, never the words.
    var speakWords: () -> Void = {}
    /// The dictation page speaks whether dictation is on. The words being heard stay off.
    var speakDictation: () -> Void = {}
    /// The Polyglot page speaks whether live translation is on. Captions stay off.
    var speakPolyglot: () -> Void = {}
    /// The Scribe and Recordly pages speak whether a recording is running.
    var speakRecording: () -> Void = {}
    /// The Appearance page speaks whether the Mac is using Dark Mode.
    var speakDarkMode: () -> Void = {}
    /// The Tiling page speaks the same word it shows.
    var speakTiling: () -> Void = {}
    /// The Recordly page speaks how many displays are attached.
    var speakScreens: () -> Void = {}
    /// The Music page speaks whether the sound output is earbuds.
    var speakEarbuds: () -> Void = {}
    /// The Music page speaks the output the menu marks.
    var speakOutput: () -> Void = {}
    /// The teleprompter speaks the counts, or the status word while it rolls. The script text stays off.
    var speakScript: () -> Void = {}

    /// The next meeting that still has time and a join link.
    func nextMeeting(now: Date = Date()) -> CalendarItem? {
        events.filter { $0.meetingURL != nil && $0.end > now }.min { $0.start < $1.start }
    }

    /// The next event that has not ended. A timed event comes before an all-day one.
    func nextEvent(now: Date = Date()) -> CalendarItem? {
        let open = events.filter { $0.end > now }.sorted { $0.start < $1.start }
        return open.first { !$0.isAllDay } ?? open.first
    }

    /// Opens the meeting link and says which one it is.
    func join(_ event: CalendarItem, announce: Bool = true) {
        guard let url = event.meetingURL else {
            if announce { speakNoMeeting() }
            return
        }
        openURL(url)
        if announce { speakMeeting(event.title, MeetingAsk.place(of: url)) }
    }
    /// A focus session speaks and draws. A plain countdown stays on the timer path.
    var speakFocus: (FocusSpeech) -> Void = { _ in }

    enum FocusSpeech: Equatable {
        case length(seconds: Int, breakTime: Bool)
        case paused
        case stopped(breakTime: Bool)
        case notRunning
        case focusDone
        case breakOver
    }

    /// Starts a focus round. A plain countdown is cleared first so this round can take a break.
    @discardableResult
    func beginFocus(seconds: Int? = nil) -> FocusSpeech {
        if focus.isPlainTimer { focus.stop() }
        if let seconds {
            focus.focusLength = Double(min(max(seconds, 1), FocusTimer.longestMinutes * 60))
        }
        focus.start()
        return .length(seconds: Int(focus.focusLength.rounded()), breakTime: false)
    }

    /// Pauses the focus or the break. A plain countdown is left alone.
    @discardableResult
    func pauseFocusSession() -> FocusSpeech {
        guard !focus.isPlainTimer else { return .notRunning }
        if focus.isRunning { focus.pause() }
        return focus.isPaused ? .paused : .notRunning
    }

    /// Continues a paused focus or break.
    @discardableResult
    func resumeFocusSession() -> FocusSpeech {
        guard focus.isPaused, !focus.isPlainTimer else { return .notRunning }
        focus.resume()
        let seconds = max(0, Int(focus.remaining().rounded()))
        return .length(seconds: seconds, breakTime: focus.phase == .rest)
    }

    /// Stops a focus or a break. A plain countdown is left alone.
    @discardableResult
    func endFocusSession() -> FocusSpeech {
        guard focus.phase != .idle, !focus.isPlainTimer else { return .notRunning }
        let breakTime = focus.phase == .rest
        focus.stop()
        return .stopped(breakTime: breakTime)
    }
    var openSettings: () -> Void = {}
    /// Opens Settings > Permissions, the only in-app place a permission is asked for.
    var openPermissions: () -> Void = {}
    /// The app routes important cues to macOS only while the notch is closed.
    var onSystemNotification: (NotchCue) -> Void = { _ in }
    /// The notch's dictation button: click to start, click again to stop and type it where you were.
    var toggleDictation: () -> Void = {}

    enum MusicCommand { case playPause, next, previous, open, toggleShuffle, cycleRepeat }

    /// Jumps the current track to this many seconds (the progress line's drag).
    var seek: (Double) -> Void = { _ in }
    /// Pops up the list of audio outputs under the pointer.
    var chooseOutputDevice: () -> Void = {}
    /// A menu from the notch (the ... button) is open: the notch stays up while it is.
    var menuOpen = false

    /// The controller that keeps the timer's notification in step with `focus`; tests inject one with a fake notifier.
    @ObservationIgnored let timerRing: TimerRingController

    init(defaults: UserDefaults = .standard, timerRing: TimerRingController = TimerRing.shared) {
        self.timerRing = timerRing
        self.defaults = defaults
        let knownBefore = defaults.string(forKey: "topBar.tabs.known")
        let saved = TopBarLayout.decode(defaults.string(forKey: "topBar.tabs"), known: knownBefore)
        // Once: put the nine-tab row (Glance's seven, Teleprompter, Insomnia) first in a saved layout.
        // Teleprompter and Insomnia come on; other tabs turned off stay off.
        let reorder = !defaults.bool(forKey: "topBar.row9.v1")
        if reorder, !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA {
            defaults.set(true, forKey: "topBar.row9.v1")
            defaults.set(true, forKey: "topBar.glanceOrder.v1")
        }
        // Once more: Polyglot joins the row after Insomnia (ten tabs).
        let addPolyglot = !defaults.bool(forKey: "topBar.row10.v1")
        if addPolyglot, !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA { defaults.set(true, forKey: "topBar.row10.v1") }
        var upgraded = reorder ? saved.upgradedToNineTabRow() : saved
        if addPolyglot { upgraded = upgraded.upgradedToTenTabRow() }
        let addRecordly = !defaults.bool(forKey: "topBar.row11.v1")
        if addRecordly, !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA { defaults.set(true, forKey: "topBar.row11.v1") }
        if addRecordly { upgraded = upgraded.upgradedToRecordlyRow() }
        let addScribe = !defaults.bool(forKey: "topBar.row12.v1")
        if addScribe, !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA { defaults.set(true, forKey: "topBar.row12.v1") }
        if addScribe { upgraded = upgraded.upgradedToScribeRow() }
        // v2: v1 set its flag without saving the moved row, so Agents fell back past the visible end on relaunch.
        let addAgents = !defaults.bool(forKey: "topBar.row13.v2")
        if addAgents, !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA { defaults.set(true, forKey: "topBar.row13.v2") }
        if addAgents { upgraded = upgraded.upgradedToAgentsRow() }
        // Tiling joins the row right after Home. The flag is saved together with the row below.
        let addTiling = !defaults.bool(forKey: "topBar.row14.v1")
        if addTiling, !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA { defaults.set(true, forKey: "topBar.row14.v1") }
        if addTiling { upgraded = upgraded.upgradedToTilingRow() }
        // To-do joins the daily logos (Today/Calendar/Weather) in the one top-bar capsule — no row duplicate.
        let dailyTodo = !defaults.bool(forKey: "topBar.row15.dailyTodo.v1")
        if dailyTodo, !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA { defaults.set(true, forKey: "topBar.row15.dailyTodo.v1") }
        if dailyTodo { upgraded = upgraded.upgradedToDailyTodoRow() }
        // Music joins the primary row as the second option right after Home.
        let musicSecond = !defaults.bool(forKey: "topBar.row16.musicSecond.v1")
        if musicSecond, !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA { defaults.set(true, forKey: "topBar.row16.musicSecond.v1") }
        if musicSecond { upgraded = upgraded.upgradedToMusicSecondRow() }
        // Repair, once per version: an earlier launch saved the flags above without the upgraded row, so on
        // this launch none of them is true and the row would stay old. Only a row that was saved is repaired.
        let needsRepair = defaults.integer(forKey: "topBar.layoutRepair") < TopBarLayoutRepair.version
        var repairedRow = false
        if needsRepair, defaults.string(forKey: "topBar.tabs") != nil {
            let fixed = TopBarLayoutRepair.repaired(upgraded, savedKnown: knownBefore)
            repairedRow = fixed != upgraded
            upgraded = fixed
        }
        layout = upgraded
        // Property observers don't run inside init, so save the upgraded row here. Otherwise the
        // one-time flags above stop the upgrade from running again while the old row stays saved.
        if !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA {
            if reorder || addPolyglot || addRecordly || addScribe || addAgents || addTiling || dailyTodo || musicSecond || repairedRow {
                defaults.set(upgraded.encoded(), forKey: "topBar.tabs")
                defaults.set(TopBarLayout.knownEncoded(), forKey: "topBar.tabs.known")
            }
            if needsRepair { defaults.set(TopBarLayoutRepair.version, forKey: "topBar.layoutRepair") }
        }
        cuesEnabled = defaults.object(forKey: "topBar.cues") as? Bool ?? true
        liveMusicWings = defaults.object(forKey: "topBar.musicWings") as? Bool ?? true
        weatherCity = defaults.string(forKey: "topBar.weatherCity") ?? ""
        useCelsius = defaults.object(forKey: "topBar.celsius") as? Bool ?? (Locale.current.measurementSystem != .us)
        let savedNote = defaults.string(forKey: "topBar.note") ?? ""
        note = savedNote
        noteBaseline = savedNote
        selectedModeKey = defaults.string(forKey: "dictation.mode") ?? "voice"
        script = defaults.string(forKey: "prompter.script") ?? Self.sampleScript
        roll = PrompterRoll(speed: defaults.object(forKey: "prompter.speed") as? Double ?? 32,
                            voiceFollow: defaults.object(forKey: "prompter.voice") as? Bool ?? true)
        prompterTextSize = defaults.object(forKey: "prompter.size") as? Double ?? 22
    }

    static let sampleScript = """
    # Opening
    Hi, I'm Tony. Thanks for taking the time today.
    I'll keep this short and show you what Zeus does.

    # Demo
    Watch the notch. It follows my voice, so when I stop talking, the words wait for me.

    # Close
    That's it. Questions?
    """

    func pasteScript() {
        if let text = NSPasteboard.general.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            script = text
        }
    }

    /// Jumps to the next cue below the reading line, or back to the first one at the end.
    func jumpToNextCue() {
        let positions = prompterCueOffsets.values.map(Double.init).sorted()
        guard let first = positions.first else { return }
        let next = positions.first { $0 > roll.offset + 4 } ?? first
        roll.jump(to: next)
    }

    // MARK: Derived

    var isDictating: Bool {
        switch dictationPhase {
        case .listening, .transcribing, .rewriting: true
        default: false
        }
    }

    /// Something worth showing beside the closed notch.
    var hasLiveActivity: Bool {
        isDictating || RecordlyController.shared.isRecording || cue != nil || (focus.phase != .idle && SettingsStore.shared.bool("lights.timer")) || showsMusicWings
    }

    var nextEvent: CalendarItem? {
        let now = Date()
        return events.first { !$0.isAllDay && $0.end > now }
    }

    var openReminders: [ReminderItem] { reminders.filter { !$0.done } }

    func temperature(_ celsius: Double) -> String {
        let value = useCelsius ? celsius : celsius * 9 / 5 + 32
        return "\(Int(value.rounded()))°"
    }

    // MARK: Cues

    /// Whether `show(_:)` will place `newCue` on the closed notch right now.
    func canShowOnNotch(_ newCue: NotchCue) -> Bool {
        let lightEnabled = Self.lightOption(for: newCue).map { SettingsStore.shared.bool($0) } ?? true
        guard lightEnabled else { return false }
        return cuesEnabled || Self.isEssentialCue(newCue)
    }

    private static func isEssentialCue(_ newCue: NotchCue) -> Bool {
        switch newCue {
        case .dictation, .focusFinished, .usageAlert, .hint, .keepAwake: true
        case .volume, .brightness, .keyboardBacklight: true
        default: false
        }
    }

    func show(_ newCue: NotchCue) {
        FlightRecorder.shared.record("cue", Self.cueName(newCue))
        let essential = Self.isEssentialCue(newCue)
        let lightEnabled = Self.lightOption(for: newCue).map { SettingsStore.shared.bool($0) } ?? true
        guard lightEnabled else { return }
        // The macOS banner is a second presentation for an enabled cue, not a way to bypass
        // the cue's individual setting. Keep it independent of the notch-only `cuesEnabled` switch.
        if Self.systemNotificationAllowed(for: newCue, lightEnabled: lightEnabled) {
            onSystemNotification(newCue)
        }
        guard cuesEnabled || essential else { return }
        if case .focusFinished = newCue { ZeusSound.play(.timer) }
        cue = newCue
        cueStartedAt = Date()
        cueTask?.cancel()
        cueTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(newCue.duration))
            guard !Task.isCancelled else { return }
            self?.cue = nil
            self?.volumeSteady = nil
        }
    }

    /// The case name only (a copied text or track title stays out of the flight recorder).
    static func cueName(_ cue: NotchCue) -> String {
        String(String(describing: cue).prefix { $0 != "(" })
    }

    static func systemNotificationAllowed(for cue: NotchCue, lightEnabled: Bool) -> Bool {
        lightEnabled && SystemNotificationPayload.forCue(cue) != nil
    }

    /// Settings > Appearance > Everyday lights switch for each cue.
    static func lightOption(for cue: NotchCue) -> String? {
        switch cue {
        case .copied: "lights.copy"
        case .capsLock: "lights.capsLock"
        case .volume: SystemHUDSettings.settingID(for: .volume)
        case .charging, .lowBattery: "lights.battery"
        case .shelfAdded: "lights.shelf"
        case .flingArrived: "lights.fling"
        case .brightness: SystemHUDSettings.settingID(for: .brightness)
        case .keyboardBacklight: SystemHUDSettings.settingID(for: .keyboardBacklight)
        case .shortcut: "lights.shortcutPeeks"
        case .rain: "lights.rain"
        case .screenshot: "lights.screenshot"
        case .earbuds: "lights.earbuds"
        default: nil
        }
    }

    /// Glance-style HUD: wings cue plus outline level glow; holds 1.2 s after the last change.
    /// H2/H3: continues the same light (springs from where the arm already was, not from zero)
    /// and adds a limit echo when the same direction hits 0 or 1 again.
    func presentSystemHUD(_ kind: SystemHUDKind, value: Double, muted: Bool, ignoreSettings: Bool = false) {
        // Volume never opens a notch HUD, including the debug path. Brightness and keyboard still do.
        guard SystemHUDSettings.showsNotchHUD(kind, enabled: { SettingsStore.shared.bool($0) }, forced: ignoreSettings) else { return }
        let cue: NotchCue = switch kind {
        case .volume: .volume(value, muted: muted)
        case .brightness: .brightness(value)
        case .keyboardBacklight: .keyboardBacklight(value)
        }
        let previous = currentHUDLevel(for: kind)
        let atLowerBound = previous.seen && previous.value <= 0.001 && value <= previous.value
        let atUpperBound = previous.seen && previous.value >= 0.999 && value >= previous.value
        let light = NotchLightKind.hudLevel(
            kind, value: value, previousLevel: previous.seen ? previous.value : value,
            muted: muted, limitEcho: atLowerBound || atUpperBound)
        let continuing = WingMotion.continues(self.cue, cue)
        if !continuing { systemHUDOpenCount += 1 }
        let apply = {
            self.show(cue)
            self.flash(light, ignoreSettings: ignoreSettings)
        }
        // The first appearance grows the wings. A later level of the same HUD only moves the mark.
        if continuing {
            apply()
        } else {
            withAnimation(Motion.reducible(Motion.cueGrow)) { apply() }
        }
        ScreenEdgeGlowController.shared.present(kind: kind, value: value, muted: muted, ignoreSettings: ignoreSettings)
    }

    /// `zeus debug animate`: always draws notch lights and edge glow for QA screencapture.
    func presentSystemHUDForDebug(_ kind: SystemHUDKind, value: Double, muted: Bool) {
        presentSystemHUD(kind, value: value, muted: muted, ignoreSettings: true)
    }

    func flashForDebug(_ kind: NotchLightKind) {
        flash(kind, ignoreSettings: true)
    }

    /// The level of the currently-active `.hudLevel` light for `kind`, if any (used to spring
    /// from that level instead of zero on the next change, H2).
    private func currentHUDLevel(for kind: SystemHUDKind) -> (value: Double, seen: Bool) {
        for light in lights {
            if case .hudLevel(let k, let v, _, _, _) = light.kind, k == kind { return (v, true) }
        }
        return (0, false)
    }

    /// For snapshots: a cue frozen in place.
    func setCueForSnapshot(_ newCue: NotchCue?) {
        cue = newCue
        cueStartedAt = Date().addingTimeInterval(-0.6)
    }

    // MARK: Lights (closed notch outline and arms)

    struct ActiveLight: Identifiable, Equatable {
        let id: UUID
        let kind: NotchLightKind
        let startedAt: Date
        let duration: TimeInterval

        init(id: UUID = UUID(), kind: NotchLightKind, startedAt: Date, duration: TimeInterval? = nil) {
            self.id = id
            self.kind = kind
            self.startedAt = startedAt
            self.duration = duration ?? kind.duration
        }
    }
    private(set) var lights: [ActiveLight] = []
    /// Volume up or down leaves this mark on the black bar. It stays after the HUD cue fades.
    private(set) var volumeSteady: VolumeSteadyLight?
    /// Times a system HUD opened from nothing, or from a different cue. Repeating the same
    /// volume, brightness or keyboard HUD does not count, and does not restart the wing spring.
    private(set) var systemHUDOpenCount = 0
    /// Files are being dragged somewhere on screen: crests climb the arms.
    var isDraggingFiles = false
    /// The mic is listening for a spoken approval answer.
    var micListening = false
    var micLevel: Double = 0
    /// The talk key is held. Copied from the flag the hotkey already publishes. The indicator only reads it.
    var talkHeld = false
    /// Recent dictation levels, newest last, for the live waveform.
    private(set) var dictationLevels: [Double] = Array(repeating: 0, count: 28)

    func pushDictationLevel(_ level: Double) {
        dictationLevel = level
        dictationLevels.removeFirst()
        dictationLevels.append(level)
    }

    /// Plays a light effect if its Settings switch is on. H2: a `.hudLevel` for a kind that's
    /// already lit updates that same light in place (same id, fresh deadline) instead of
    /// appending a second one, so repeated key presses continue one light, not several stacked.
    func flash(_ kind: NotchLightKind, ignoreSettings: Bool = false) {
        if !ignoreSettings, let option = Self.lightOption(for: kind), !SettingsStore.shared.bool(option) { return }
        // The screen-edge wave is a separate click-through overlay, not an outline light.
        if case .edgeWave(let tint) = kind {
            EdgeWaveController.shared.play(tint: tint, ignoreSettings: ignoreSettings)
            return
        }
        // Caps Lock, Shift held alone, and the command peeks travel the screen edge as well as the notch.
        if let tint = ScreenEdgeKeyLight.tint(for: kind) {
            EdgeWaveController.shared.play(tint: tint, ignoreSettings: ignoreSettings)
        }
        let duration = kind.duration(speedPercent: SettingsStore.shared.double("halo.speed"))
        if case .hudLevel(let newSystemKind, _, _, _, _) = kind,
           let index = lights.firstIndex(where: { if case .hudLevel(let k, _, _, _, _) = $0.kind { k == newSystemKind } else { false } }) {
            let id = lights[index].id
            lights[index] = ActiveLight(id: id, kind: kind, startedAt: Date(), duration: duration)
            scheduleRemoval(id: id, after: duration)
            return
        }
        let light = ActiveLight(kind: kind, startedAt: Date(), duration: duration)
        lights.append(light)
        scheduleRemoval(id: light.id, after: duration)
    }

    /// One removal per light: a refreshed light cancels the earlier timer, so the first deadline
    /// can't remove a light that was just extended.
    private var lightRemovals: [UUID: Task<Void, Never>] = [:]

    private func scheduleRemoval(id: UUID, after duration: TimeInterval) {
        lightRemovals[id]?.cancel()
        lightRemovals[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration + 0.05))
            guard !Task.isCancelled, let self else { return }
            self.lights.removeAll { $0.id == id }
            self.lightRemovals[id] = nil
        }
    }

    /// `zeus debug hud-state`: the current lights and cue as JSON, for QA when the notch is
    /// hidden from screen capture. `{"lights":[],"cue":null}` at idle.
    func hudStateJSON() -> String {
        struct LightInfo: Encodable { let kind: String; let age: Double }
        struct State: Encodable { let lights: [LightInfo]; let cue: String? }
        let now = Date()
        let infos = lights.map { LightInfo(kind: String(describing: $0.kind), age: now.timeIntervalSince($0.startedAt)) }
        let state = State(lights: infos, cue: cue.map { String(describing: $0) })
        guard let data = try? JSONEncoder().encode(state), let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    static func lightOption(for kind: NotchLightKind) -> String? {
        switch kind {
        case .copySweep: "lights.copy"
        case .capsLock, .shiftCrest: "lights.capsLock"
        case .battery: "lights.battery"
        case .landed(let airDrop): airDrop ? "lights.airDrop" : "lights.shelf"
        case .flingLanded: "lights.fling"
        case .reminderPinned: "lights.reminderGlow"
        case .eventRibbon: "lights.eventGlow"
        case .shortcut: "lights.shortcutPeeks"
        case .entrance, .faceScan, .faceConfirmed: nil
        case .edgeWave: "halo.edgeWave"
        case .hudLevel(let kind, _, _, _, _): SystemHUDSettings.settingID(for: kind)
        }
    }

    func setLightsForSnapshot(_ kinds: [(NotchLightKind, Double)]) {
        // A very long nominal duration pins the progress however long the render takes.
        lights = kinds.map { ActiveLight(kind: $0.0, startedAt: Date().addingTimeInterval(-1e6 * $0.1), duration: 1e6) }
    }

    // MARK: Private action receipts

    /// Records a finished Zeus action. The withheld strings are checked against the receipt and are not stored on it.
    func recordPrivateAction(kind: PrivateActionKind, withheld: [String], restore: String, token: String) {
        guard actionReceipts.record(kind: kind, withheld: withheld, restore: restore, token: token) != nil else { return }
        FlightRecorder.shared.record("receipt", kind.rawValue)
        armReceiptHold()
    }

    /// Return in the Home note field. A keystroke is not an action, and an unchanged note is not one either.
    func commitPrivateNote() {
        let written = note
        let previous = noteBaseline
        guard written != previous else { return }
        recordPrivateAction(kind: .note, withheld: [written, previous], restore: previous, token: "note")
        noteBaseline = written
    }

    func performPrivateUndo() {
        guard let outcome = actionReceipts.undo() else { return }
        receiptTask?.cancel()
        switch outcome.effect.kind {
        case .note:
            note = outcome.restore
            noteBaseline = outcome.restore
        case .file:
            for part in outcome.effect.token.split(separator: ",") {
                if let id = UUID(uuidString: String(part)) { removeFromShelf(id) }
            }
        case .clipboard:
            suppressClipboardReceipt = true
            if let id = UUID(uuidString: outcome.effect.token) { clipboard.remove(id) }
            let board = NSPasteboard.general
            board.clearContents()
            if !outcome.restore.isEmpty { board.setString(outcome.restore, forType: .string) }
        case .dictation:
            dictationHistory.removeAll { $0.id == outcome.effect.token }
        }
    }

    private func armReceiptHold() {
        receiptTask?.cancel()
        let id = actionReceipts.current?.id
        receiptTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(PrivateActionLedger.hold))
            guard !Task.isCancelled, let self, self.actionReceipts.current?.id == id else { return }
            self.actionReceipts.dismiss()
        }
    }

    private func recordDictationReceipt(previous: [DictationRecord]) {
        let live = dictationReceiptsLive
        dictationReceiptsLive = true
        guard live else { return }
        guard dictationHistory.count == previous.count + 1, let newest = dictationHistory.first,
              !previous.contains(where: { $0.id == newest.id }) else { return }
        recordPrivateAction(kind: .dictation, withheld: [newest.result, newest.rawResult], restore: "", token: newest.id)
    }

    // MARK: Shelf

    func addToShelf(_ urls: [URL], isAirDrop: Bool = false) {
        addToShelf(urls, origin: isAirDrop ? .airDrop : .local, stack: nil)
    }

    /// Puts files on the Shelf. Fling arrivals are verified by construction: they get here only after their hash matched.
    func addToShelf(_ urls: [URL], origin: ShelfOrigin, stack: UUID? = nil) {
        let fresh = urls.filter { url in !shelf.contains { $0.url == url } }
        guard !fresh.isEmpty else { return }
        let isFling: Bool = { if case .fling = origin { return true } else { return false } }()
        let added = fresh.map { ShelfItem(url: $0, origin: origin, stackID: stack, verified: isFling) }
        shelf.insert(contentsOf: added, at: 0)
        let names = fresh.map(\.lastPathComponent)
        recordPrivateAction(kind: .file, withheld: fresh.map(\.path) + names,
                            restore: "", token: added.map(\.id.uuidString).joined(separator: ","))
        switch origin {
        case .fling(let peer):
            persistShelf()
            show(.flingArrived(count: fresh.count, from: peer))
            flash(.flingLanded)
        case .airDrop, .local:
            show(.shelfAdded(fresh.count))
            flash(.landed(airDrop: origin == .airDrop))
        }
    }

    func removeFromShelf(_ id: UUID) {
        var wasFling = false
        if let item = shelf.first(where: { $0.id == id }), case .fling = item.origin { wasFling = true }
        shelf.removeAll { $0.id == id }
        if wasFling { persistShelf() }
    }

    /// Saves the Fling items. A `shelf.json` this build cannot read is left alone.
    func persistShelf() {
        guard let shelfPersistence else { return }
        let records = shelf.compactMap { item -> FlingShelfRecord? in
            guard case .fling = item.origin else { return nil }
            return FlingShelfRecord(path: item.url.path, origin: item.origin, stackID: item.stackID, verified: item.verified, addedAt: item.addedAt, link: nil)
        }
        _ = shelfPersistence.save(records)
    }

    /// Puts the saved Fling items back on the Shelf, newest first, skipping files that are gone.
    func loadPersistedShelf() {
        guard let shelfPersistence else { return }
        let loaded = shelfPersistence.load()
        let present = loaded.records.filter { FileManager.default.fileExists(atPath: $0.path) }
        let items = present.sorted { $0.addedAt > $1.addedAt }.compactMap { record -> ShelfItem? in
            let url = URL(fileURLWithPath: record.path)
            guard !shelf.contains(where: { $0.url == url }) else { return nil }
            return ShelfItem(url: url, origin: record.origin, stackID: record.stackID, verified: record.verified, addedAt: record.addedAt)
        }
        shelf.append(contentsOf: items)
        if present.count != loaded.records.count { persistShelf() }
    }

    // MARK: Home customise

    func beginHomeCustomize() {
        guard selectedTab == .home else { return }
        homeCustomizing = true
        homePickerSlot = 1
    }

    func endHomeCustomize() {
        homeCustomizing = false
        homePickerSlot = nil
    }

    func setHomeWidget(slot: Int, to kind: HomeWidgetKind) {
        SettingsStore.shared.set(HomeSlots.settingID(slot: slot), kind.title)
    }

    func setHomeVariant(_ kind: HomeWidgetKind, to variant: HomeVariant) {
        SettingsStore.shared.set(kind.variantSettingID, variant.title)
    }

    func setHomeBackdrop(_ backdrop: HomeBackdrop) {
        SettingsStore.shared.set(HomeBackdrop.settingID, backdrop.title)
    }

    // MARK: Tab editor

    /// Starts from the row as it shows (a saved layout may list more tabs than fit).
    func beginTabEditing() {
        layout = layout.trimmedToRow()
        tabEditorNote = nil
        tabEditing = true
    }

    func endTabEditing() {
        tabEditing = false
        draggedTab = nil
        tabEditorNote = nil
    }

    func addTab(_ tab: TopBarTab) {
        guard !layout.contains(tab) else { return }
        if layout.isFull() {
            tabEditorNote = "The row holds \(GlanceTopBar.maxTabs) tabs. Remove one to add \(tab.title)."
            return
        }
        tabEditorNote = nil
        var next = layout
        next.append(tab)
        layout = next
    }

    func removeTab(_ tab: TopBarTab) {
        guard tab != .home, layout.contains(tab) else { return }
        tabEditorNote = nil
        var next = layout
        next.remove(tab)
        layout = next
        if selectedTab == tab { selectedTab = .home }
    }

    func moveTab(_ tab: TopBarTab, onto target: TopBarTab) {
        var next = layout
        next.reorder(tab, onto: target)
        if next != layout { layout = next }
    }

    // MARK: Calendar page

    func showMonth(offset: Int) {
        let calendar = ZeusDates.calendar()
        guard let month = calendar.date(byAdding: .month, value: offset, to: calendarMonth) else { return }
        calendarMonth = month
        calendarDetailID = nil
        refreshCalendarMonth()
    }

    func goToToday() {
        calendarMonth = Date()
        calendarDay = Date()
        calendarDetailID = nil
        refreshCalendarMonth()
    }

    func pickDay(_ day: Date) {
        calendarDay = day
        calendarDetailID = nil
    }

    /// The first and last day the month grid shows (whole weeks), and the events in them.
    func refreshCalendarMonth() {
        let range = CalendarGrid.visibleRange(month: calendarMonth, calendar: ZeusDates.calendar())
        calendarEvents = fetchEvents(range.lowerBound, range.upperBound)
    }

    func events(on day: Date) -> [CalendarItem] {
        let calendar = ZeusDates.calendar()
        return calendarEvents.filter { calendar.isDate($0.start, inSameDayAs: day) || ($0.start < day && $0.end > day && calendar.startOfDay(for: day) < $0.end) }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) }
    }

    /// The quick-add field and the voice rule: read the words, save the event, light the ribbon.
    /// Returns what went wrong, if anything. Calendar access is asked for here and nowhere earlier.
    @discardableResult
    func addEvent(from text: String, now: Date = Date()) async -> String? {
        guard let parsed = CalendarQuickAdd.parse(text, now: now) else {
            quickAddNote = "Say what and when, like \"Lunch with Ana tomorrow at 1 pm\"."
            return quickAddNote
        }
        switch await createEvent(parsed) {
        case .created:
            eventCreated(parsed)
            return nil
        case .needsAccess:
            quickAddNote = "Calendar access is off. Turn it on in System Settings, Privacy & Security, Calendars."
            show(.permission("Zeus needs Calendar access to add events.", pane: "Privacy_Calendars"))
            return "I need Calendar access to add that."
        case .failed(let reason):
            quickAddNote = reason
            return reason
        }
    }

    /// An event Zeus made: the cyan ribbon (when `lights.eventGlow` is on), a note, and the page refreshes.
    func eventCreated(_ parsed: CalendarQuickAdd.Parsed) {
        flash(.eventRibbon)
        quickAddText = ""
        quickAddNote = "Added \(parsed.title), \(parsed.start.formatted(ZeusDates.style.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))."
        calendarDay = parsed.start
        calendarMonth = parsed.start
        refreshCalendarMonth()
    }
}

import AppKit
import ZeusCore

@MainActor
extension VoiceTurnController {
    /// The clipboard, or a spoken "how many clipboard text items", says the text count and the file count.
    func sayClipText() {
        presentClipText(speak: true)
    }

    func answerClipText(speak: Bool) -> TurnResult {
        presentClipText(speak: speak)
        return TurnResult(spoken: clipTextLine())
    }

    private func presentClipText(speak: Bool) {
        let parts = clipTextParts()
        let line = ClipTextAsk.line(text: parts.text, files: parts.files)
        let plan = ClipTextDraw.plan(text: parts.text, files: parts.files)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The clips already kept. Counts match the Text and Files chips. Words, paths, and apps stay unspoken.
    private func clipTextParts() -> (text: String, files: String) {
        guard let entries = notch.topBar?.clipboard.entries else { return ("Missing", "0") }
        let texts = entries.filter { ClipboardFilter.text.includes($0) }.count
        let files = entries.filter { ClipboardFilter.files.includes($0) }.count
        guard texts <= 99, files <= 99 else { return ("100", "0") }
        return (String(texts), String(files))
    }

    private func clipTextLine() -> String {
        let parts = clipTextParts()
        return ClipTextAsk.line(text: parts.text, files: parts.files)
    }

    /// The calendar side, or a spoken "what is the calendar side showing", says the open event or the reminder list.
    func sayCalendarSide() {
        presentCalendarSide(speak: true)
    }

    func answerCalendarSide(speak: Bool) -> TurnResult {
        presentCalendarSide(speak: speak)
        return TurnResult(spoken: calendarSideLine())
    }

    private func presentCalendarSide(speak: Bool) {
        let parts = calendarSideParts()
        let line = CalendarSideAsk.line(pane: parts.pane, body: parts.body, tail: parts.tail)
        let plan = CalendarSideDraw.plan(pane: parts.pane, body: parts.body, tail: parts.tail)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same event or reminder list the side panel draws. Titles stay unspoken.
    /// Nothing is opened, joined, or fetched.
    private func calendarSideParts() -> (pane: String, body: String, tail: String) {
        guard let bar = notch.topBar else { return ("Missing", "Off", "Hidden") }
        if let id = bar.calendarDetailID,
           let event = bar.calendarEvents.first(where: { $0.id == id }) ?? bar.events.first(where: { $0.id == id }) {
            return ("Event", event.isAllDay ? "All" : "Timed", event.meetingURL == nil ? "Plain" : "Join")
        }
        guard CalendarSideRead.allowed() else { return ("List", "Off", "Hidden") }
        let open = bar.openReminders.count
        if open == 0 { return ("List", "Clear", "None") }
        if open <= CalendarSideAsk.shown { return ("List", "Full", String(open)) }
        return ("List", "Part", String(CalendarSideAsk.shown))
    }

    private func calendarSideLine() -> String {
        let parts = calendarSideParts()
        return CalendarSideAsk.line(pane: parts.pane, body: parts.body, tail: parts.tail)
    }

    /// Scribe's notices, or a spoken "does scribe have a storage notice", say the first one and how many wait behind it.
    func sayScribeNotice() {
        presentScribeNotice(speak: true)
    }

    func answerScribeNotice(speak: Bool) -> TurnResult {
        presentScribeNotice(speak: speak)
        return TurnResult(spoken: scribeNoticeLine())
    }

    private func presentScribeNotice(speak: Bool) {
        let parts = scribeNoticeParts()
        let line = ScribeNoticeAsk.line(front: parts.front, more: parts.more)
        let plan = ScribeNoticeDraw.plan(front: parts.front, more: parts.more)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same notices the page lists, most urgent first. Warning words and titles stay unspoken.
    /// Nothing is dismissed, retried, or deleted.
    private func scribeNoticeParts() -> (front: String, more: String) {
        let scribe = ScribeController.shared
        var count = 0
        var front: String?
        if let first = scribe.unsavedMeetings.first {
            front = scribe.pendingDiscardID == first.id ? "Confirm" : "Unsaved"
            count += scribe.unsavedMeetings.count
        }
        if scribe.loadIssue != nil {
            if front == nil { front = "Load" }
            count += 1
        }
        if scribe.cleanupIssue != nil {
            if front == nil { front = "Cleanup" }
            count += 1
        }
        if scribe.checkpointIssue != nil {
            if front == nil { front = "Checkpoint" }
            count += 1
        }
        if scribe.deleteIssue != nil {
            if front == nil { front = "Delete" }
            count += 1
        }
        guard let front, count > 0 else { return ("Clear", "None") }
        let more = count - 1
        guard more <= 99 else { return ("100", "100") }
        return (front, String(more))
    }

    private func scribeNoticeLine() -> String {
        let parts = scribeNoticeParts()
        return ScribeNoticeAsk.line(front: parts.front, more: parts.more)
    }

    /// The Today list, or a spoken "what is on today", says the events, the due items, and the notes.
    func sayTodayList() {
        presentTodayList(speak: true)
    }

    func answerTodayList(speak: Bool) -> TurnResult {
        presentTodayList(speak: speak)
        return TurnResult(spoken: todayListLine())
    }

    private func presentTodayList(speak: Bool) {
        let parts = todayListParts()
        let line = TodayListAsk.line(see: parts.see, events: parts.events, due: parts.due, notes: parts.notes)
        let plan = TodayListDraw.plan(see: parts.see, events: parts.events, due: parts.due, notes: parts.notes)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same events, due rows, and notes the Today page draws. Titles stay unspoken.
    /// Nothing is scanned, opened, or marked done.
    private func todayListParts() -> (see: String, events: String, due: String, notes: String) {
        guard let bar = notch.topBar else { return ("Missing", "0", "0", "0") }
        let events = bar.events.filter { Calendar.current.isDateInToday($0.start) }
        let day = TodoQuickAdd.dayString(Date())
        let dueTodos = TodoController.shared.open.filter { ($0.due ?? "9999") <= day }
        let summary = TodayController.shared.summary
        let due = dueTodos.count + (summary?.tasks.count ?? 0)
        let notes = (summary?.dailyNote == nil ? 0 : 1) + (summary?.meetings.count ?? 0)
        let summaryEmpty = summary?.isEmpty ?? true
        if !events.isEmpty || !dueTodos.isEmpty || !summaryEmpty {
            guard events.count <= 99, due <= 99, notes <= 99 else { return ("100", "100", "100", "100") }
            return ("Ready", String(events.count), String(due), String(notes))
        }
        let today = TodayController.shared
        if today.scanning || (today.vault != nil && today.summary == nil) {
            return ("Reading", "Hidden", "Hidden", "Hidden")
        }
        if bar.calendarAccess == .denied { return ("Off", "Hidden", "Hidden", "Hidden") }
        return ("Clear", "Hidden", "Hidden", "Hidden")
    }

    private func todayListLine() -> String {
        let parts = todayListParts()
        return TodayListAsk.line(see: parts.see, events: parts.events, due: parts.due, notes: parts.notes)
    }

    /// The humidity and wind, or a spoken "what is the humidity", say the numbers on the forecast.
    func sayWeatherAir() {
        presentWeatherAir(speak: true)
    }

    func answerWeatherAir(speak: Bool) -> TurnResult {
        presentWeatherAir(speak: speak)
        return TurnResult(spoken: weatherAirLine())
    }

    private func presentWeatherAir(speak: Bool) {
        let parts = weatherAirParts()
        let line = WeatherAirAsk.line(see: parts.see, humidity: parts.humidity, wind: parts.wind)
        let plan = WeatherAirDraw.plan(see: parts.see, humidity: parts.humidity, wind: parts.wind)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same humidity and wind the weather page shows. The sky and the city stay unspoken.
    /// Nothing is fetched.
    private func weatherAirParts() -> (see: String, humidity: String, wind: String) {
        guard let weather = notch.topBar?.weather else { return ("Missing", "Hidden", "Hidden") }
        guard (0...100).contains(weather.humidity), weather.wind.isFinite, weather.wind >= 0, weather.wind < 1000,
              let speed = Int(exactly: weather.wind.rounded(.towardZero)), (0...999).contains(speed) else {
            return ("100", "100", "100")
        }
        return ("Ready", String(weather.humidity), String(speed))
    }

    private func weatherAirLine() -> String {
        let parts = weatherAirParts()
        return WeatherAirAsk.line(see: parts.see, humidity: parts.humidity, wind: parts.wind)
    }

    /// The agent list, or a spoken "is stop all showing", says the count, Stop all, and the picker.
    func sayAgentList() {
        presentAgentList(speak: true)
    }

    func answerAgentList(speak: Bool) -> TurnResult {
        presentAgentList(speak: speak)
        return TurnResult(spoken: agentListLine())
    }

    private func presentAgentList(speak: Bool) {
        let parts = agentListParts()
        let line = AgentListAsk.line(count: parts.count, stop: parts.stop, pick: parts.pick)
        let plan = AgentListDraw.plan(count: parts.count, stop: parts.stop, pick: parts.pick)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same list the notch draws. Names stay unspoken, and nothing is stopped.
    private func agentListParts() -> (count: String, stop: String, pick: String) {
        let model = notch.model
        guard model.sessions.count <= 99 else { return ("100", "Hidden", "Closed") }
        return (String(model.sessions.count), model.canStopAll ? "Shown" : "Hidden", model.picker == nil ? "Closed" : "Open")
    }

    private func agentListLine() -> String {
        let parts = agentListParts()
        return AgentListAsk.line(count: parts.count, stop: parts.stop, pick: parts.pick)
    }

    /// The dictation history, or a spoken "does the history show every one", says the count and whether the list is cut.
    func sayDictationShown() {
        presentDictationShown(speak: true)
    }

    func answerDictationShown(speak: Bool) -> TurnResult {
        presentDictationShown(speak: speak)
        return TurnResult(spoken: dictationShownLine())
    }

    private func presentDictationShown(speak: Bool) {
        let parts = dictationShownParts()
        let line = DictationShownAsk.line(saved: parts.saved, list: parts.list)
        let plan = DictationShownDraw.plan(saved: parts.saved, list: parts.list)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same history the page draws. The words stay unspoken, and nothing is copied or deleted.
    private func dictationShownParts() -> (saved: String, list: String) {
        guard let history = notch.topBar?.dictationHistory else { return ("Missing", "All") }
        guard history.count <= 999 else { return ("1000", "Some") }
        return (String(history.count), history.count > DictationShownAsk.shown ? "Some" : "All")
    }

    private func dictationShownLine() -> String {
        let parts = dictationShownParts()
        return DictationShownAsk.line(saved: parts.saved, list: parts.list)
    }

    /// The script preview, or a spoken "does the script preview fit", says the blocks and whether they fit.
    func sayScriptPreview() {
        presentScriptPreview(speak: true)
    }

    func answerScriptPreview(speak: Bool) -> TurnResult {
        presentScriptPreview(speak: speak)
        return TurnResult(spoken: scriptPreviewLine())
    }

    private func presentScriptPreview(speak: Bool) {
        let parts = scriptPreviewParts()
        let line = ScriptPreviewAsk.line(screen: parts.screen, blocks: parts.blocks, fit: parts.fit)
        let plan = ScriptPreviewDraw.plan(screen: parts.screen, blocks: parts.blocks, fit: parts.fit)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same blocks the teleprompter draws. The words stay unspoken, and nothing starts rolling.
    private func scriptPreviewParts() -> (screen: String, blocks: String, fit: String) {
        guard let bar = notch.topBar else { return ("Missing", "0", "All") }
        let blocks = PrompterScript(bar.script).blocks.count
        guard blocks <= 999 else { return ("1000", "1000", "Some") }
        if bar.prompterActive { return ("Full", String(blocks), "All") }
        return ("Preview", String(blocks), blocks > ScriptPreviewAsk.shown ? "Some" : "All")
    }

    private func scriptPreviewLine() -> String {
        let parts = scriptPreviewParts()
        return ScriptPreviewAsk.line(screen: parts.screen, blocks: parts.blocks, fit: parts.fit)
    }

    /// The agenda card, or a spoken "does the agenda card fit", says the coming events and whether both rows fit.
    func sayAgendaCard() {
        presentAgendaCard(speak: true)
    }

    func answerAgendaCard(speak: Bool) -> TurnResult {
        presentAgendaCard(speak: speak)
        return TurnResult(spoken: agendaCardLine())
    }

    private func presentAgendaCard(speak: Bool) {
        let parts = agendaCardParts()
        let line = AgendaCardAsk.line(see: parts.see, count: parts.count, list: parts.list)
        let plan = AgendaCardDraw.plan(see: parts.see, count: parts.count, list: parts.list)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same coming events the agenda card draws. Titles stay unspoken, and nothing is fetched.
    private func agendaCardParts() -> (see: String, count: String, list: String) {
        guard let bar = notch.topBar else { return ("Missing", "0", "Hidden") }
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        let onHome = HomeSlots(stored).kinds.contains(.calendar)
        let style = HomeWidgetKind.calendar.resolveVariant(SettingsStore.shared.string(HomeWidgetKind.calendar.variantSettingID))
        guard onHome, style == "agenda" else { return ("Off", "Hidden", "Hidden") }
        let count = bar.events.filter { $0.end > Date() }.count
        guard count <= 99 else { return ("100", "100", "Some") }
        if count == 0 { return ("Clear", "0", "None") }
        return ("Ready", String(count), count > AgendaCardAsk.shown ? "Some" : "All")
    }

    private func agendaCardLine() -> String {
        let parts = agendaCardParts()
        return AgendaCardAsk.line(see: parts.see, count: parts.count, list: parts.list)
    }

    /// The hour strip, or a spoken "how many forecast hours", says the count and whether eight fit.
    func sayHourStrip() {
        presentHourStrip(speak: true)
    }

    func answerHourStrip(speak: Bool) -> TurnResult {
        presentHourStrip(speak: speak)
        return TurnResult(spoken: hourStripLine())
    }

    private func presentHourStrip(speak: Bool) {
        let parts = hourStripParts()
        let line = HourStripAsk.line(see: parts.see, count: parts.count, strip: parts.strip)
        let plan = HourStripDraw.plan(see: parts.see, count: parts.count, strip: parts.strip)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same hours the forecast strip draws. Temperatures stay unspoken, and nothing is fetched.
    private func hourStripParts() -> (see: String, count: String, strip: String) {
        guard let weather = notch.topBar?.weather else { return ("Missing", "Hidden", "Hidden") }
        let count = weather.hours.count
        guard count <= 99 else { return ("100", "100", "Some") }
        if count == 0 { return ("Empty", "0", "None") }
        return ("Ready", String(count), count > HourStripAsk.shown ? "Some" : "All")
    }

    private func hourStripLine() -> String {
        let parts = hourStripParts()
        return HourStripAsk.line(see: parts.see, count: parts.count, strip: parts.strip)
    }

    /// The focus ring, or a spoken "what does the focus ring say", says the word and how far around it is.
    func sayFocusRing() {
        presentFocusRing(speak: true)
    }

    func answerFocusRing(speak: Bool) -> TurnResult {
        presentFocusRing(speak: speak)
        return TurnResult(spoken: focusRingLine())
    }

    private func presentFocusRing(speak: Bool) {
        let parts = focusRingParts()
        let line = FocusRingAsk.line(word: parts.word, around: parts.around)
        let plan = FocusRingDraw.plan(word: parts.word, around: parts.around)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same word and arc the focus ring draws. Nothing is started, paused, or dragged.
    private func focusRingParts() -> (word: String, around: String) {
        guard let timer = notch.topBar?.focus else { return ("Missing", "0") }
        let word: String
        if timer.phase == .rest { word = "Break" }
        else if timer.isPaused { word = "Paused" }
        else if timer.phase == .focus { word = "Focus" }
        else { word = "Ready" }
        if word == "Ready" { return ("Ready", "None") }
        let fraction = timer.progress(at: Date())
        guard fraction.isFinite else { return ("100", "101") }
        let percent = Int((fraction * 100).rounded())
        guard (0...100).contains(percent) else { return ("100", "101") }
        return (word, String(percent))
    }

    private func focusRingLine() -> String {
        let parts = focusRingParts()
        return FocusRingAsk.line(word: parts.word, around: parts.around)
    }

    /// The week strip, or a spoken "is today a busy day", says the busy days and whether today is one.
    func sayWeekStrip() {
        presentWeekStrip(speak: true)
    }

    func answerWeekStrip(speak: Bool) -> TurnResult {
        presentWeekStrip(speak: speak)
        return TurnResult(spoken: weekStripLine())
    }

    private func presentWeekStrip(speak: Bool) {
        let parts = weekStripParts()
        let line = WeekStripAsk.line(see: parts.see, busy: parts.busy, today: parts.today)
        let plan = WeekStripDraw.plan(see: parts.see, busy: parts.busy, today: parts.today)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same seven days and dots the week strip draws. Names stay unspoken, and nothing is fetched.
    private func weekStripParts() -> (see: String, busy: String, today: String) {
        guard let bar = notch.topBar else { return ("Missing", "0", "Hidden") }
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        let onHome = HomeSlots(stored).kinds.contains(.calendar)
        let style = HomeWidgetKind.calendar.resolveVariant(SettingsStore.shared.string(HomeWidgetKind.calendar.variantSettingID))
        guard onHome, style == "week" else { return ("Off", "Hidden", "Hidden") }
        let calendar = ZeusDates.calendar()
        let today = calendar.startOfDay(for: Date())
        let start = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        guard days.count == 7 else { return ("100", "8", "On") }
        let all = bar.events + bar.calendarEvents
        var busy = 0
        var todayBusy = false
        for day in days {
            let has = all.contains { calendar.isDate($0.start, inSameDayAs: day) }
            if has { busy += 1 }
            if has, calendar.isDate(day, inSameDayAs: today) { todayBusy = true }
        }
        return ("Ready", String(busy), todayBusy ? "On" : "Off")
    }

    private func weekStripLine() -> String {
        let parts = weekStripParts()
        return WeekStripAsk.line(see: parts.see, busy: parts.busy, today: parts.today)
    }

    /// The music buttons, or a spoken "what does the play button say", say Play or Pause and the skip buttons.
    func sayMusicButtons() {
        presentMusicButtons(speak: true)
    }

    func answerMusicButtons(speak: Bool) -> TurnResult {
        presentMusicButtons(speak: speak)
        return TurnResult(spoken: musicButtonsLine())
    }

    private func presentMusicButtons(speak: Bool) {
        let parts = musicButtonsParts()
        let line = MusicButtonsAsk.line(play: parts.play, skip: parts.skip)
        let plan = MusicButtonsDraw.plan(play: parts.play, skip: parts.skip)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Play and skip buttons the music card draws. The track stays unspoken, and nothing is played.
    private func musicButtonsParts() -> (play: String, skip: String) {
        guard let bar = notch.topBar else { return ("Missing", "None") }
        let controls = NowPlayingDisplay.visibleControls(for: bar.nowPlaying)
        let play = bar.nowPlaying?.isPlaying == true ? "Pause" : "Play"
        let skip: String
        switch (controls.contains(.previous), controls.contains(.next)) {
        case (true, true): skip = "Both"
        case (false, true): skip = "Next"
        case (true, false): skip = "Back"
        default: skip = "None"
        }
        return (play, skip)
    }

    private func musicButtonsLine() -> String {
        let parts = musicButtonsParts()
        return MusicButtonsAsk.line(play: parts.play, skip: parts.skip)
    }

    /// The day row, or a spoken "how many forecast days", says the count and whether four fit.
    func sayDayRow() {
        presentDayRow(speak: true)
    }

    func answerDayRow(speak: Bool) -> TurnResult {
        presentDayRow(speak: speak)
        return TurnResult(spoken: dayRowLine())
    }

    private func presentDayRow(speak: Bool) {
        let parts = dayRowParts()
        let line = DayRowAsk.line(see: parts.see, count: parts.count, row: parts.row)
        let plan = DayRowDraw.plan(see: parts.see, count: parts.count, row: parts.row)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same days the Home day row draws. Temperatures stay unspoken, and nothing is fetched.
    private func dayRowParts() -> (see: String, count: String, row: String) {
        guard notch.topBar != nil else { return ("Missing", "0", "Hidden") }
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        let onHome = HomeSlots(stored).kinds.contains(.weather)
        let style = HomeWidgetKind.weather.resolveVariant(SettingsStore.shared.string(HomeWidgetKind.weather.variantSettingID))
        guard onHome, style == "days" else { return ("Off", "Hidden", "Hidden") }
        guard let weather = notch.topBar?.weather else { return ("Missing", "Hidden", "Hidden") }
        let count = weather.days.count
        guard count <= 99 else { return ("100", "100", "Some") }
        if count == 0 { return ("Empty", "0", "None") }
        return ("Ready", String(count), count > DayRowAsk.shown ? "Some" : "All")
    }

    private func dayRowLine() -> String {
        let parts = dayRowParts()
        return DayRowAsk.line(see: parts.see, count: parts.count, row: parts.row)
    }

    /// The up next card, or a spoken "is a meeting waiting", says the people count and whether the row fits.
    func sayUpNext() {
        presentUpNext(speak: true)
    }

    func answerUpNext(speak: Bool) -> TurnResult {
        presentUpNext(speak: speak)
        return TurnResult(spoken: upNextLine())
    }

    private func presentUpNext(speak: Bool) {
        let parts = upNextParts()
        let line = UpNextAsk.line(see: parts.see, people: parts.people, row: parts.row)
        let plan = UpNextDraw.plan(see: parts.see, people: parts.people, row: parts.row)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same up next card the idle page draws. Titles and names stay unspoken.
    /// Nothing is started or fetched.
    private func upNextParts() -> (see: String, people: String, row: String) {
        let scribe = ScribeController.shared
        let state = scribe.presentation(at: Date(), reduceMotion: true)
        guard case .idle = state, scribe.openedRecap == nil else { return ("Hidden", "Hidden", "Hidden") }
        guard let meeting = ScribeUpNextModel.shared.meeting else { return ("Ready", "Hidden", "Hidden") }
        let count = meeting.slot.attendeeNames.count
        guard count <= 99 else { return ("100", "100", "Some") }
        if count == 0 { return ("Waiting", "0", "None") }
        return ("Waiting", String(count), count > UpNextAsk.shown ? "Some" : "All")
    }

    private func upNextLine() -> String {
        let parts = upNextParts()
        return UpNextAsk.line(see: parts.see, people: parts.people, row: parts.row)
    }

    /// The month card, or a spoken "is today busy on the month card", says the busy days and whether today is one.
    func sayMonthCard() {
        presentMonthCard(speak: true)
    }

    func answerMonthCard(speak: Bool) -> TurnResult {
        presentMonthCard(speak: speak)
        return TurnResult(spoken: monthCardLine())
    }

    private func presentMonthCard(speak: Bool) {
        let parts = monthCardParts()
        let line = MonthCardAsk.line(see: parts.see, busy: parts.busy, today: parts.today)
        let plan = MonthCardDraw.plan(see: parts.see, busy: parts.busy, today: parts.today)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same days and dots the month card draws. Names stay unspoken, and nothing is fetched.
    private func monthCardParts() -> (see: String, busy: String, today: String) {
        guard let bar = notch.topBar else { return ("Missing", "0", "Hidden") }
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        let onHome = HomeSlots(stored).kinds.contains(.calendar)
        let style = HomeWidgetKind.calendar.resolveVariant(SettingsStore.shared.string(HomeWidgetKind.calendar.variantSettingID))
        guard onHome, style == "month" else { return ("Off", "Hidden", "Hidden") }
        let calendar = ZeusDates.calendar()
        let now = Date()
        let weeks = CalendarGrid.weeks(month: now, calendar: calendar)
        guard !weeks.isEmpty else { return ("100", "43", "On") }
        let all = bar.events + bar.calendarEvents
        var busy = 0
        var todayBusy = false
        for week in weeks {
            for day in week {
                let has = all.contains { calendar.isDate($0.start, inSameDayAs: day) }
                if has {
                    busy += 1
                    if calendar.isDate(day, inSameDayAs: now) { todayBusy = true }
                }
            }
        }
        guard busy <= 42 else { return ("100", "43", "On") }
        return ("Ready", String(busy), todayBusy ? "On" : "Off")
    }

    private func monthCardLine() -> String {
        let parts = monthCardParts()
        return MonthCardAsk.line(see: parts.see, busy: parts.busy, today: parts.today)
    }

    /// The shelf grid, or a spoken "how many loose shelf files", says the loose files and the stacks.
    func sayShelfGrid() {
        presentShelfGrid(speak: true)
    }

    func answerShelfGrid(speak: Bool) -> TurnResult {
        presentShelfGrid(speak: speak)
        return TurnResult(spoken: shelfGridLine())
    }

    private func presentShelfGrid(speak: Bool) {
        let parts = shelfGridParts()
        let line = ShelfGridAsk.line(files: parts.files, stacks: parts.stacks)
        let plan = ShelfGridDraw.plan(files: parts.files, stacks: parts.stacks)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same cells the shelf grid draws. Names stay unspoken, and nothing is moved.
    private func shelfGridParts() -> (files: String, stacks: String) {
        guard let shelf = notch.topBar?.shelf else { return ("Missing", "0") }
        let cells = ShelfStacks.cells(shelf)
        let loose = cells.reduce(into: 0) { count, cell in
            if case .item = cell { count += 1 }
        }
        let stacks = cells.count - loose
        guard loose <= 999, stacks <= 999 else { return ("1000", "0") }
        return (String(loose), String(stacks))
    }

    private func shelfGridLine() -> String {
        let parts = shelfGridParts()
        return ShelfGridAsk.line(files: parts.files, stacks: parts.stacks)
    }

    /// The to-do mic, or a spoken "is the to-do mic on", says whether it is listening and whether the line is empty.
    func sayTodoMic() {
        presentTodoMic(speak: true)
    }

    func answerTodoMic(speak: Bool) -> TurnResult {
        presentTodoMic(speak: speak)
        return TurnResult(spoken: todoMicLine())
    }

    private func presentTodoMic(speak: Bool) {
        let parts = todoMicParts()
        let line = TodoMicAsk.line(hear: parts.hear, draft: parts.draft)
        let plan = TodoMicDraw.plan(hear: parts.hear, draft: parts.draft)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same mic and line the to-do page draws. The words stay unspoken, and listening is not started.
    private func todoMicParts() -> (hear: String, draft: String) {
        let todo = TodoController.shared
        let hear = todo.listening ? "On" : "Off"
        let draft = todo.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Empty" : "Typed"
        return (hear, draft)
    }

    private func todoMicLine() -> String {
        let parts = todoMicParts()
        return TodoMicAsk.line(hear: parts.hear, draft: parts.draft)
    }

    /// The Scribe source chips, or a spoken "is the microphone chip on", say the three chips.
    func saySourceChips() {
        presentSourceChips(speak: true)
    }

    func answerSourceChips(speak: Bool) -> TurnResult {
        presentSourceChips(speak: speak)
        return TurnResult(spoken: sourceChipLine())
    }

    private func presentSourceChips(speak: Bool) {
        let parts = sourceChipParts()
        let line = SourceChipAsk.line(mic: parts.mic, call: parts.call, names: parts.names)
        let plan = SourceChipDraw.plan(mic: parts.mic, call: parts.call, names: parts.names)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same chips the idle page draws. Nothing is started, and permission is not requested.
    private func sourceChipParts() -> (mic: String, call: String, names: String) {
        let scribe = ScribeController.shared
        let state = scribe.presentation(at: Date(), reduceMotion: true)
        guard case .idle = state, scribe.openedRecap == nil else { return ("Hidden", "Hidden", "Hidden") }
        let access = ScribeAccess.read()
        let chips = ScribeSourceChips.chips(
            microphone: access.microphone, captureAvailable: scribe.captureAvailable, namesTrusted: access.namesTrusted)
        func word(_ status: ScribeSourceStatus) -> String {
            switch status {
            case .on: "On"
            case .off: "Off"
            case .needsPermission: "Needs"
            }
        }
        return (word(chips[0].status), word(chips[1].status), word(chips[2].status))
    }

    private func sourceChipLine() -> String {
        let parts = sourceChipParts()
        return SourceChipAsk.line(mic: parts.mic, call: parts.call, names: parts.names)
    }

    /// The new reminder line, or a spoken "is a new reminder typed", says whether it is hidden, empty, or typed.
    func sayReminderLine() {
        presentReminderLine(speak: true)
    }

    func answerReminderLine(speak: Bool) -> TurnResult {
        presentReminderLine(speak: speak)
        return TurnResult(spoken: reminderLineLine())
    }

    private func presentReminderLine(speak: Bool) {
        let parts = reminderLineParts()
        let line = ReminderLineAsk.line(see: parts.see, draft: parts.draft)
        let plan = ReminderLineDraw.plan(see: parts.see, draft: parts.draft)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same line the reminders page draws. The words stay unspoken, and nothing is added.
    private func reminderLineParts() -> (see: String, draft: String) {
        let reminders = RemindersController.shared
        guard reminders.allowed else { return ("Off", "Hidden") }
        let typed = !reminders.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return ("Open", typed ? "Typed" : "Empty")
    }

    private func reminderLineLine() -> String {
        let parts = reminderLineParts()
        return ReminderLineAsk.line(see: parts.see, draft: parts.draft)
    }

    /// The feels-like card, or a spoken "does it feel warmer than the air", says the printed gap.
    func sayFeelsCard() {
        presentFeelsCard(speak: true)
    }

    func answerFeelsCard(speak: Bool) -> TurnResult {
        presentFeelsCard(speak: speak)
        return TurnResult(spoken: feelsCardLine())
    }

    private func presentFeelsCard(speak: Bool) {
        let parts = feelsCardParts()
        let line = FeelsCardAsk.line(see: parts.see, gap: parts.gap, by: parts.by)
        let plan = FeelsCardDraw.plan(see: parts.see, gap: parts.gap, by: parts.by)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same two temperatures the feels-like card prints. The city stays unspoken, and nothing is fetched.
    private func feelsCardParts() -> (see: String, gap: String, by: String) {
        guard let bar = notch.topBar else { return ("Missing", "Hidden", "Hidden") }
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        let onHome = HomeSlots(stored).kinds.contains(.weather)
        let style = HomeWidgetKind.weather.resolveVariant(SettingsStore.shared.string(HomeWidgetKind.weather.variantSettingID))
        guard onHome, style == "feels" else { return ("Off", "Hidden", "Hidden") }
        guard let weather = bar.weather else { return ("Missing", "Hidden", "Hidden") }
        guard let air = Self.shownDegrees(weather.temperature, useCelsius: bar.useCelsius),
              let feel = Self.shownDegrees(weather.apparent, useCelsius: bar.useCelsius) else {
            return ("Ready", "Bad", "0")
        }
        let gap = feel - air
        if gap == 0 { return ("Ready", "Same", "0") }
        if gap > 0 { return ("Ready", "Warm", String(gap)) }
        return ("Ready", "Cool", String(-gap))
    }

    /// The same rounding the Home temperature label uses.
    private static func shownDegrees(_ celsius: Double, useCelsius: Bool) -> Int? {
        let value = useCelsius ? celsius : celsius * 9 / 5 + 32
        guard value.isFinite else { return nil }
        guard let exact = Int(exactly: value.rounded()), (-200...200).contains(exact) else { return nil }
        return exact
    }

    private func feelsCardLine() -> String {
        let parts = feelsCardParts()
        return FeelsCardAsk.line(see: parts.see, gap: parts.gap, by: parts.by)
    }

    /// The next-event card, or a spoken "is anything waiting on the next card", says whether it has started.
    func sayNextCard() {
        presentNextCard(speak: true)
    }

    func answerNextCard(speak: Bool) -> TurnResult {
        presentNextCard(speak: speak)
        return TurnResult(spoken: nextCardLine())
    }

    private func presentNextCard(speak: Bool) {
        let parts = nextCardParts()
        let line = NextCardAsk.line(see: parts.see, when: parts.when)
        let plan = NextCardDraw.plan(see: parts.see, when: parts.when)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same timed event the next-event card draws. The title stays unspoken, and nothing is fetched.
    private func nextCardParts() -> (see: String, when: String) {
        guard let bar = notch.topBar else { return ("Gone", "Hidden") }
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        let onHome = HomeSlots(stored).kinds.contains(.calendar)
        let style = HomeWidgetKind.calendar.resolveVariant(SettingsStore.shared.string(HomeWidgetKind.calendar.variantSettingID))
        guard onHome, style == "next" else { return ("Off", "Hidden") }
        let now = Date()
        guard let next = bar.events.first(where: { $0.end > now && !$0.isAllDay }) else { return ("Clear", "Hidden") }
        return ("Waiting", next.start <= now ? "Now" : "Ahead")
    }

    private func nextCardLine() -> String {
        let parts = nextCardParts()
        return NextCardAsk.line(see: parts.see, when: parts.when)
    }

    /// The Recordly clock, or a spoken "what does the recordly clock say", says the printed time.
    func sayRecordlyClock() {
        presentRecordlyClock(speak: true)
    }

    func answerRecordlyClock(speak: Bool) -> TurnResult {
        presentRecordlyClock(speak: speak)
        return TurnResult(spoken: recordlyClockLine())
    }

    private func presentRecordlyClock(speak: Bool) {
        let parts = recordlyClockParts()
        let line = RecordlyClockAsk.line(word: parts.word, minutes: parts.minutes, seconds: parts.seconds)
        let plan = RecordlyClockDraw.plan(word: parts.word, minutes: parts.minutes, seconds: parts.seconds)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same word and time the live capsule prints. The source stays unspoken, and nothing is started.
    private func recordlyClockParts() -> (word: String, minutes: String, seconds: String) {
        let recordly = RecordlyController.shared
        guard recordly.showsFeedback else { return ("Hidden", "Hidden", "Hidden") }
        let word = recordly.isStopping ? "Saving" : (recordly.isStarting ? "Starting" : "Recording")
        let raw = recordly.startedAt.map { max(0, Date().timeIntervalSince($0)) } ?? recordly.elapsed
        guard raw.isFinite, let total = Int(exactly: raw.rounded()), total >= 0 else { return ("Bad", "0", "0") }
        let minutes = total / 60
        let seconds = total % 60
        return (word, String(minutes), String(seconds))
    }

    private func recordlyClockLine() -> String {
        let parts = recordlyClockParts()
        return RecordlyClockAsk.line(word: parts.word, minutes: parts.minutes, seconds: parts.seconds)
    }

    /// The Scribe end screen, or a spoken "is scribe asking to end the meeting", says the countdown.
    func sayScribeEnd() {
        presentScribeEnd(speak: true)
    }

    func answerScribeEnd(speak: Bool) -> TurnResult {
        presentScribeEnd(speak: speak)
        return TurnResult(spoken: scribeEndLine())
    }

    private func presentScribeEnd(speak: Bool) {
        let parts = scribeEndParts()
        let line = ScribeEndAsk.line(see: parts.see, why: parts.why, left: parts.left)
        let plan = ScribeEndDraw.plan(see: parts.see, why: parts.why, left: parts.left)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same heading the end screen prints. The meeting stays unspoken, and nothing is ended.
    private func scribeEndParts() -> (see: String, why: String, left: String) {
        let scribe = ScribeController.shared
        guard case .confirmingEnd = scribe.presentation(at: Date(), reduceMotion: true) else {
            return ("Hidden", "Hidden", "Hidden")
        }
        let why = scribe.endingReason == .boundCallAppClosed ? "Closed" : "Asked"
        if scribe.endStopRequested { return ("Finishing", why, "Hidden") }
        let left = scribe.endingRemaining ?? 9
        guard (0...ScribeEndAsk.limit).contains(left) else { return ("Counting", why, "99") }
        return ("Counting", why, String(left))
    }

    private func scribeEndLine() -> String {
        let parts = scribeEndParts()
        return ScribeEndAsk.line(see: parts.see, why: parts.why, left: parts.left)
    }

    /// The wind card, or a spoken "how fast is the home wind card", says the printed speed.
    func sayWindCard() {
        presentWindCard(speak: true)
    }

    func answerWindCard(speak: Bool) -> TurnResult {
        presentWindCard(speak: speak)
        return TurnResult(spoken: windCardLine())
    }

    private func presentWindCard(speak: Bool) {
        let parts = windCardParts()
        let line = WindCardAsk.line(see: parts.see, unit: parts.unit, pace: parts.pace)
        let plan = WindCardDraw.plan(see: parts.see, unit: parts.unit, pace: parts.pace)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same speed and unit the wind card prints. The city stays unspoken, and nothing is fetched.
    private func windCardParts() -> (see: String, unit: String, pace: String) {
        guard let bar = notch.topBar else { return ("Missing", "Hidden", "Hidden") }
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        let onHome = HomeSlots(stored).kinds.contains(.weather)
        let style = HomeWidgetKind.weather.resolveVariant(SettingsStore.shared.string(HomeWidgetKind.weather.variantSettingID))
        guard onHome, style == "wind" else { return ("Off", "Hidden", "Hidden") }
        guard let weather = bar.weather else { return ("Missing", "Hidden", "Hidden") }
        let speed = bar.useCelsius ? weather.wind : weather.wind * 0.621371
        guard speed.isFinite, let printed = Int(exactly: speed.rounded()), (0...WindCardAsk.limit).contains(printed) else {
            return ("Ready", "Bad", "0")
        }
        return ("Ready", bar.useCelsius ? "Kilometers" : "Miles", String(printed))
    }

    private func windCardLine() -> String {
        let parts = windCardParts()
        return WindCardAsk.line(see: parts.see, unit: parts.unit, pace: parts.pace)
    }

    /// The clock card, or a spoken "which clock face is on home", says the face and the seconds.
    func sayClockCard() {
        presentClockCard(speak: true)
    }

    func answerClockCard(speak: Bool) -> TurnResult {
        presentClockCard(speak: speak)
        return TurnResult(spoken: clockCardLine())
    }

    private func presentClockCard(speak: Bool) {
        let parts = clockCardParts()
        let line = ClockCardAsk.line(see: parts.see, face: parts.face, seconds: parts.seconds)
        let plan = ClockCardDraw.plan(see: parts.see, face: parts.face, seconds: parts.seconds)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same face the Home clock draws. The time stays unspoken, and nothing is changed.
    private func clockCardParts() -> (see: String, face: String, seconds: String) {
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        guard HomeSlots(stored).kinds.contains(.clock) else { return ("Off", "Hidden", "Hidden") }
        let style = HomeWidgetKind.clock.resolveVariant(SettingsStore.shared.string(HomeWidgetKind.clock.variantSettingID))
        switch style {
        case "digital": return ("On", "Digital", "Off")
        case "elastic": return ("On", "Elastic", "On")
        case "halo": return ("On", "Halo", "Off")
        default: return ("On", "Analog", "Off")
        }
    }

    private func clockCardLine() -> String {
        let parts = clockCardParts()
        return ClockCardAsk.line(see: parts.see, face: parts.face, seconds: parts.seconds)
    }

    /// The music card, or a spoken "which music face is on home", says the face and whether a track is playing.
    func sayMusicCard() {
        presentMusicCard(speak: true)
    }

    func answerMusicCard(speak: Bool) -> TurnResult {
        presentMusicCard(speak: speak)
        return TurnResult(spoken: musicCardLine())
    }

    private func presentMusicCard(speak: Bool) {
        let parts = musicCardParts()
        let line = MusicCardAsk.line(see: parts.see, face: parts.face, hear: parts.hear)
        let plan = MusicCardDraw.plan(see: parts.see, face: parts.face, hear: parts.hear)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same face the Home music card draws. The title stays unspoken, and nothing is played.
    private func musicCardParts() -> (see: String, face: String, hear: String) {
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        guard HomeSlots(stored).kinds.contains(.music) else { return ("Off", "Hidden", "Hidden") }
        let style = HomeWidgetKind.music.resolveVariant(SettingsStore.shared.string(HomeWidgetKind.music.variantSettingID))
        let face: String
        switch style {
        case "disc": face = "Disc"
        case "cassette": face = "Cassette"
        case "wave": face = "Wave"
        case "lyrics": face = "Lyrics"
        default: face = "Art"
        }
        guard let bar = notch.topBar else { return ("On", face, "Bad") }
        return ("On", face, bar.nowPlaying?.isPlaying == true ? "Playing" : "Quiet")
    }

    private func musicCardLine() -> String {
        let parts = musicCardParts()
        return MusicCardAsk.line(see: parts.see, face: parts.face, hear: parts.hear)
    }

    /// The focus card, or a spoken "what does the focus card say", says the word and the button.
    func sayFocusCard() {
        presentFocusCard(speak: true)
    }

    func answerFocusCard(speak: Bool) -> TurnResult {
        presentFocusCard(speak: speak)
        return TurnResult(spoken: focusCardLine())
    }

    private func presentFocusCard(speak: Bool) {
        let parts = focusCardParts()
        let line = FocusCardAsk.line(see: parts.see, word: parts.word, button: parts.button)
        let plan = FocusCardDraw.plan(see: parts.see, word: parts.word, button: parts.button)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same caption and button the Home focus card draws. The time stays unspoken, and nothing is started.
    private func focusCardParts() -> (see: String, word: String, button: String) {
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        guard HomeSlots(stored).kinds.contains(.focus) else { return ("Off", "Hidden", "Hidden") }
        guard let timer = notch.topBar?.focus else { return ("On", "Bad", "Start") }
        guard timer.phase != .idle else { return ("On", "Ready", "Start") }
        if timer.phase == .rest { return ("On", "Break", "Stop") }
        return ("On", "Focusing", "Stop")
    }

    private func focusCardLine() -> String {
        let parts = focusCardParts()
        return FocusCardAsk.line(see: parts.see, word: parts.word, button: parts.button)
    }

    /// The weather summary, or a spoken "what does the weather card say", says the sky and the degrees.
    func saySummaryCard() {
        presentSummaryCard(speak: true)
    }

    func answerSummaryCard(speak: Bool) -> TurnResult {
        presentSummaryCard(speak: speak)
        return TurnResult(spoken: summaryCardLine())
    }

    private func presentSummaryCard(speak: Bool) {
        let parts = summaryCardParts()
        let line = SummaryCardAsk.line(see: parts.see, sky: parts.sky, degrees: parts.degrees)
        let plan = SummaryCardDraw.plan(see: parts.see, sky: parts.sky, degrees: parts.degrees)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same sky and degrees the summary card prints. The city stays unspoken, and nothing is fetched.
    private func summaryCardParts() -> (see: String, sky: String, degrees: String) {
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        let onHome = HomeSlots(stored).kinds.contains(.weather)
        let style = HomeWidgetKind.weather.resolveVariant(SettingsStore.shared.string(HomeWidgetKind.weather.variantSettingID))
        guard onHome, style == "summary" else { return ("Off", "Hidden", "Hidden") }
        guard let weather = notch.topBar?.weather else { return ("Missing", "Hidden", "Hidden") }
        let celsius = notch.topBar?.useCelsius ?? true
        let value = celsius ? weather.temperature : weather.temperature * 9 / 5 + 32
        guard value.isFinite, let printed = Int(exactly: value.rounded()),
              (SummaryCardAsk.cold...SummaryCardAsk.hot).contains(printed) else {
            return ("Ready", "Bad", "0")
        }
        return ("Ready", Self.summarySky(weather), String(printed))
    }

    /// The sky the summary symbol stands for. A clear night is its own word.
    private static func summarySky(_ weather: WeatherSnapshot) -> String {
        switch weather.sky {
        case .clear: return weather.isDay ? "Clear" : "Night"
        case .partlyCloudy: return "Partly"
        case .cloudy: return "Cloudy"
        case .fog: return "Fog"
        case .drizzle: return "Drizzle"
        case .rain: return "Rain"
        case .snow: return "Snow"
        case .storm: return "Storm"
        }
    }

    private func summaryCardLine() -> String {
        let parts = summaryCardParts()
        return SummaryCardAsk.line(see: parts.see, sky: parts.sky, degrees: parts.degrees)
    }

    /// The battery card, or a spoken "what does the battery card say", says the caption and the percent.
    func sayBatteryCard() {
        presentBatteryCard(speak: true)
    }

    func answerBatteryCard(speak: Bool) -> TurnResult {
        presentBatteryCard(speak: speak)
        return TurnResult(spoken: batteryCardLine())
    }

    private func presentBatteryCard(speak: Bool) {
        let parts = batteryCardParts()
        let line = BatteryCardAsk.line(see: parts.see, word: parts.word, level: parts.level)
        let plan = BatteryCardDraw.plan(see: parts.see, word: parts.word, level: parts.level)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same caption and percent the battery card draws. Nothing about power is changed.
    private func batteryCardParts() -> (see: String, word: String, level: String) {
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        guard HomeSlots(stored).kinds.contains(.battery) else { return ("Off", "Hidden", "Hidden") }
        guard let bar = notch.topBar else { return ("Gone", "Hidden", "Hidden") }
        guard let level = bar.battery?.level, (0...100).contains(level) else {
            return bar.battery == nil ? ("None", "None", "Hidden") : ("Ready", "Bad", "0")
        }
        let charging = bar.battery?.charging == true
        let plugged = bar.battery?.pluggedIn == true
        let word = charging ? "Charging" : (plugged ? "Plugged" : "Battery")
        return ("Ready", word, String(level))
    }

    private func batteryCardLine() -> String {
        let parts = batteryCardParts()
        return BatteryCardAsk.line(see: parts.see, word: parts.word, level: parts.level)
    }

    /// The countdown card, or a spoken "what the countdown card says", says the day word it prints.
    func sayCountCard() {
        presentCountCard(speak: true)
    }

    func answerCountCard(speak: Bool) -> TurnResult {
        presentCountCard(speak: speak)
        return TurnResult(spoken: countCardLine())
    }

    private func presentCountCard(speak: Bool) {
        let parts = countCardParts()
        let line = CountCardAsk.line(see: parts.see, when: parts.when, count: parts.count)
        let plan = CountCardDraw.plan(see: parts.see, when: parts.when, count: parts.count)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same day count the countdown card prints. The title stays unspoken, and the date is not changed.
    private func countCardParts() -> (see: String, when: String, count: String) {
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        guard HomeSlots(stored).kinds.contains(.countdown) else { return ("Off", "Hidden", "Hidden") }
        guard let target = TodoQuickAdd.day(SettingsStore.shared.string("home.countdown.date")) else {
            return ("Empty", "Hidden", "Hidden")
        }
        let days = CountdownAsk.days(to: target, now: Date(), calendar: ZeusDates.calendar())
        if days == 0 { return ("Ready", "Today", "0") }
        let magnitude = abs(days)
        return ("Ready", days > 0 ? "Ahead" : "Ago", String(magnitude))
    }

    private func countCardLine() -> String {
        let parts = countCardParts()
        return CountCardAsk.line(see: parts.see, when: parts.when, count: parts.count)
    }

    /// The agents card, or a spoken "what does the agents card say", says the caption it prints.
    func sayAgentCard() {
        presentAgentCard(speak: true)
    }

    func answerAgentCard(speak: Bool) -> TurnResult {
        presentAgentCard(speak: speak)
        return TurnResult(spoken: agentCardLine())
    }

    private func presentAgentCard(speak: Bool) {
        let parts = agentCardParts()
        let line = AgentCardAsk.line(see: parts.see, listed: parts.listed, work: parts.work)
        let plan = AgentCardDraw.plan(see: parts.see, listed: parts.listed, work: parts.work)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same counts the agents card caption prints. Names stay unspoken, and nothing is stopped.
    private func agentCardParts() -> (see: String, listed: String, work: String) {
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        guard HomeSlots(stored).kinds.contains(.agents) else { return ("Off", "Hidden", "Hidden") }
        let sessions = notch.model.sessions
        guard sessions.count <= AgentCardAsk.limit else { return ("On", "100", "0") }
        let working = sessions.filter { $0.status == .working }.count
        return ("On", String(sessions.count), String(working))
    }

    private func agentCardLine() -> String {
        let parts = agentCardParts()
        return AgentCardAsk.line(see: parts.see, listed: parts.listed, work: parts.work)
    }

    /// A waiting approval, or a spoken "is an approval waiting", says the danger mark and the extra controls.
    func sayApprovalCard() {
        presentApprovalCard(speak: true)
    }

    func answerApprovalCard(speak: Bool) -> TurnResult {
        presentApprovalCard(speak: speak)
        return TurnResult(spoken: approvalCardLine())
    }

    private func presentApprovalCard(speak: Bool) {
        let parts = approvalCardParts()
        let line = ApprovalCardAsk.line(wait: parts.wait, risk: parts.risk, extra: parts.extra)
        let plan = ApprovalCardDraw.plan(wait: parts.wait, risk: parts.risk, extra: parts.extra)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same marks the approval card draws. The command stays unspoken, and nothing is approved.
    private func approvalCardParts() -> (wait: String, risk: String, extra: String) {
        guard let approval = notch.model.approval else { return ("None", "Hidden", "Hidden") }
        let risk = approval.risk == .high ? "Danger" : "Plain"
        let clock = approval.deadline != nil
        let chat = approval.trustChat != nil && approval.detail?.hasOwnActions != true
        let extra: String
        switch (clock, chat) {
        case (false, false): extra = "Buttons"
        case (true, false): extra = "Clock"
        case (false, true): extra = "Chat"
        case (true, true): extra = "Both"
        }
        return ("Waiting", risk, extra)
    }

    private func approvalCardLine() -> String {
        let parts = approvalCardParts()
        return ApprovalCardAsk.line(wait: parts.wait, risk: parts.risk, extra: parts.extra)
    }

    /// The world clock day marks, or a spoken "is a world clock city a day ahead", say the day shift.
    func sayZoneDay() {
        presentZoneDay(speak: true)
    }

    func answerZoneDay(speak: Bool) -> TurnResult {
        presentZoneDay(speak: speak)
        return TurnResult(spoken: zoneDayLine())
    }

    private func presentZoneDay(speak: Bool) {
        let parts = zoneDayParts()
        let line = ZoneDayAsk.line(see: parts.see, rows: parts.rows, shift: parts.shift)
        let plan = ZoneDayDraw.plan(see: parts.see, rows: parts.rows, shift: parts.shift)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same day marks the world clock card prints. Names and clock times stay unspoken.
    private func zoneDayParts() -> (see: String, rows: String, shift: String) {
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        guard HomeSlots(stored).kinds.contains(.worldClock) else { return ("Off", "Hidden", "Hidden") }
        let zones = Array(WorldClockZones.parse(SettingsStore.shared.string("home.worldClock.zones")).prefix(ZoneDayAsk.shown))
        guard (1...ZoneDayAsk.shown).contains(zones.count) else { return ("On", "0", "Same") }
        let now = Date()
        var ahead = 0
        var behind = 0
        for zone in zones {
            switch WorldClockZones.dayOffset(zone, now: now) {
            case "+1": ahead += 1
            case "-1": behind += 1
            default: break
            }
        }
        let shift: String
        if ahead > 0, behind > 0 { shift = "Mixed" }
        else if ahead > 0 { shift = "Ahead" }
        else if behind > 0 { shift = "Behind" }
        else { shift = "Same" }
        return ("On", String(zones.count), shift)
    }

    private func zoneDayLine() -> String {
        let parts = zoneDayParts()
        return ZoneDayAsk.line(see: parts.see, rows: parts.rows, shift: parts.shift)
    }

    /// The calendar add line, or a spoken "what does the calendar add note say", says the note kind.
    func sayCalendarAdd() {
        presentCalendarAdd(speak: true)
    }

    func answerCalendarAdd(speak: Bool) -> TurnResult {
        presentCalendarAdd(speak: speak)
        return TurnResult(spoken: calendarAddLine())
    }

    private func presentCalendarAdd(speak: Bool) {
        let parts = calendarAddParts()
        let line = CalendarAddAsk.line(field: parts.field, note: parts.note)
        let plan = CalendarAddDraw.plan(field: parts.field, note: parts.note)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same line and note the add bar draws. The words stay unspoken, and nothing is added.
    private func calendarAddParts() -> (field: String, note: String) {
        guard let bar = notch.topBar else { return ("Gone", "None") }
        let typed = !bar.quickAddText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let field = typed ? "Typed" : "Empty"
        guard let raw = bar.quickAddNote?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return (field, "None")
        }
        if raw.hasPrefix("Say what and when") { return (field, "Guide") }
        if raw.hasPrefix("Calendar access is off") { return (field, "Access") }
        if raw.hasPrefix("Added ") { return (field, "Added") }
        return (field, "Problem")
    }

    private func calendarAddLine() -> String {
        let parts = calendarAddParts()
        return CalendarAddAsk.line(field: parts.field, note: parts.note)
    }

    /// The to-do notices, or a spoken "is there a to-do warning", say the banners and where the list is kept.
    func sayTodoNotice() {
        presentTodoNotice(speak: true)
    }

    func answerTodoNotice(speak: Bool) -> TurnResult {
        presentTodoNotice(speak: speak)
        return TurnResult(spoken: todoNoticeLine())
    }

    private func presentTodoNotice(speak: Bool) {
        let parts = todoNoticeParts()
        let line = TodoNoticeAsk.line(hear: parts.hear, warn: parts.warn, keep: parts.keep)
        let plan = TodoNoticeDraw.plan(hear: parts.hear, warn: parts.warn, keep: parts.keep)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same banners and footer the to-do page draws. The words stay unspoken, and nothing is added.
    private func todoNoticeParts() -> (hear: String, warn: String, keep: String) {
        let todo = TodoController.shared
        let hear = Self.filled(todo.voiceError) ? "Problem" : "Clear"
        let warn = Self.filled(todo.warning) ? "Problem" : "Clear"
        let keep: String
        if Self.filled(todo.noteName) {
            keep = "Note"
        } else if todo.connection?.access == .readOnly {
            keep = "Locked"
        } else {
            keep = "Mac"
        }
        return (hear, warn, keep)
    }

    private static func filled(_ text: String?) -> Bool {
        guard let text else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func todoNoticeLine() -> String {
        let parts = todoNoticeParts()
        return TodoNoticeAsk.line(hear: parts.hear, warn: parts.warn, keep: parts.keep)
    }

    /// The Scribe stage, or a spoken "what stage is scribe on", says the stage and the clock.
    func sayScribeStage() {
        presentScribeStage(speak: true)
    }

    func answerScribeStage(speak: Bool) -> TurnResult {
        presentScribeStage(speak: speak)
        return TurnResult(spoken: scribeStageLine())
    }

    private func presentScribeStage(speak: Bool) {
        let parts = scribeStageParts()
        let line = ScribeStageAsk.line(stage: parts.stage, clock: parts.clock)
        let plan = ScribeStageDraw.plan(stage: parts.stage, clock: parts.clock)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same stage the Scribe page draws. The transcript stays unspoken, and nothing is started.
    private func scribeStageParts() -> (stage: String, clock: String) {
        let scribe = ScribeController.shared
        switch scribe.presentation(at: Date(), reduceMotion: true) {
        case .idle:
            return scribe.openedRecap == nil ? ("Ready", "Hidden") : ("Notes", "Hidden")
        case .connecting:
            return ("Connecting", "Hidden")
        case .recording:
            return scribe.discardRequested ? ("Recording", "Hidden") : ("Recording", "On")
        case .confirmingEnd:
            return ("Ending", "On")
        case .writing:
            return ("Writing", "On")
        case .revealing, .complete:
            return ("Notes", "Hidden")
        case .failed:
            return ("Failed", "Hidden")
        }
    }

    private func scribeStageLine() -> String {
        let parts = scribeStageParts()
        return ScribeStageAsk.line(stage: parts.stage, clock: parts.clock)
    }

    /// The closed wings, or a spoken "what are the closed wings showing", say the live kind.
    func sayClosedWings() {
        presentClosedWings(speak: true)
    }

    func answerClosedWings(speak: Bool) -> TurnResult {
        presentClosedWings(speak: speak)
        return TurnResult(spoken: closedWingLine())
    }

    private func presentClosedWings(speak: Bool) {
        let parts = closedWingParts()
        let line = ClosedWingAsk.line(see: parts.see, kind: parts.kind, mate: parts.mate)
        let plan = ClosedWingDraw.plan(see: parts.see, kind: parts.kind, mate: parts.mate)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same kind the closed wings draw. Titles stay unspoken, and nothing is stopped.
    private func closedWingParts() -> (see: String, kind: String, mate: String) {
        guard let bar = notch.topBar else { return ("Off", "Hidden", "Hidden") }
        switch ClosedWings.kind(of: bar) {
        case .none:
            return ("Off", "Hidden", "Hidden")
        case .recordly:
            return ("On", "Recordly", ScribeController.shared.isRecording ? "Both" : "Solo")
        case .scribe:
            return ("On", "Scribe", "Solo")
        case .recordingFeedback:
            return ("On", "Feedback", "Solo")
        case .actionReceipt:
            return ("On", "Receipt", "Solo")
        case .cue:
            return ("On", "Cue", "Solo")
        case .dictation:
            return ("On", "Dictation", "Solo")
        case .avatar:
            return ("On", "Avatar", "Solo")
        case .focus:
            return ("On", "Focus", "Solo")
        case .music:
            return ("On", "Music", "Solo")
        }
    }

    private func closedWingLine() -> String {
        let parts = closedWingParts()
        return ClosedWingAsk.line(see: parts.see, kind: parts.kind, mate: parts.mate)
    }

    /// Recordly's notices, or a spoken "does recordly have a notice", say the permission and the notice.
    func sayRecordlyBanner() {
        presentRecordlyBanner(speak: true)
    }

    func answerRecordlyBanner(speak: Bool) -> TurnResult {
        presentRecordlyBanner(speak: speak)
        return TurnResult(spoken: recordlyBannerLine())
    }

    private func presentRecordlyBanner(speak: Bool) {
        let parts = recordlyBannerParts()
        let line = RecordlyBannerAsk.line(permit: parts.permit, note: parts.note)
        let plan = RecordlyBannerDraw.plan(permit: parts.permit, note: parts.note)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same permission and notice line Recordly draws. The words stay unspoken, and nothing is retried.
    private func recordlyBannerParts() -> (permit: String, note: String) {
        let recordly = RecordlyController.shared
        let permit = recordly.screenRecordingGranted ? "On" : "Off"
        let note: String
        if recordly.failureReason != nil {
            note = "Retry"
        } else if recordly.displayNotice != nil || recordly.actionNotice != nil || recordly.selectionNotice != nil {
            note = "Notice"
        } else {
            note = "None"
        }
        return (permit, note)
    }

    private func recordlyBannerLine() -> String {
        let parts = recordlyBannerParts()
        return RecordlyBannerAsk.line(permit: parts.permit, note: parts.note)
    }

    /// The shelf drop well, or a spoken "is a file over the shelf", says whether the shelf is holding files.
    func sayShelfDrop() {
        presentShelfDrop(speak: true)
    }

    func answerShelfDrop(speak: Bool) -> TurnResult {
        presentShelfDrop(speak: speak)
        return TurnResult(spoken: shelfDropLine())
    }

    private func presentShelfDrop(speak: Bool) {
        let parts = shelfDropParts()
        let line = ShelfDropAsk.line(aim: parts.aim, hold: parts.hold)
        let plan = ShelfDropDraw.plan(aim: parts.aim, hold: parts.hold)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same well the shelf page draws. Names stay unspoken, and nothing is added.
    private func shelfDropParts() -> (aim: String, hold: String) {
        guard let bar = notch.topBar else { return ("Gone", "Empty") }
        return (bar.shelfTargeted ? "Hot" : "Rest", bar.shelf.isEmpty ? "Empty" : "Holding")
    }

    private func shelfDropLine() -> String {
        let parts = shelfDropParts()
        return ShelfDropAsk.line(aim: parts.aim, hold: parts.hold)
    }

    /// The chat line, or a spoken "is send ready on the chat line", says whether Send or Stop is on.
    func sayChatLine() {
        presentChatLine(speak: true)
    }

    func answerChatLine(speak: Bool) -> TurnResult {
        presentChatLine(speak: speak)
        return TurnResult(spoken: chatLineLine())
    }

    private func presentChatLine(speak: Bool) {
        let parts = chatLineParts()
        let line = ChatLineAsk.line(field: parts.field, hold: parts.hold, button: parts.button)
        let plan = ChatLineDraw.plan(field: parts.field, hold: parts.hold, button: parts.button)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same line the chat composer draws. The words stay unspoken, and nothing is sent.
    private func chatLineParts() -> (field: String, hold: String, button: String) {
        let chat = ChatModel.shared
        let typed = !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let field = typed ? "Typed" : "Empty"
        let hold = chat.busyElsewhere ? "Busy" : "Free"
        let button: String
        if chat.isSendingHere {
            button = "Stop"
        } else if typed, !chat.busyElsewhere {
            button = "Ready"
        } else {
            button = "Dim"
        }
        return (field, hold, button)
    }

    private func chatLineLine() -> String {
        let parts = chatLineParts()
        return ChatLineAsk.line(field: parts.field, hold: parts.hold, button: parts.button)
    }

    /// The tab row, or a spoken "does the tab row fit", says how many tabs are switched on.
    func sayTabRow() {
        presentTabRow(speak: true)
    }

    func answerTabRow(speak: Bool) -> TurnResult {
        presentTabRow(speak: speak)
        return TurnResult(spoken: tabRowLine())
    }

    private func presentTabRow(speak: Bool) {
        let parts = tabRowParts()
        let line = TabRowAsk.line(count: parts.count, fit: parts.fit)
        let plan = TabRowDraw.plan(count: parts.count, fit: parts.fit)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same tabs the notch row draws. Names stay unspoken, and nothing is switched.
    private func tabRowParts() -> (count: String, fit: String) {
        let count = notch.topBar?.layout.tabs.count ?? TopBarLayout.decode(
            UserDefaults.standard.string(forKey: "topBar.tabs"),
            known: UserDefaults.standard.string(forKey: "topBar.tabs.known")
        ).tabs.count
        guard count <= 99 else { return ("100", "Some") }
        if count == 0 { return ("0", "None") }
        return (String(count), count <= TabRowAsk.shown ? "All" : "Some")
    }

    private func tabRowLine() -> String {
        let parts = tabRowParts()
        return TabRowAsk.line(count: parts.count, fit: parts.fit)
    }

    /// The dictation chip, or a spoken "is the dictation chip a rewrite", says built-in or custom.
    func sayDictationChip() {
        presentDictationChip(speak: true)
    }

    func answerDictationChip(speak: Bool) -> TurnResult {
        presentDictationChip(speak: speak)
        return TurnResult(spoken: dictationChipLine())
    }

    private func presentDictationChip(speak: Bool) {
        let parts = dictationChipParts()
        let line = DictationChipAsk.line(kind: parts.kind, work: parts.work)
        let plan = DictationChipDraw.plan(kind: parts.kind, work: parts.work)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same chip the dictation page draws. The name and the instructions stay unspoken.
    private func dictationChipParts() -> (kind: String, work: String) {
        guard let bar = notch.topBar,
              let mode = bar.dictationModes.first(where: { $0.key == bar.selectedModeKey }) else {
            return ("Missing", "Plain")
        }
        let built = DictationMode.builtIns.contains { $0.key == mode.key }
        return (built ? "Built" : "Custom", mode.usesAI ? "Rewrite" : "Plain")
    }

    private func dictationChipLine() -> String {
        let parts = dictationChipParts()
        return DictationChipAsk.line(kind: parts.kind, work: parts.work)
    }

    /// The waves hint, or a spoken "what does the waves page hint say", says the overlay and the Allow button.
    func sayWavesHint() {
        presentWavesHint(speak: true)
    }

    func answerWavesHint(speak: Bool) -> TurnResult {
        presentWavesHint(speak: speak)
        return TurnResult(spoken: wavesHintLine())
    }

    private func presentWavesHint(speak: Bool) {
        let parts = wavesHintParts()
        let line = WavesHintAsk.line(hint: parts.hint, button: parts.button)
        let plan = WavesHintDraw.plan(hint: parts.hint, button: parts.button)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same hint the waves page draws. The song stays unspoken, and the spectrum is not started.
    private func wavesHintParts() -> (hint: String, button: String) {
        let service = AudioSpectrumService.shared
        switch service.permission {
        case .refused:
            return ("Off", "Shown")
        case .notAsked:
            return ("Wait", "Hidden")
        case .allowed:
            return service.overall < 0.02 ? ("Quiet", "Hidden") : ("Move", "Hidden")
        }
    }

    private func wavesHintLine() -> String {
        let parts = wavesHintParts()
        return WavesHintAsk.line(hint: parts.hint, button: parts.button)
    }

    /// The Recordly chips, or a spoken "what does the system audio chip say", say the chip row.
    func sayRecordlyChips() {
        presentRecordlyChips(speak: true)
    }

    func answerRecordlyChips(speak: Bool) -> TurnResult {
        presentRecordlyChips(speak: speak)
        return TurnResult(spoken: recordlyChipLine())
    }

    private func presentRecordlyChips(speak: Bool) {
        let parts = recordlyChipParts()
        let line = RecordlyChipAsk.line(sound: parts.sound, zoom: parts.zoom)
        let plan = RecordlyChipDraw.plan(sound: parts.sound, zoom: parts.zoom)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same chip states the Recordly page draws. Nothing is toggled.
    private func recordlyChipParts() -> (sound: String, zoom: String) {
        let recordly = RecordlyController.shared
        let sound = RecordlySourceChipState.resolve(
            on: recordly.audio.systemAudio,
            available: true,
            needsPermission: !recordly.screenRecordingGranted)
        let zoom = RecordlySourceChipState.resolve(
            on: recordly.exportSettings.followCursor,
            available: true,
            needsPermission: false)
        return (Self.recordlyChipWord(sound), Self.recordlyChipWord(zoom))
    }

    private static func recordlyChipWord(_ state: RecordlySourceChipState) -> String {
        switch state {
        case .on: "On"
        case .off: "Off"
        case .needsPermission: "Locked"
        case .unavailable: "Soon"
        }
    }

    private func recordlyChipLine() -> String {
        let parts = recordlyChipParts()
        return RecordlyChipAsk.line(sound: parts.sound, zoom: parts.zoom)
    }

    /// The Polyglot banners, or a spoken "does polyglot need a language pack", say the pack and the notice.
    func sayPolyglotBanner() {
        presentPolyglotBanner(speak: true)
    }

    func answerPolyglotBanner(speak: Bool) -> TurnResult {
        presentPolyglotBanner(speak: speak)
        return TurnResult(spoken: polyglotBannerLine())
    }

    private func presentPolyglotBanner(speak: Bool) {
        let parts = polyglotBannerParts()
        let line = PolyglotBannerAsk.line(pack: parts.pack, note: parts.note)
        let plan = PolyglotBannerDraw.plan(pack: parts.pack, note: parts.note)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same banners the Polyglot page draws. The words stay unspoken, and nothing is downloaded.
    private func polyglotBannerParts() -> (pack: String, note: String) {
        let polyglot = PolyglotController.shared
        let pack: String
        if polyglot.packNeeded != nil {
            pack = polyglot.isDownloadingPack ? "Loading" : "Needed"
        } else {
            pack = "Clear"
        }
        let note: String
        if polyglot.notice == nil {
            note = "None"
        } else if polyglot.permissionPane == nil {
            note = "Plain"
        } else {
            note = "Settings"
        }
        return (pack, note)
    }

    private func polyglotBannerLine() -> String {
        let parts = polyglotBannerParts()
        return PolyglotBannerAsk.line(pack: parts.pack, note: parts.note)
    }

    /// The keep-awake menu, or a spoken "which keep awake chip is on", says the menu.
    func sayAwakeMenu() {
        presentAwakeMenu(speak: true)
    }

    func answerAwakeMenu(speak: Bool) -> TurnResult {
        presentAwakeMenu(speak: speak)
        return TurnResult(spoken: awakeMenuLine())
    }

    private func presentAwakeMenu(speak: Bool) {
        let parts = awakeMenuParts()
        let line = AwakeMenuAsk.line(see: parts.see, form: parts.form, pick: parts.pick)
        let plan = AwakeMenuDraw.plan(see: parts.see, form: parts.form, pick: parts.pick)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same menu the Insomnia page draws. Nothing is started, and the clock digits stay unspoken.
    private func awakeMenuParts() -> (see: String, form: String, pick: String) {
        let insomnia = InsomniaController.shared
        if insomnia.session.isActive { return ("Live", "Hidden", "Hidden") }
        switch insomnia.entryMode {
        case .until:
            let pick = InsomniaDuration.parseClock(insomnia.untilText) == nil ? "Blank" : "Clock"
            return ("Menu", "Until", pick)
        case .length:
            return ("Menu", "For", Self.awakeMenuPick(insomnia.duration))
        }
    }

    private static func awakeMenuPick(_ duration: InsomniaDuration) -> String {
        if duration.indefinite { return "Open" }
        switch duration.totalMinutes {
        case 30: return "Half"
        case 60: return "Hour"
        case 120: return "Two"
        case 240: return "Four"
        case 480: return "Eight"
        default: return "Custom"
        }
    }

    private func awakeMenuLine() -> String {
        let parts = awakeMenuParts()
        return AwakeMenuAsk.line(see: parts.see, form: parts.form, pick: parts.pick)
    }

    /// The chat link, or a spoken "does this chat have a visual explanation", says the tie and the warning.
    func sayChatLink() {
        presentChatLink(speak: true)
    }

    func answerChatLink(speak: Bool) -> TurnResult {
        presentChatLink(speak: speak)
        return TurnResult(spoken: chatLinkLine())
    }

    private func presentChatLink(speak: Bool) {
        let parts = chatLinkParts()
        let line = ChatLinkAsk.line(tie: parts.tie, warn: parts.warn)
        let plan = ChatLinkDraw.plan(tie: parts.tie, warn: parts.warn)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same link the chat window draws. The warning words stay unspoken, and nothing is saved.
    private func chatLinkParts() -> (tie: String, warn: String) {
        let chat = ChatModel.shared
        let tie = chat.current.visualExplanationID == nil ? "Plain" : "Linked"
        let warn: String
        if chat.hasUnsavedVisualLinks {
            warn = "Unsaved"
        } else if chat.visualStoreError != nil {
            warn = "Gone"
        } else {
            warn = "Clear"
        }
        return (tie, warn)
    }

    private func chatLinkLine() -> String {
        let parts = chatLinkParts()
        return ChatLinkAsk.line(tie: parts.tie, warn: parts.warn)
    }

    /// The tiling access row, or a spoken "is accessibility on for tiling", says the row.
    func sayTilingAccess() {
        presentTilingAccess(speak: true)
    }

    func answerTilingAccess(speak: Bool) -> TurnResult {
        presentTilingAccess(speak: speak)
        return TurnResult(spoken: tilingAccessLine())
    }

    private func presentTilingAccess(speak: Bool) {
        let parts = tilingAccessParts()
        let line = TilingAccessAsk.line(permit: parts.permit, note: parts.note, door: parts.door)
        let plan = TilingAccessDraw.plan(permit: parts.permit, note: parts.note, door: parts.door)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same row the Tiling page draws. The note words stay unspoken, and Permissions is not opened.
    private func tilingAccessParts() -> (permit: String, note: String, door: String) {
        let tiling = TilingController.shared
        let permit = tiling.accessibilityOn ? "On" : "Off"
        let note = tiling.keyClashNote == nil ? "None" : "Clash"
        let door = tiling.accessibilityOn ? "Hidden" : "Shown"
        return (permit, note, door)
    }

    private func tilingAccessLine() -> String {
        let parts = tilingAccessParts()
        return TilingAccessAsk.line(permit: parts.permit, note: parts.note, door: parts.door)
    }

    /// The live Scribe lines, or a spoken "is the scribe microphone line clear", say those lines.
    func sayScribeLine() {
        presentScribeLine(speak: true)
    }

    func answerScribeLine(speak: Bool) -> TurnResult {
        presentScribeLine(speak: speak)
        return TurnResult(spoken: scribeLineLine())
    }

    private func presentScribeLine(speak: Bool) {
        let parts = scribeLineParts()
        let line = ScribeLineAsk.line(see: parts.see, hear: parts.hear, sound: parts.sound, write: parts.write)
        let plan = ScribeLineDraw.plan(see: parts.see, hear: parts.hear, sound: parts.sound, write: parts.write)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same lines the recording page draws. The warning words stay unspoken.
    private func scribeLineParts() -> (see: String, hear: String, sound: String, write: String) {
        let scribe = ScribeController.shared
        guard case .recording = scribe.presentation(at: Date(), reduceMotion: true) else {
            return ("Away", "Hidden", "Hidden", "Hidden")
        }
        let hear: String
        if scribe.microphoneNote == nil {
            hear = "Clear"
        } else if scribe.micMute == .unknown {
            hear = "Unknown"
        } else {
            hear = "Shared"
        }
        let sound = scribe.systemAudioStalled ? "Stalled" : "Clear"
        let write = scribe.transcriptionIssue == nil ? "Clear" : "Problem"
        return ("Live", hear, sound, write)
    }

    private func scribeLineLine() -> String {
        let parts = scribeLineParts()
        return ScribeLineAsk.line(see: parts.see, hear: parts.hear, sound: parts.sound, write: parts.write)
    }

    /// The keep-awake status, or a spoken "is the mac on power for keep awake", says the battery and the ending.
    func sayAwakeStatus() {
        presentAwakeStatus(speak: true)
    }

    func answerAwakeStatus(speak: Bool) -> TurnResult {
        presentAwakeStatus(speak: speak)
        return TurnResult(spoken: awakeStatusLine())
    }

    private func presentAwakeStatus(speak: Bool) {
        let parts = awakeStatusParts()
        let line = AwakeStatusAsk.line(power: parts.power, level: parts.level, end: parts.end)
        let plan = AwakeStatusDraw.plan(power: parts.power, level: parts.level, end: parts.end)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same battery and ending the status rows draw. Nothing is started.
    private func awakeStatusParts() -> (power: String, level: String, end: String) {
        let insomnia = InsomniaController.shared
        let reading = PowerMonitor.shared.power
        let power: String
        let level: String
        if let percent = reading.batteryPercent {
            if reading.isCharging { power = "Charging" }
            else if reading.onBattery { power = "Battery" }
            else { power = "Plugged" }
            level = (0...100).contains(percent) ? String(percent) : "Bad"
        } else {
            power = "Mains"
            level = "None"
        }
        let end: String
        if let reason = insomnia.session.lastEnd {
            switch reason {
            case .timeUp: end = "Time"
            case .tooHot: end = "Hot"
            case .lowBattery: end = "Low"
            }
        } else if insomnia.isRunning {
            end = "Running"
        } else {
            end = "None"
        }
        return (power, level, end)
    }

    private func awakeStatusLine() -> String {
        let parts = awakeStatusParts()
        return AwakeStatusAsk.line(power: parts.power, level: parts.level, end: parts.end)
    }

    /// The routine schedule, or a spoken "when do routines run", says the days and the time of day.
    func sayRoutineWhen() {
        presentRoutineWhen(speak: true)
    }

    func answerRoutineWhen(speak: Bool) -> TurnResult {
        presentRoutineWhen(speak: speak)
        return TurnResult(spoken: routineWhenLine())
    }

    private func presentRoutineWhen(speak: Bool) {
        let parts = routineWhenParts()
        let line = RoutineWhenAsk.line(days: parts.days, when: parts.when)
        let plan = RoutineWhenDraw.plan(days: parts.days, when: parts.when)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The schedules already saved. An unreadable file stays unread. Names and clock times stay unspoken.
    private func routineWhenParts() -> (days: String, when: String) {
        let checked = RoutineStore.standard.loadChecked()
        guard !checked.unreadable else { return ("Unread", "Hidden") }
        let routines = checked.contents.routines
        guard !routines.isEmpty else { return ("Empty", "Hidden") }
        guard routines.allSatisfy({ (0...23).contains($0.schedule.hour) }) else { return ("Bad", "Hidden") }
        let days: String
        if routines.allSatisfy({ $0.schedule.days == .daily }) {
            days = "Daily"
        } else if routines.allSatisfy({ $0.schedule.days == .weekdays }) {
            days = "Week"
        } else {
            days = "Mixed"
        }
        let bands = Set(routines.map { Self.routineWhenBand($0.schedule.hour) })
        let when = bands.count == 1 ? (bands.first ?? "Split") : "Split"
        return (days, when)
    }

    private static func routineWhenBand(_ hour: Int) -> String {
        if hour < 12 { return "Morning" }
        if hour < 17 { return "Afternoon" }
        return "Evening"
    }

    private func routineWhenLine() -> String {
        let parts = routineWhenParts()
        return RoutineWhenAsk.line(days: parts.days, when: parts.when)
    }

    /// The Memory banners, or a spoken "could memory settings be read", say the banners.
    func sayMemoryBanner() {
        presentMemoryBanner(speak: true)
    }

    func answerMemoryBanner(speak: Bool) -> TurnResult {
        presentMemoryBanner(speak: speak)
        return TurnResult(spoken: memoryBannerLine())
    }

    private func presentMemoryBanner(speak: Bool) {
        let parts = memoryBannerParts()
        let line = MemoryBannerAsk.line(file: parts.file, hold: parts.hold, pages: parts.pages)
        let plan = MemoryBannerDraw.plan(file: parts.file, hold: parts.hold, pages: parts.pages)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same banners Memory draws from its files. The warning words stay unspoken, and nothing is reset.
    private func memoryBannerParts() -> (file: String, hold: String, pages: String) {
        let recovered = WikiStore.standard.loadStateRecovering()
        let loaded = WikiStore.standard.loadPages()
        let pages = loaded.failures.isEmpty ? "Clear" : "Issue"
        if recovered.error != nil { return ("Unread", "Hidden", pages) }
        let hold = recovered.state.learningPaused ? "Paused" : "On"
        return ("Clear", hold, pages)
    }

    private func memoryBannerLine() -> String {
        let parts = memoryBannerParts()
        return MemoryBannerAsk.line(file: parts.file, hold: parts.hold, pages: parts.pages)
    }

    /// The saved equaliser shapes, or a spoken "which equaliser preset is saved", say the shapes.
    func sayBandShape() {
        presentBandShape(speak: true)
    }

    func answerBandShape(speak: Bool) -> TurnResult {
        presentBandShape(speak: speak)
        return TurnResult(spoken: bandShapeLine())
    }

    private func presentBandShape(speak: Bool) {
        let parts = bandShapeParts()
        let line = BandShapeAsk.line(book: parts.book, face: parts.face, loud: parts.loud)
        let plan = BandShapeDraw.plan(book: parts.book, face: parts.face, loud: parts.loud)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved book. Reading it does not start a tap, and app names stay unspoken.
    private func bandShapeParts() -> (book: String, face: String, loud: String) {
        let decoded = AppSoundBook.decode(UserDefaults.standard.data(forKey: AppSoundBook.storageKey))
        if decoded.failed { return ("Unread", "Hidden", "Hidden") }
        let apps = Array(decoded.book.apps.values)
        guard !apps.isEmpty else { return ("Empty", "Hidden", "Hidden") }
        let faces = Set(apps.map { Self.bandShapeFace($0) })
        let face = faces.count == 1 ? (faces.first ?? "Mixed") : "Mixed"
        let full = apps.map { abs($0.clamped().volume - 1) <= 0.001 }
        let loud: String
        if full.allSatisfy({ $0 }) { loud = "Full" }
        else if full.allSatisfy({ !$0 }) { loud = "Cut" }
        else { loud = "Split" }
        return ("Ready", face, loud)
    }

    private static func bandShapeFace(_ settings: AppSoundSettings) -> String {
        switch EqualiserPreset.matching(settings.clamped().gainsDB) {
        case .flat: "Flat"
        case .moreBass: "Bass"
        case .lessBass: "LessBass"
        case .moreTreble: "Treble"
        case .lessTreble: "LessTreble"
        case .clearVoice: "Voice"
        case .fullerSound: "Fuller"
        case .smallSpeakers: "Small"
        case nil: "Custom"
        }
    }

    private func bandShapeLine() -> String {
        let parts = bandShapeParts()
        return BandShapeAsk.line(book: parts.book, face: parts.face, loud: parts.loud)
    }

    /// The Continuity buttons, or a spoken "what does the continuity button say", say the button row.
    func sayContinuityButtons() {
        presentContinuityButtons(speak: true)
    }

    func answerContinuityButtons(speak: Bool) -> TurnResult {
        presentContinuityButtons(speak: speak)
        return TurnResult(spoken: continuityButtonLine())
    }

    private func presentContinuityButtons(speak: Bool) {
        let parts = continuityButtonParts()
        let line = ContinuityButtonAsk.line(app: parts.app, hold: parts.hold, home: parts.home)
        let plan = ContinuityButtonDraw.plan(app: parts.app, hold: parts.hold, home: parts.home)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same buttons the Continuity page draws. Nothing is started, and machine names stay unspoken.
    private func continuityButtonParts() -> (app: String, hold: String, home: String) {
        let status = BeamerModel.shared.status
        switch status.availability {
        case .notInstalled:
            return ("Missing", "Hidden", "Hidden")
        case .notRunning:
            return ("Stopped", "Hidden", "Hidden")
        case .needsPermission:
            return ("Access", "Hidden", "Hidden")
        case .ready:
            let hold = status.paused == true ? "Resume" : "Pause"
            let home = status.isCrossed ? "Shown" : "Hidden"
            return ("Ready", hold, home)
        }
    }

    private func continuityButtonLine() -> String {
        let parts = continuityButtonParts()
        return ContinuityButtonAsk.line(app: parts.app, hold: parts.hold, home: parts.home)
    }

    /// The saved clip, or a spoken "how many zoom regions are on the saved clip", says the clip.
    func sayRecordlyClip() {
        presentRecordlyClip(speak: true)
    }

    func answerRecordlyClip(speak: Bool) -> TurnResult {
        presentRecordlyClip(speak: speak)
        return TurnResult(spoken: recordlyClipLine())
    }

    private func presentRecordlyClip(speak: Bool) {
        let parts = recordlyClipParts()
        let line = RecordlyClipAsk.line(see: parts.see, zoom: parts.zoom, note: parts.note)
        let plan = RecordlyClipDraw.plan(see: parts.see, zoom: parts.zoom, note: parts.note)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same clip the editor draws. The warning words and the file name stay unspoken.
    private func recordlyClipParts() -> (see: String, zoom: String, note: String) {
        let recordly = RecordlyController.shared
        guard case .editor = recordly.phase else { return ("Away", "Hidden", "Hidden") }
        let zoom: String
        if let project = recordly.project {
            let count = project.zoomRegions.count
            if count == 0 { zoom = "None" }
            else if (1...99).contains(count) { zoom = String(count) }
            else { zoom = "100" }
        } else {
            zoom = "Missing"
        }
        let save = recordly.checkpointWarning != nil
        let recover = recordly.recoveryNotice != nil
        let note: String
        switch (save, recover) {
        case (true, true): note = "Both"
        case (true, false): note = "Save"
        case (false, true): note = "Recover"
        case (false, false): note = "None"
        }
        return ("Here", zoom, note)
    }

    private func recordlyClipLine() -> String {
        let parts = recordlyClipParts()
        return RecordlyClipAsk.line(see: parts.see, zoom: parts.zoom, note: parts.note)
    }

    /// The clipboard page, or a spoken "does the clipboard page say it is empty", says the page.
    func sayClipboardPage() {
        presentClipboardPage(speak: true)
    }

    func answerClipboardPage(speak: Bool) -> TurnResult {
        presentClipboardPage(speak: speak)
        return TurnResult(spoken: clipboardPageLine())
    }

    private func presentClipboardPage(speak: Bool) {
        let parts = clipboardPageParts()
        let line = ClipboardPageAsk.line(store: parts.store, list: parts.list, clear: parts.clear)
        let plan = ClipboardPageDraw.plan(store: parts.store, list: parts.list, clear: parts.clear)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same empty page or visible list the clipboard draws. Nothing is copied or cleared.
    private func clipboardPageParts() -> (store: String, list: String, clear: String) {
        guard let bar = notch.topBar else { return ("Missing", "Hidden", "Hidden") }
        let entries = bar.clipboard.entries
        if entries.isEmpty { return ("Empty", "Hidden", "Hidden") }
        let found = Set(bar.clipboard.search(ClipboardSearchState.shared.query).map(\.id))
        let visible = entries.filter { bar.clipboardFilter.includes($0) && found.contains($0.id) }
        return ("Holding", visible.isEmpty ? "Narrow" : "Full", "Shown")
    }

    private func clipboardPageLine() -> String {
        let parts = clipboardPageParts()
        return ClipboardPageAsk.line(store: parts.store, list: parts.list, clear: parts.clear)
    }

    /// The volume mark, or a spoken "is the volume mark on the bar", says the mark.
    func sayVolumeMark() {
        presentVolumeMark(speak: true)
    }

    func answerVolumeMark(speak: Bool) -> TurnResult {
        presentVolumeMark(speak: speak)
        return TurnResult(spoken: volumeMarkLine())
    }

    private func presentVolumeMark(speak: Bool) {
        let parts = volumeMarkParts()
        let line = VolumeMarkAsk.line(see: parts.see, level: parts.level, mute: parts.mute)
        let plan = VolumeMarkDraw.plan(see: parts.see, level: parts.level, mute: parts.mute)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The mark left on the bar. Reading it does not change the volume.
    private func volumeMarkParts() -> (see: String, level: String, mute: String) {
        guard let light = notch.topBar?.volumeSteady else { return ("Off", "Hidden", "Hidden") }
        let finite = light.level.isFinite ? min(1, max(0, light.level)) : 0
        let percent = Int((finite * 100).rounded())
        guard (0...100).contains(percent) else { return ("Bad", "Hidden", "Hidden") }
        let mute = (light.muted || percent == 0) ? "Quiet" : "Loud"
        return ("On", String(percent), mute)
    }

    private func volumeMarkLine() -> String {
        let parts = volumeMarkParts()
        return VolumeMarkAsk.line(see: parts.see, level: parts.level, mute: parts.mute)
    }

    /// The prompter button, or a spoken "what does the prompter button say", says the button.
    func sayPrompterPlay() {
        presentPrompterPlay(speak: true)
    }

    func answerPrompterPlay(speak: Bool) -> TurnResult {
        presentPrompterPlay(speak: speak)
        return TurnResult(spoken: prompterPlayLine())
    }

    private func presentPrompterPlay(speak: Bool) {
        let parts = prompterPlayParts()
        let line = PrompterPlayAsk.line(see: parts.see, button: parts.button, count: parts.count)
        let plan = PrompterPlayDraw.plan(see: parts.see, button: parts.button, count: parts.count)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The open window's button. A closed window stays closed. Nothing starts rolling.
    private func prompterPlayParts() -> (see: String, button: String, count: String) {
        guard let play = PrompterHub.shared.playButton() else { return ("Closed", "Hidden", "Hidden") }
        let button = play.running ? "Pause" : "Start"
        if play.running, let left = play.countdown, (1...3).contains(left) {
            return ("Open", "Pause", String(left))
        }
        return ("Open", button, "Hidden")
    }

    private func prompterPlayLine() -> String {
        let parts = prompterPlayParts()
        return PrompterPlayAsk.line(see: parts.see, button: parts.button, count: parts.count)
    }

    /// The focus buttons, or a spoken "what does the focus button say", say the button row.
    func sayFocusButtons() {
        presentFocusButtons(speak: true)
    }

    func answerFocusButtons(speak: Bool) -> TurnResult {
        presentFocusButtons(speak: speak)
        return TurnResult(spoken: focusButtonLine())
    }

    private func presentFocusButtons(speak: Bool) {
        let parts = focusButtonParts()
        let line = FocusButtonAsk.line(play: parts.play, stop: parts.stop)
        let plan = FocusButtonDraw.plan(play: parts.play, stop: parts.stop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same buttons the focus page draws. Nothing is started, paused, or stopped.
    private func focusButtonParts() -> (play: String, stop: String) {
        guard let focus = notch.topBar?.focus else { return ("Missing", "Hidden") }
        if focus.phase == .idle { return ("Start", "Hidden") }
        return (focus.isPaused ? "Resume" : "Pause", "Shown")
    }

    private func focusButtonLine() -> String {
        let parts = focusButtonParts()
        return FocusButtonAsk.line(play: parts.play, stop: parts.stop)
    }

    /// Memory review, or a spoken "how many memory pages need review", says the review.
    func sayMemoryReview() {
        presentMemoryReview(speak: true)
    }

    func answerMemoryReview(speak: Bool) -> TurnResult {
        presentMemoryReview(speak: speak)
        return TurnResult(spoken: memoryReviewLine())
    }

    private func presentMemoryReview(speak: Bool) {
        let parts = memoryReviewParts()
        let line = MemoryReviewAsk.line(file: parts.file, wait: parts.wait, share: parts.share)
        let plan = MemoryReviewDraw.plan(file: parts.file, wait: parts.wait, share: parts.share)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The saved pages. An unreadable folder stays unread. Titles stay unspoken, and nothing is exported.
    private func memoryReviewParts() -> (file: String, wait: String, share: String) {
        let loaded = WikiStore.standard.loadPages()
        guard loaded.failures.isEmpty else { return ("Unread", "Hidden", "Hidden") }
        let waiting = loaded.pages.filter(\.needsReview).count
        let shared = loaded.pages.filter { $0.scope == .global }.count
        guard (0...999).contains(waiting), (0...999).contains(shared) else { return ("Clear", "1000", "0") }
        return ("Clear", String(waiting), String(shared))
    }

    private func memoryReviewLine() -> String {
        let parts = memoryReviewParts()
        return MemoryReviewAsk.line(file: parts.file, wait: parts.wait, share: parts.share)
    }

    /// The notifications buttons, or a spoken "what does the notifications button say", say the button row.
    func sayAlertButtons() {
        presentAlertButtons(speak: true)
    }

    func answerAlertButtons(speak: Bool) -> TurnResult {
        presentAlertButtons(speak: speak)
        return TurnResult(spoken: alertButtonLine())
    }

    private func presentAlertButtons(speak: Bool) {
        let parts = alertButtonParts()
        let line = AlertButtonAsk.line(page: parts.page, act: parts.act, extra: parts.extra)
        let plan = AlertButtonDraw.plan(page: parts.page, act: parts.act, extra: parts.extra)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same buttons the notifications page draws. Nothing is refreshed, opened, or cleared.
    private func alertButtonParts() -> (page: String, act: String, extra: String) {
        let alerts = NotificationsController.shared
        if !alerts.enabled { return ("Off", "Show", "Hidden") }
        if alerts.failure == .noAccess { return ("Locked", "Access", "Retry") }
        if alerts.failure != nil, alerts.items.isEmpty { return ("Unread", "None", "Hidden") }
        if alerts.visibleItems.isEmpty { return ("Clear", "None", "Hidden") }
        return ("Listed", "Rows", "ClearAll")
    }

    private func alertButtonLine() -> String {
        let parts = alertButtonParts()
        return AlertButtonAsk.line(page: parts.page, act: parts.act, extra: parts.extra)
    }

    /// The routine engines, or a spoken "which routine engine is saved", say the engines.
    func sayRoutineEngine() {
        presentRoutineEngine(speak: true)
    }

    func answerRoutineEngine(speak: Bool) -> TurnResult {
        presentRoutineEngine(speak: speak)
        return TurnResult(spoken: routineEngineLine())
    }

    private func presentRoutineEngine(speak: Bool) {
        let parts = routineEngineParts()
        let line = RoutineEngineAsk.line(file: parts.file, pick: parts.pick, same: parts.same)
        let plan = RoutineEngineDraw.plan(file: parts.file, pick: parts.pick, same: parts.same)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The engines already saved. An unreadable file stays unread. Names stay unspoken, and nothing is run.
    private func routineEngineParts() -> (file: String, pick: String, same: String) {
        let checked = RoutineStore.standard.loadChecked()
        guard !checked.unreadable else { return ("Unread", "Hidden", "Hidden") }
        let routines = checked.contents.routines
        guard !routines.isEmpty else { return ("Empty", "Hidden", "Hidden") }
        let choices = routines.map(\.engine)
        if choices.allSatisfy(Self.routineEngineIsAuto) { return ("Ready", "Auto", "Hidden") }
        let fixed = choices.compactMap(Self.routineEngineFixed)
        guard fixed.count == choices.count else { return ("Ready", "Mixed", "Several") }
        if fixed.allSatisfy(\.isLocal) { return ("Ready", "Local", "One") }
        if fixed.allSatisfy({ !$0.isLocal }) {
            return ("Ready", "Cloud", Set(fixed).count == 1 ? "One" : "Several")
        }
        return ("Ready", "Mixed", "Several")
    }

    private static func routineEngineIsAuto(_ choice: RouterChoice) -> Bool {
        if case .auto = choice { return true }
        return false
    }

    private static func routineEngineFixed(_ choice: RouterChoice) -> RouterEngine? {
        if case .engine(let engine) = choice { return engine }
        return nil
    }

    private func routineEngineLine() -> String {
        let parts = routineEngineParts()
        return RoutineEngineAsk.line(file: parts.file, pick: parts.pick, same: parts.same)
    }

    /// The keep-awake side, or a spoken "how many apps are frozen for keep awake", says the side rows.
    func sayAwakeSide() {
        presentAwakeSide(speak: true)
    }

    func answerAwakeSide(speak: Bool) -> TurnResult {
        presentAwakeSide(speak: speak)
        return TurnResult(spoken: awakeSideLine())
    }

    private func presentAwakeSide(speak: Bool) {
        let parts = awakeSideParts()
        let line = AwakeSideAsk.line(freeze: parts.freeze, spot: parts.spot, nudge: parts.nudge)
        let plan = AwakeSideDraw.plan(freeze: parts.freeze, spot: parts.spot, nudge: parts.nudge)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same side rows the status panel draws. Names stay unspoken, and nothing is started.
    private func awakeSideParts() -> (freeze: String, spot: String, nudge: String) {
        let insomnia = InsomniaController.shared
        let count = insomnia.frozenCount
        let freeze = (0...99).contains(count) ? String(count) : "100"
        let spot: String
        if insomnia.hotspotSSID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            spot = "Unset"
        } else if insomnia.hotspotStatus.hasPrefix("Trying") {
            spot = "Trying"
        } else if insomnia.hotspotStatus == "Online" {
            spot = "Online"
        } else if insomnia.hotspotStatus == "Not needed" {
            spot = "Idle"
        } else {
            spot = "Other"
        }
        let nudge: String
        if !insomnia.nudgeAgents {
            nudge = "Off"
        } else if insomnia.lastNudge == "None yet" {
            nudge = "Waiting"
        } else {
            nudge = "Sent"
        }
        return (freeze, spot, nudge)
    }

    private func awakeSideLine() -> String {
        let parts = awakeSideParts()
        return AwakeSideAsk.line(freeze: parts.freeze, spot: parts.spot, nudge: parts.nudge)
    }

    /// The Recordly New button, or a spoken "what does the recordly new button say", says the button.
    func sayRecordlyNew() {
        presentRecordlyNew(speak: true)
    }

    func answerRecordlyNew(speak: Bool) -> TurnResult {
        presentRecordlyNew(speak: speak)
        return TurnResult(spoken: recordlyNewLine())
    }

    private func presentRecordlyNew(speak: Bool) {
        let parts = recordlyNewParts()
        let line = RecordlyNewAsk.line(see: parts.see, ask: parts.ask, work: parts.work)
        let plan = RecordlyNewDraw.plan(see: parts.see, ask: parts.ask, work: parts.work)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same New button the editor draws. Nothing is exported or discarded.
    private func recordlyNewParts() -> (see: String, ask: String, work: String) {
        let recordly = RecordlyController.shared
        guard case .editor = recordly.phase else { return ("Away", "Hidden", "Hidden") }
        let ask = recordly.isConfirmingNew ? "Confirm" : "Quiet"
        let work = recordly.isExporting ? "Busy" : "Idle"
        return ("Here", ask, work)
    }

    private func recordlyNewLine() -> String {
        let parts = recordlyNewParts()
        return RecordlyNewAsk.line(see: parts.see, ask: parts.ask, work: parts.work)
    }

    /// The saved-meeting speaker list, or a spoken "is a speaker name waiting to be confirmed", says the buttons.
    func sayScribeSpeakers() {
        presentScribeSpeakers(speak: true)
    }

    func answerScribeSpeakers(speak: Bool) -> TurnResult {
        presentScribeSpeakers(speak: speak)
        return TurnResult(spoken: scribeSpeakerLine())
    }

    private func presentScribeSpeakers(speak: Bool) {
        let parts = scribeSpeakerParts()
        let line = ScribeSpeakerAsk.line(see: parts.see, wait: parts.wait, undo: parts.undo, fold: parts.fold)
        let plan = ScribeSpeakerDraw.plan(see: parts.see, wait: parts.wait, undo: parts.undo, fold: parts.fold)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same speaker buttons the recap draws. Names and the undo words stay unspoken.
    private func scribeSpeakerParts() -> (see: String, wait: String, undo: String, fold: String) {
        let scribe = ScribeController.shared
        guard let recap = scribe.openedRecap else { return ("Away", "Hidden", "Hidden", "Hidden") }
        let stats = ScribeSpeakerStats(segments: recap.transcript)
        guard stats.isWorthShowing else { return ("Quiet", "Hidden", "Hidden", "Hidden") }
        let book = recap.speakerBook ?? ScribeSpeakerBook()
        let waiting = stats.speakers.contains { entry in
            book.identities.contains { identity in
                ScribeSpeakerNames.key(identity.name) == ScribeSpeakerNames.key(entry.speaker.displayName) && identity.needsConfirmation
            }
        }
        let undo = scribe.speakerUndoTitle(for: recap.id) != nil
        let folded = !book.folds.isEmpty
        return ("Here", waiting ? "Confirm" : "Clear", undo ? "Ready" : "None", folded ? "Shown" : "None")
    }

    private func scribeSpeakerLine() -> String {
        let parts = scribeSpeakerParts()
        return ScribeSpeakerAsk.line(see: parts.see, wait: parts.wait, undo: parts.undo, fold: parts.fold)
    }

    /// The music Open button, or a spoken "what does the open music button say", says the button.
    func sayMusicOpen() {
        presentMusicOpen(speak: true)
    }

    func answerMusicOpen(speak: Bool) -> TurnResult {
        presentMusicOpen(speak: speak)
        return TurnResult(spoken: musicOpenLine())
    }

    private func presentMusicOpen(speak: Bool) {
        let parts = musicOpenParts()
        let line = MusicOpenAsk.line(see: parts.see, app: parts.app, lyric: parts.lyric)
        let plan = MusicOpenDraw.plan(see: parts.see, app: parts.app, lyric: parts.lyric)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Open button the music page draws. The track and the site stay unspoken.
    private func musicOpenParts() -> (see: String, app: String, lyric: String) {
        guard let bar = notch.topBar else { return ("Missing", "Hidden", "Hidden") }
        let see = bar.nowPlaying == nil ? "Idle" : "Live"
        let app: String
        switch bar.commandTarget {
        case .player(.music): app = "Music"
        case .player(.spotify): app = "Spotify"
        case .browser: app = "Chrome"
        }
        let lyric = NowPlayingDisplay.visibleControls(for: bar.nowPlaying).contains(.lyrics) ? "Shown" : "Hidden"
        return (see, app, lyric)
    }

    private func musicOpenLine() -> String {
        let parts = musicOpenParts()
        return MusicOpenAsk.line(see: parts.see, app: parts.app, lyric: parts.lyric)
    }

    /// The shelf send row, or a spoken "is airdrop on the shelf", says AirDrop or Fling to.
    func sayShelfSend() {
        presentShelfSend(speak: true)
    }

    func answerShelfSend(speak: Bool) -> TurnResult {
        presentShelfSend(speak: speak)
        return TurnResult(spoken: shelfSendLine())
    }

    private func presentShelfSend(speak: Bool) {
        let parts = shelfSendParts()
        let line = ShelfSendAsk.line(face: parts.face, send: parts.send, hear: parts.hear)
        let plan = ShelfSendDraw.plan(face: parts.face, send: parts.send, hear: parts.hear)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same send row a loose shelf file draws. Names stay unspoken, and nothing is sent.
    private func shelfSendParts() -> (face: String, send: String, hear: String) {
        guard let bar = notch.topBar else { return ("Missing", "Hidden", "Hidden") }
        if bar.shelf.isEmpty { return ("Empty", "Hidden", "Hidden") }
        let files: [TopBarModel.ShelfItem] = ShelfStacks.cells(bar.shelf).compactMap { cell in
            if case .item(let item) = cell { return item }
            return nil
        }
        guard !files.isEmpty else { return ("Stacks", "Hidden", "Hidden") }
        let send = bar.fling?.isEnabled == true ? "Fling" : "Air"
        let hear = files.contains(where: \.isMedia) ? "On" : "Off"
        return ("Files", send, hear)
    }

    private func shelfSendLine() -> String {
        let parts = shelfSendParts()
        return ShelfSendAsk.line(face: parts.face, send: parts.send, hear: parts.hear)
    }

    /// The clipboard pin, or a spoken "does the clipboard pin say pin", says the button.
    func sayClipboardPin() {
        presentClipboardPin(speak: true)
    }

    func answerClipboardPin(speak: Bool) -> TurnResult {
        presentClipboardPin(speak: speak)
        return TurnResult(spoken: clipboardPinLine())
    }

    private func presentClipboardPin(speak: Bool) {
        let parts = clipboardPinParts()
        let line = ClipboardPinAsk.line(hold: parts.hold, word: parts.word, face: parts.face)
        let plan = ClipboardPinDraw.plan(hold: parts.hold, word: parts.word, face: parts.face)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same pin the clipboard row draws. The words on a clip stay unspoken.
    private func clipboardPinParts() -> (hold: String, word: String, face: String) {
        guard let bar = notch.topBar else { return ("Missing", "Hidden", "Hidden") }
        let entries = bar.clipboard.entries
        guard !entries.isEmpty else { return ("Empty", "Hidden", "Hidden") }
        let pinned = entries.filter(\.pinned).count
        let word = pinned == 0 ? "Pin" : (pinned == entries.count ? "Unpin" : "Mixed")
        let face = entries.contains { bar.hovered == "c\($0.id)" } ? "Row" : "Menu"
        return ("Full", word, face)
    }

    private func clipboardPinLine() -> String {
        let parts = clipboardPinParts()
        return ClipboardPinAsk.line(hold: parts.hold, word: parts.word, face: parts.face)
    }

    /// The done to-do footer, or a spoken "what does the done to-do button say", says the buttons.
    func sayTodoClear() {
        presentTodoClear(speak: true)
    }

    func answerTodoClear(speak: Bool) -> TurnResult {
        presentTodoClear(speak: speak)
        return TurnResult(spoken: todoClearLine())
    }

    private func presentTodoClear(speak: Bool) {
        let parts = todoClearParts()
        let line = TodoClearAsk.line(have: parts.have, word: parts.word, clear: parts.clear)
        let plan = TodoClearDraw.plan(have: parts.have, word: parts.word, clear: parts.clear)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same footer the to-do page draws. Titles stay unspoken, and nothing is cleared.
    private func todoClearParts() -> (have: String, word: String, clear: String) {
        let todo = TodoController.shared
        guard todo.items.contains(where: \.done) else { return ("None", "Hidden", "Hidden") }
        return ("Some", todo.showDone ? "Hide" : "Show", "Shown")
    }

    private func todoClearLine() -> String {
        let parts = todoClearParts()
        return TodoClearAsk.line(have: parts.have, word: parts.word, clear: parts.clear)
    }

    /// The rolling prompter buttons, or a spoken "what does the prompter pause button say", say the transport.
    func sayPrompterMove() {
        presentPrompterMove(speak: true)
    }

    func answerPrompterMove(speak: Bool) -> TurnResult {
        presentPrompterMove(speak: speak)
        return TurnResult(spoken: prompterMoveLine())
    }

    private func presentPrompterMove(speak: Bool) {
        let parts = prompterMoveParts()
        let line = PrompterMoveAsk.line(see: parts.see, play: parts.play, hear: parts.hear)
        let plan = PrompterMoveDraw.plan(see: parts.see, play: parts.play, hear: parts.hear)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Pause or Resume button the rolling page draws. Nothing is paused or stopped.
    private func prompterMoveParts() -> (see: String, play: String, hear: String) {
        guard let bar = notch.topBar else { return ("Missing", "Hidden", "Hidden") }
        guard bar.prompterActive else { return ("Away", "Hidden", "Hidden") }
        let play = bar.roll.phase == .rolling ? "Pause" : "Resume"
        let hear = bar.roll.voiceFollow ? "On" : "Off"
        return ("Here", play, hear)
    }

    private func prompterMoveLine() -> String {
        let parts = prompterMoveParts()
        return PrompterMoveAsk.line(see: parts.see, play: parts.play, hear: parts.hear)
    }

    /// The Scribe notice buttons, or a spoken "what does the scribe notice button say", say the buttons.
    func sayScribeButtons() {
        presentScribeButtons(speak: true)
    }

    func answerScribeButtons(speak: Bool) -> TurnResult {
        presentScribeButtons(speak: speak)
        return TurnResult(spoken: scribeButtonLine())
    }

    private func presentScribeButtons(speak: Bool) {
        let parts = scribeButtonParts()
        let line = ScribeButtonAsk.line(face: parts.face, act: parts.act, more: parts.more)
        let plan = ScribeButtonDraw.plan(face: parts.face, act: parts.act, more: parts.more)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same buttons the front storage notice draws. The warning words stay unspoken.
    private func scribeButtonParts() -> (face: String, act: String, more: String) {
        let scribe = ScribeController.shared
        let unsaved = scribe.unsavedMeetings.count
        let rest = [scribe.loadIssue, scribe.cleanupIssue, scribe.checkpointIssue, scribe.deleteIssue].compactMap { $0 }.count
        let total = unsaved + rest
        guard total > 0 else { return ("Clear", "Hidden", "Hidden") }
        let act: String
        if let meeting = scribe.unsavedMeetings.first {
            act = scribe.pendingDiscardID == meeting.id ? "Ask" : "Save"
        } else if scribe.loadIssue != nil {
            act = "Close"
        } else if scribe.cleanupIssue != nil {
            act = "Retry"
        } else {
            act = "Close"
        }
        return ("Up", act, total > 1 ? "Waiting" : "Only")
    }

    private func scribeButtonLine() -> String {
        let parts = scribeButtonParts()
        return ScribeButtonAsk.line(face: parts.face, act: parts.act, more: parts.more)
    }

    /// Transcribe a file, or a spoken "is transcribe a file on the dictation page", says that button and Copy.
    func sayDictationCopy() {
        presentDictationCopy(speak: true)
    }

    func answerDictationCopy(speak: Bool) -> TurnResult {
        presentDictationCopy(speak: speak)
        return TurnResult(spoken: dictationCopyLine())
    }

    private func presentDictationCopy(speak: Bool) {
        let parts = dictationCopyParts()
        let line = DictationCopyAsk.line(hear: parts.hear, copy: parts.copy)
        let plan = DictationCopyDraw.plan(hear: parts.hear, copy: parts.copy)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same file button and history Copy the dictation page draws. The words stay unspoken.
    private func dictationCopyParts() -> (hear: String, copy: String) {
        guard let bar = notch.topBar else { return ("Missing", "Hidden") }
        let hear: String
        switch bar.dictationPhase {
        case .idle, .done: hear = "Idle"
        case .listening, .transcribing, .rewriting: hear = "Live"
        case .failed: hear = "Fail"
        }
        let copy: String
        if bar.dictationHistory.isEmpty { copy = "Hidden" }
        else if bar.dictationHistory.count <= DictationShownAsk.shown { copy = "All" }
        else { copy = "Cut" }
        return (hear, copy)
    }

    private func dictationCopyLine() -> String {
        let parts = dictationCopyParts()
        return DictationCopyAsk.line(hear: parts.hear, copy: parts.copy)
    }

    /// The focus chips, or a spoken "which focus chip is lit", say the lit chip.
    func sayFocusChips() {
        presentFocusChips(speak: true)
    }

    func answerFocusChips(speak: Bool) -> TurnResult {
        presentFocusChips(speak: speak)
        return TurnResult(spoken: focusChipLine())
    }

    private func presentFocusChips(speak: Bool) {
        let parts = focusChipParts()
        let line = FocusChipAsk.line(pick: parts.pick, round: parts.round)
        let plan = FocusChipDraw.plan(pick: parts.pick, round: parts.round)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same chips the focus page draws. Nothing is started or extended.
    private func focusChipParts() -> (pick: String, round: String) {
        guard let focus = notch.topBar?.focus else { return ("Missing", "Hidden") }
        let minutes = focus.focusLength / 60
        guard minutes.isFinite, minutes >= 0, minutes < 10000 else { return ("Bad", "Hidden") }
        let pick: String
        switch Int(minutes) {
        case 15: pick = "Fifteen"
        case 25: pick = "Twenty"
        case 50: pick = "Fifty"
        default: pick = "None"
        }
        return (pick, focus.phase == .idle ? "Idle" : "Going")
    }

    private func focusChipLine() -> String {
        let parts = focusChipParts()
        return FocusChipAsk.line(pick: parts.pick, round: parts.round)
    }

    /// The tiling pause button, or a spoken "what does the tiling pause button say", says the button.
    func sayTilingPause() {
        presentTilingPause(speak: true)
    }

    func answerTilingPause(speak: Bool) -> TurnResult {
        presentTilingPause(speak: speak)
        return TurnResult(spoken: tilingPauseLine())
    }

    private func presentTilingPause(speak: Bool) {
        let parts = tilingPauseParts()
        let line = TilingPauseAsk.line(toggle: parts.toggle, button: parts.button)
        let plan = TilingPauseDraw.plan(toggle: parts.toggle, button: parts.button)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same pause button and switch the tiling page draws. Nothing is paused or turned on.
    private func tilingPauseParts() -> (toggle: String, button: String) {
        let tiling = TilingController.shared
        let toggle = tiling.config.enabled ? "On" : "Off"
        let button: String
        switch tiling.phase {
        case .running: button = "Pause"
        case .paused: button = "Resume"
        default: button = "Hidden"
        }
        return (toggle, button)
    }

    private func tilingPauseLine() -> String {
        let parts = tilingPauseParts()
        return TilingPauseAsk.line(toggle: parts.toggle, button: parts.button)
    }

    /// The chat list menu, or a spoken "what does the chat pin say", says Pin, Copy, and Delete.
    func sayChatMenu() {
        presentChatMenu(speak: true)
    }

    func answerChatMenu(speak: Bool) -> TurnResult {
        presentChatMenu(speak: speak)
        return TurnResult(spoken: chatMenuLine())
    }

    private func presentChatMenu(speak: Bool) {
        let parts = chatMenuParts()
        let line = ChatMenuAsk.line(see: parts.see, word: parts.word)
        let plan = ChatMenuDraw.plan(see: parts.see, word: parts.word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same menu the visible chat rows draw. Titles stay unspoken, and nothing is pinned or deleted.
    private func chatMenuParts() -> (see: String, word: String) {
        guard ChatPaneVoice.windowOpen() else { return ("Closed", "Hidden") }
        let rows = ChatModel.shared.sections.flatMap(\.conversations)
        guard !rows.isEmpty else { return ("Empty", "Hidden") }
        let pinned = rows.filter(\.pinned).count
        let word = pinned == 0 ? "Pin" : (pinned == rows.count ? "Unpin" : "Mixed")
        return ("List", word)
    }

    private func chatMenuLine() -> String {
        let parts = chatMenuParts()
        return ChatMenuAsk.line(see: parts.see, word: parts.word)
    }

    /// A shelf stack, or a spoken "what does a shelf stack say", says Open stack, Save, and Ungroup.
    func sayShelfGroup() {
        presentShelfGroup(speak: true)
    }

    func answerShelfGroup(speak: Bool) -> TurnResult {
        presentShelfGroup(speak: speak)
        return TurnResult(spoken: shelfGroupLine())
    }

    private func presentShelfGroup(speak: Bool) {
        let parts = shelfGroupParts()
        let line = ShelfGroupAsk.line(face: parts.face, send: parts.send)
        let plan = ShelfGroupDraw.plan(face: parts.face, send: parts.send)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same menu a stack cell draws. Names stay unspoken, and nothing is opened or sent.
    private func shelfGroupParts() -> (face: String, send: String) {
        guard let bar = notch.topBar else { return ("Missing", "Hidden") }
        let stacked = ShelfStacks.cells(bar.shelf).contains { cell in
            if case .stack = cell { return true }
            return false
        }
        guard stacked else { return ("None", "Hidden") }
        return ("Here", bar.fling?.isEnabled == true ? "On" : "Off")
    }

    private func shelfGroupLine() -> String {
        let parts = shelfGroupParts()
        return ShelfGroupAsk.line(face: parts.face, send: parts.send)
    }

    /// The equaliser rows, or a spoken "is an equaliser app playing", say playing and left out.
    func sayBandRows() {
        presentBandRows(speak: true)
    }

    func answerBandRows(speak: Bool) -> TurnResult {
        presentBandRows(speak: speak)
        return TurnResult(spoken: bandRowLine())
    }

    private func presentBandRows(speak: Bool) {
        let parts = bandRowParts()
        let line = BandRowAsk.line(book: parts.book, play: parts.play, skip: parts.skip)
        let plan = BandRowDraw.plan(book: parts.book, play: parts.play, skip: parts.skip)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same rows the equaliser card draws. Names stay unspoken, and nothing is tapped.
    private func bandRowParts() -> (book: String, play: String, skip: String) {
        BandRowVoice.snapshot()
    }

    private func bandRowLine() -> String {
        let parts = bandRowParts()
        return BandRowAsk.line(book: parts.book, play: parts.play, skip: parts.skip)
    }

    /// The prompter setup buttons, or a spoken "what does the prompter start button say", say Start.
    func sayPrompterStart() {
        presentPrompterStart(speak: true)
    }

    func answerPrompterStart(speak: Bool) -> TurnResult {
        presentPrompterStart(speak: speak)
        return TurnResult(spoken: prompterStartLine())
    }

    private func presentPrompterStart(speak: Bool) {
        let parts = prompterStartParts()
        let line = PrompterStartAsk.line(see: parts.see, start: parts.start, hear: parts.hear)
        let plan = PrompterStartDraw.plan(see: parts.see, start: parts.start, hear: parts.hear)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Start button the setup page draws. The script stays unspoken, and nothing is started.
    private func prompterStartParts() -> (see: String, start: String, hear: String) {
        guard let bar = notch.topBar else { return ("Missing", "Hidden", "Hidden") }
        guard !bar.prompterActive else { return ("Live", "Hidden", "Hidden") }
        let start = PrompterScript(bar.script).blocks.isEmpty ? "Dim" : "Ready"
        let hear = bar.roll.voiceFollow ? "On" : "Off"
        return ("Setup", start, hear)
    }

    private func prompterStartLine() -> String {
        let parts = prompterStartParts()
        return PrompterStartAsk.line(see: parts.see, start: parts.start, hear: parts.hear)
    }

    /// The saved meeting, or a spoken "what does the saved meeting delete button say", says Delete and Keep.
    func sayScribeDelete() {
        presentScribeDelete(speak: true)
    }

    func answerScribeDelete(speak: Bool) -> TurnResult {
        presentScribeDelete(speak: speak)
        return TurnResult(spoken: scribeDeleteLine())
    }

    private func presentScribeDelete(speak: Bool) {
        let parts = scribeDeleteParts()
        let line = ScribeDeleteAsk.line(see: parts.see, ask: parts.ask, note: parts.note)
        let plan = ScribeDeleteDraw.plan(see: parts.see, ask: parts.ask, note: parts.note)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Delete and Keep buttons the open meeting draws. The note and the title stay unspoken.
    private func scribeDeleteParts() -> (see: String, ask: String, note: String) {
        let scribe = ScribeController.shared
        guard let recap = scribe.openedRecap else { return ("Away", "Hidden", "Hidden") }
        let ask = scribe.pendingDeleteID == recap.id ? "Confirm" : "Ready"
        let note = (recap.transcriptionNote != nil || recap.micExcludedDuringCall) ? "Waiting" : "Clear"
        return ("Open", ask, note)
    }

    private func scribeDeleteLine() -> String {
        let parts = scribeDeleteParts()
        return ScribeDeleteAsk.line(see: parts.see, ask: parts.ask, note: parts.note)
    }

    /// The nearby strip, or a spoken "what does the fling strip button say", says the button.
    func sayFlingStrip() {
        presentFlingStrip(speak: true)
    }

    func answerFlingStrip(speak: Bool) -> TurnResult {
        presentFlingStrip(speak: speak)
        return TurnResult(spoken: flingStripLine())
    }

    private func presentFlingStrip(speak: Bool) {
        let parts = flingStripParts()
        let line = FlingStripAsk.line(act: parts.act, pair: parts.pair)
        let plan = FlingStripDraw.plan(act: parts.act, pair: parts.pair)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same buttons the nearby strip draws. Names stay unspoken, and nothing is turned on.
    private func flingStripParts() -> (act: String, pair: String) {
        guard let fling = FlingService.current else { return ("Away", "Hidden") }
        if !fling.isEnabled { return ("Turn", "Hidden") }
        if fling.localNetworkDenied { return ("Settings", "Hidden") }
        let unpaired = fling.nearby.contains { !$0.paired }
        return ("Look", unpaired ? "Some" : "None")
    }

    private func flingStripLine() -> String {
        let parts = flingStripParts()
        return FlingStripAsk.line(act: parts.act, pair: parts.pair)
    }

    /// The Scribe input lines, or a spoken "is the scribe microphone being recorded", say the microphone and meeting audio.
    func sayScribeInput() {
        presentScribeInput(speak: true)
    }

    func answerScribeInput(speak: Bool) -> TurnResult {
        presentScribeInput(speak: speak)
        return TurnResult(spoken: scribeInputLine())
    }

    private func presentScribeInput(speak: Bool) {
        let parts = scribeInputParts()
        let line = ScribeInputAsk.line(see: parts.see, mic: parts.mic, sound: parts.sound)
        let plan = ScribeInputDraw.plan(see: parts.see, mic: parts.mic, sound: parts.sound)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same microphone and meeting-audio lines the recording page draws. Nothing is started.
    private func scribeInputParts() -> (see: String, mic: String, sound: String) {
        let scribe = ScribeController.shared
        guard case .recording = scribe.presentation(at: Date(), reduceMotion: true) else {
            return ("Away", "Hidden", "Hidden")
        }
        let mic: String
        switch scribe.micIndicator {
        case .listening: mic = "On"
        case .mutedNotRecorded: mic = "Muted"
        case .unknownNotRecorded: mic = "Unknown"
        }
        let sound: String = scribe.systemIndicator == .receiving ? "Receiving" : "Waiting"
        return ("Here", mic, sound)
    }

    private func scribeInputLine() -> String {
        let parts = scribeInputParts()
        return ScribeInputAsk.line(see: parts.see, mic: parts.mic, sound: parts.sound)
    }

    /// The reminder buttons, or a spoken "what does the reminders button say", say Allow, Flag, and Complete.
    func sayReminderButtons() {
        presentReminderButtons(speak: true)
    }

    func answerReminderButtons(speak: Bool) -> TurnResult {
        presentReminderButtons(speak: speak)
        return TurnResult(spoken: reminderButtonLine())
    }

    private func presentReminderButtons(speak: Bool) {
        let parts = reminderButtonParts()
        let line = ReminderButtonAsk.line(gate: parts.gate, flag: parts.flag)
        let plan = ReminderButtonDraw.plan(gate: parts.gate, flag: parts.flag)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same buttons the reminders page draws. Titles stay unspoken, and nothing is ticked.
    private func reminderButtonParts() -> (gate: String, flag: String) {
        ReminderButtonVoice.parts(of: RemindersController.shared)
    }

    private func reminderButtonLine() -> String {
        let parts = reminderButtonParts()
        return ReminderButtonAsk.line(gate: parts.gate, flag: parts.flag)
    }

    /// The chat bar, or a spoken "are the conversation buttons on the chat", says the bar.
    func sayChatBar() {
        presentChatBar(speak: true)
    }

    func answerChatBar(speak: Bool) -> TurnResult {
        presentChatBar(speak: speak)
        return TurnResult(spoken: chatBarLine())
    }

    private func presentChatBar(speak: Bool) {
        let parts = chatBarParts()
        let line = ChatBarAsk.line(bar: parts.bar, tie: parts.tie)
        let plan = ChatBarDraw.plan(bar: parts.bar, tie: parts.tie)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same bar the chat window draws. Nothing is opened or started.
    private func chatBarParts() -> (bar: String, tie: String) {
        let enabled = UserDefaults.standard.string(forKey: "opt.explanation.enabled") == "true"
        let bar = ChatPaneVoice.windowOpen() && enabled ? "Shown" : "Hidden"
        let tie = ChatModel.shared.current.visualExplanationID == nil ? "Plain" : "Linked"
        return (bar, tie)
    }

    private func chatBarLine() -> String {
        let parts = chatBarParts()
        return ChatBarAsk.line(bar: parts.bar, tie: parts.tie)
    }

    /// The alert under the notch, or a spoken "what does the alert under the notch say", says the buttons.
    func sayNotchAlert() {
        presentNotchAlert(speak: true)
    }

    func answerNotchAlert(speak: Bool) -> TurnResult {
        presentNotchAlert(speak: speak)
        return TurnResult(spoken: notchAlertLine())
    }

    private func presentNotchAlert(speak: Bool) {
        let parts = notchAlertParts()
        let line = NotchAlertAsk.line(see: parts.see, more: parts.more)
        let plan = NotchAlertDraw.plan(see: parts.see, more: parts.more)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same buttons the front alert draws. Titles stay unspoken, and nothing is opened or cleared.
    private func notchAlertParts() -> (see: String, more: String) {
        let stack = notch.model.alerts
        guard let front = stack.visible.first else { return ("Away", "Hidden") }
        let more = stack.hiddenCount > 0 ? "Waiting" : "Hidden"
        guard stack.isHovered else { return ("Quiet", more) }
        let see = AlertReply.supportsReply(front) ? "Reply" : "Open"
        return (see, more)
    }

    private func notchAlertLine() -> String {
        let parts = notchAlertParts()
        return NotchAlertAsk.line(see: parts.see, more: parts.more)
    }

    /// The prompter slides menu, or a spoken "what does the prompter slides menu say", says those buttons.
    func sayPrompterSlides() {
        presentPrompterSlides(speak: true)
    }

    func answerPrompterSlides(speak: Bool) -> TurnResult {
        presentPrompterSlides(speak: speak)
        return TurnResult(spoken: prompterSlidesLine())
    }

    private func presentPrompterSlides(speak: Bool) {
        let parts = prompterSlidesParts()
        let line = PrompterSlidesAsk.line(menu: parts.menu, rec: parts.rec)
        let plan = PrompterSlidesDraw.plan(menu: parts.menu, rec: parts.rec)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same menu the open prompter draws. A closed window stays closed. Nothing follows slides or records.
    private func prompterSlidesParts() -> (menu: String, rec: String) {
        guard let menu = PrompterHub.shared.slideMenu() else { return ("Hidden", "Hidden") }
        return (menu.following ? "Stop" : "Follow", menu.recording ? "Live" : "Rec")
    }

    private func prompterSlidesLine() -> String {
        let parts = prompterSlidesParts()
        return PrompterSlidesAsk.line(menu: parts.menu, rec: parts.rec)
    }

    /// The shuffle and repeat buttons, or a spoken "is the shuffle button on the music page", say those faces.
    func sayModeButtons() {
        presentModeButtons(speak: true)
    }

    func answerModeButtons(speak: Bool) -> TurnResult {
        presentModeButtons(speak: speak)
        return TurnResult(spoken: modeButtonLine())
    }

    private func presentModeButtons(speak: Bool) {
        let parts = modeButtonParts()
        let line = ModeButtonAsk.line(mix: parts.mix, again: parts.again)
        let plan = ModeButtonDraw.plan(mix: parts.mix, again: parts.again)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same faces the music page draws. Nothing is shuffled or repeated.
    private func modeButtonParts() -> (mix: String, again: String) {
        guard let bar = notch.topBar else { return ("Hidden", "Hidden") }
        let controls = NowPlayingDisplay.visibleControls(for: bar.nowPlaying)
        let modes = bar.musicModes
        func face(_ shown: Bool, known: Bool) -> String {
            guard shown else { return "Hidden" }
            return known ? "Ready" : "Dim"
        }
        return (face(controls.contains(.shuffle), known: modes.shuffle != nil),
                face(controls.contains(.repeatMode), known: modes.repeatMode != nil))
    }

    private func modeButtonLine() -> String {
        let parts = modeButtonParts()
        return ModeButtonAsk.line(mix: parts.mix, again: parts.again)
    }

    /// The Home strip, or a spoken "what does the home strip button say", says those buttons.
    func sayHomeStrip() {
        presentHomeStrip(speak: true)
    }

    func answerHomeStrip(speak: Bool) -> TurnResult {
        presentHomeStrip(speak: speak)
        return TurnResult(spoken: homeStripLine())
    }

    private func presentHomeStrip(speak: Bool) {
        let parts = homeStripParts()
        let line = HomeStripAsk.line(cup: parts.cup, cell: parts.cell)
        let plan = HomeStripDraw.plan(cup: parts.cup, cell: parts.cell)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same buttons the Home strip draws. Nothing is added or ended.
    private func homeStripParts() -> (cup: String, cell: String) {
        guard let bar = notch.topBar else { return ("Away", "Hidden") }
        if bar.selectedTab != .home { return ("Away", "Hidden") }
        if bar.homeCustomizing { return ("Edit", "Hidden") }
        let strip = bar.homeStrip
        guard strip.isVisible else { return ("Away", "Hidden") }
        var cup = "Quiet"
        var cell = "Hidden"
        for chip in strip.chips {
            switch chip {
            case .battery(_, let charging, let low):
                if low { cell = "Low" }
                else if charging { cell = "Charge" }
                else { cell = "Plain" }
            case .keepAwake(_, let openEnded):
                cup = openEnded ? "Open" : "Timed"
            case .keepAwakeEnded:
                cup = "Ended"
            }
        }
        if cup == "Quiet", cell == "Hidden" { return ("Away", "Hidden") }
        return (cup, cell)
    }

    private func homeStripLine() -> String {
        let parts = homeStripParts()
        return HomeStripAsk.line(cup: parts.cup, cell: parts.cell)
    }

    /// The action receipt, or a spoken "what does the action receipt button say", says Undo.
    func sayReceiptButton() {
        presentReceiptButton(speak: true)
    }

    func answerReceiptButton(speak: Bool) -> TurnResult {
        presentReceiptButton(speak: speak)
        return TurnResult(spoken: receiptButtonLine())
    }

    private func presentReceiptButton(speak: Bool) {
        let parts = receiptButtonParts()
        let line = ReceiptButtonAsk.line(place: parts.place, kind: parts.kind)
        let plan = ReceiptButtonDraw.plan(place: parts.place, kind: parts.kind)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Undo the receipt draws. A louder wing leaves it waiting. Nothing is undone.
    private func receiptButtonParts() -> (place: String, kind: String) {
        guard let bar = notch.topBar, let receipt = bar.actionReceipts.current else { return ("Away", "Hidden") }
        let kind: String
        switch receipt.kind {
        case .note: kind = "Note"
        case .file: kind = "File"
        case .clipboard: kind = "Copy"
        case .dictation: kind = "Said"
        }
        let place: String
        switch notch.model.presentation {
        case .panel:
            place = "Page"
        case .closed:
            place = ClosedWings.kind(of: bar) == .actionReceipt ? "Wing" : "Held"
        case .peek:
            place = "Held"
        }
        return (place, kind)
    }

    private func receiptButtonLine() -> String {
        let parts = receiptButtonParts()
        return ReceiptButtonAsk.line(place: parts.place, kind: parts.kind)
    }

    /// The to-do row, or a spoken "what does the to-do row button say", says those buttons.
    func sayTodoRow() {
        presentTodoRow(speak: true)
    }

    func answerTodoRow(speak: Bool) -> TurnResult {
        presentTodoRow(speak: speak)
        return TurnResult(spoken: todoRowLine())
    }

    private func presentTodoRow(speak: Bool) {
        let parts = todoRowParts()
        let line = TodoRowAsk.line(face: parts.face, chip: parts.chip)
        let plan = TodoRowDraw.plan(face: parts.face, chip: parts.chip)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same buttons the to-do list draws. Titles stay unspoken, and nothing is moved or deleted.
    private func todoRowParts() -> (face: String, chip: String) {
        guard let bar = notch.topBar else { return ("Away", "Hidden") }
        let rows = TodoController.shared.visible
        guard !rows.isEmpty else { return ("Away", "Hidden") }
        if let pointed = rows.first(where: { bar.hovered == "t\($0.id)" }) {
            let others = rows.contains { $0.id != pointed.id && $0.due != nil }
            if pointed.due != nil, !others { return ("Row", "Tucked") }
            if pointed.due != nil || others { return ("Row", "Some") }
            return ("Row", "None")
        }
        return ("Menu", rows.contains { $0.due != nil } ? "Some" : "None")
    }

    private func todoRowLine() -> String {
        let parts = todoRowParts()
        return TodoRowAsk.line(face: parts.face, chip: parts.chip)
    }

    /// Join on this day, or a spoken "does an event this day say join", says those buttons.
    func sayCalendarJoin() {
        presentCalendarJoin(speak: true)
    }

    func answerCalendarJoin(speak: Bool) -> TurnResult {
        presentCalendarJoin(speak: speak)
        return TurnResult(spoken: calendarJoinLine())
    }

    private func presentCalendarJoin(speak: Bool) {
        let parts = calendarJoinParts()
        let line = CalendarJoinAsk.line(row: parts.row, mark: parts.mark)
        let plan = CalendarJoinDraw.plan(row: parts.row, mark: parts.mark)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Join buttons the day list draws. Titles and links stay unspoken. Nothing is joined.
    private func calendarJoinParts() -> (row: String, mark: String) {
        guard let bar = notch.topBar else { return ("Empty", "Hidden") }
        let events = bar.events(on: bar.calendarDay)
        guard !events.isEmpty else { return ("Empty", "Hidden") }
        let joins = events.filter { $0.meetingURL != nil }.count
        let row = joins == 0 ? "None" : (joins == events.count ? "All" : "Some")
        let mark: String
        if let id = bar.calendarDetailID, let event = events.first(where: { $0.id == id }) {
            mark = event.meetingURL == nil ? "Plain" : "Join"
        } else {
            mark = "Hidden"
        }
        return (row, mark)
    }

    private func calendarJoinLine() -> String {
        let parts = calendarJoinParts()
        return CalendarJoinAsk.line(row: parts.row, mark: parts.mark)
    }

    /// The tiling key buttons, or a spoken "which tiling key button is checked", say the checked pair.
    func sayTilingKeys() {
        presentTilingKeys(speak: true)
    }

    func answerTilingKeys(speak: Bool) -> TurnResult {
        presentTilingKeys(speak: speak)
        return TurnResult(spoken: tilingKeyLine())
    }

    private func presentTilingKeys(speak: Bool) {
        let parts = tilingKeyParts()
        let line = TilingKeyAsk.line(pair: parts.pair, card: parts.card)
        let plan = TilingKeyDraw.plan(pair: parts.pair, card: parts.card)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same checked button the tiling page draws. The chords stay unspoken. Nothing is changed.
    private func tilingKeyParts() -> (pair: String, card: String) {
        let pair: String
        switch TilingController.shared.config.base {
        case .controlOption: pair = "Control"
        case .optionCommand: pair = "Option"
        case .controlOptionCommand: pair = "Both"
        }
        let card = TilingKeySheet.shared.ownedWindows.isEmpty ? "Hidden" : "Up"
        return (pair, card)
    }

    private func tilingKeyLine() -> String {
        let parts = tilingKeyParts()
        return TilingKeyAsk.line(pair: parts.pair, card: parts.card)
    }

    /// The Recordly export button, or a spoken "what does the recordly export button say", says that button.
    func sayRecordlyGo() {
        presentRecordlyGo(speak: true)
    }

    func answerRecordlyGo(speak: Bool) -> TurnResult {
        presentRecordlyGo(speak: speak)
        return TurnResult(spoken: recordlyGoLine())
    }

    private func presentRecordlyGo(speak: Bool) {
        let parts = recordlyGoParts()
        let line = RecordlyGoAsk.line(work: parts.work, file: parts.file)
        let plan = RecordlyGoDraw.plan(work: parts.work, file: parts.file)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Export button the editor draws. File names stay unspoken. Nothing is exported.
    private func recordlyGoParts() -> (work: String, file: String) {
        let recordly = RecordlyController.shared
        guard case .editor = recordly.phase else { return ("Away", "Hidden") }
        switch recordly.exportState {
        case .exporting:
            return ("Cancel", "Hidden")
        case .exported(let urls):
            let work = recordly.exportSettings.formats.isEmpty ? "Dim" : "Ready"
            return (work, urls.isEmpty ? "Hidden" : "Finder")
        case .idle, .failed:
            let work = recordly.exportSettings.formats.isEmpty ? "Dim" : "Ready"
            return (work, "Hidden")
        }
    }

    private func recordlyGoLine() -> String {
        let parts = recordlyGoParts()
        return RecordlyGoAsk.line(work: parts.work, file: parts.file)
    }

    /// The shelf file menu, or a spoken "what does the shelf file menu say", says those buttons.
    func sayShelfBrain() {
        presentShelfBrain(speak: true)
    }

    func answerShelfBrain(speak: Bool) -> TurnResult {
        presentShelfBrain(speak: speak)
        return TurnResult(spoken: shelfBrainLine())
    }

    private func presentShelfBrain(speak: Bool) {
        let parts = shelfBrainParts()
        let line = ShelfBrainAsk.line(face: parts.face, stick: parts.stick)
        let plan = ShelfBrainDraw.plan(face: parts.face, stick: parts.stick)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same menu a loose shelf file draws. Names stay unspoken, and nothing is saved.
    private func shelfBrainParts() -> (face: String, stick: String) {
        guard let bar = notch.topBar else { return ("Empty", "Hidden") }
        let files: [TopBarModel.ShelfItem] = ShelfStacks.cells(bar.shelf).compactMap { cell in
            if case .item(let item) = cell { return item }
            return nil
        }
        guard !files.isEmpty else { return ("Empty", "Hidden") }
        let sticky = files.filter { Self.shelfFileCanStick($0.url) }.count
        if sticky == 0 { return ("Files", "None") }
        return ("Files", sticky == files.count ? "All" : "Some")
    }

    /// The same gate the menu uses before it reads the file. The words stay unread.
    private static func shelfFileCanStick(_ url: URL) -> Bool {
        guard ["txt", "md", "markdown", "text"].contains(url.pathExtension.lowercased()) else { return false }
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]), let size = values.fileSize else { return false }
        return size <= 200_000
    }

    private func shelfBrainLine() -> String {
        let parts = shelfBrainParts()
        return ShelfBrainAsk.line(face: parts.face, stick: parts.stick)
    }

    /// The music progress line, or a spoken "can you drag the music progress", says whether it can move.
    func sayMusicScrub() {
        presentMusicScrub(speak: true)
    }

    func answerMusicScrub(speak: Bool) -> TurnResult {
        presentMusicScrub(speak: speak)
        return TurnResult(spoken: musicScrubLine())
    }

    private func presentMusicScrub(speak: Bool) {
        let parts = musicScrubParts()
        let line = MusicScrubAsk.line(see: parts.see, drag: parts.drag)
        let plan = MusicScrubDraw.plan(see: parts.see, drag: parts.drag)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same line the music page draws. Nothing is seeked or skipped.
    private func musicScrubParts() -> (see: String, drag: String) {
        guard let bar = notch.topBar, bar.nowPlaying != nil else { return ("Hidden", "Hidden") }
        let drag = NowPlayingDisplay.visibleControls(for: bar.nowPlaying).contains(.scrub) ? "Ready" : "Hidden"
        return ("Shown", drag)
    }

    private func musicScrubLine() -> String {
        let parts = musicScrubParts()
        return MusicScrubAsk.line(see: parts.see, drag: parts.drag)
    }

    /// The mute buttons, or a spoken "what does the mute button say", say those words.
    func sayMuteButtons() {
        presentMuteButtons(speak: true)
    }

    func answerMuteButtons(speak: Bool) -> TurnResult {
        presentMuteButtons(speak: speak)
        return TurnResult(spoken: muteButtonLine())
    }

    private func presentMuteButtons(speak: Bool) {
        let parts = muteButtonParts()
        let line = MuteButtonAsk.line(word: parts.word, trust: parts.trust)
        let plan = MuteButtonDraw.plan(word: parts.word, trust: parts.trust)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same buttons the notification settings draw. Names stay unspoken. Nothing is muted or cleared.
    private func muteButtonParts() -> (word: String, trust: String) {
        let muted = NotificationPeekRules.mutedSet(SettingsStore.shared.string("notify.mutedApps"))
        let seen = Set(NotificationsController.shared.items.map { $0.app.lowercased() })
        let ids = muted.union(seen)
        let word: String
        if ids.isEmpty {
            word = "None"
        } else if ids.isSubset(of: muted) {
            word = "Unmute"
        } else if muted.intersection(ids).isEmpty {
            word = "Mute"
        } else {
            word = "Mixed"
        }
        let trust = TrustedChatStore.shared.entries.isEmpty ? "Hidden" : "Shown"
        return (word, trust)
    }

    private func muteButtonLine() -> String {
        let parts = muteButtonParts()
        return MuteButtonAsk.line(word: parts.word, trust: parts.trust)
    }

    /// A chat message menu, or a spoken "what does a chat message menu say", says those buttons.
    func sayChatBubble() {
        presentChatBubble(speak: true)
    }

    func answerChatBubble(speak: Bool) -> TurnResult {
        presentChatBubble(speak: speak)
        return TurnResult(spoken: chatBubbleLine())
    }

    private func presentChatBubble(speak: Bool) {
        let parts = chatBubbleParts()
        let line = ChatBubbleAsk.line(see: parts.see, fail: parts.fail)
        let plan = ChatBubbleDraw.plan(see: parts.see, fail: parts.fail)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same menu a drawn chat message has. The words stay unspoken. Nothing is saved.
    private func chatBubbleParts() -> (see: String, fail: String) {
        let window = ChatPaneVoice.windowOpen()
        let notchTranscript: Bool = {
            guard !window, let bar = notch.topBar, bar.selectedTab == .chat else { return false }
            let hub = AgentHub.shared
            if hub.sessions.contains(where: { $0.id == hub.selectedSession }) { return false }
            let chat = ChatModel.shared
            return !chat.current.messages.isEmpty || chat.isSendingHere
        }()
        guard window || notchTranscript else { return ("Away", "Hidden") }
        let all = ChatModel.shared.current.messages
        let shown = window ? all : Array(all.suffix(3))
        let stickable = shown.filter { !$0.text.isEmpty && !$0.failed }.count
        let failed = shown.contains { $0.failed }
        let see: String
        if shown.isEmpty || stickable == 0 {
            see = "Quiet"
        } else if stickable == shown.count {
            see = "All"
        } else {
            see = "Some"
        }
        return (see, failed ? "Here" : "Hidden")
    }

    private func chatBubbleLine() -> String {
        let parts = chatBubbleParts()
        return ChatBubbleAsk.line(see: parts.see, fail: parts.fail)
    }

    /// The meeting Copy button, or a spoken "what does the meeting copy button say", says that button.
    func sayMeetingCopy() {
        presentMeetingCopy(speak: true)
    }

    func answerMeetingCopy(speak: Bool) -> TurnResult {
        presentMeetingCopy(speak: speak)
        return TurnResult(spoken: meetingCopyLine())
    }

    private func presentMeetingCopy(speak: Bool) {
        let parts = meetingCopyParts()
        let line = MeetingCopyAsk.line(copy: parts.copy, box: parts.box)
        let plan = MeetingCopyDraw.plan(copy: parts.copy, box: parts.box)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Copy button and action boxes the open meeting draws. The words stay unspoken.
    private func meetingCopyParts() -> (copy: String, box: String) {
        guard let recap = ScribeController.shared.openedRecap else { return ("Away", "Hidden") }
        let copy = recap.transcript.isEmpty ? "Hidden" : "Shown"
        let items = recap.notes.actionItems
        let box: String
        if items.isEmpty {
            box = "None"
        } else if items.allSatisfy(\.done) {
            box = "Done"
        } else if items.allSatisfy({ !$0.done }) {
            box = "Open"
        } else {
            box = "Mixed"
        }
        return (copy, box)
    }

    private func meetingCopyLine() -> String {
        let parts = meetingCopyParts()
        return MeetingCopyAsk.line(copy: parts.copy, box: parts.box)
    }

    /// The session Send button, or a spoken "what does the session send button say", says that button.
    func saySessionSend() {
        presentSessionSend(speak: true)
    }

    func answerSessionSend(speak: Bool) -> TurnResult {
        presentSessionSend(speak: speak)
        return TurnResult(spoken: sessionSendLine())
    }

    private func presentSessionSend(speak: Bool) {
        let parts = sessionSendParts()
        let line = SessionSendAsk.line(word: parts.word, open: parts.open)
        let plan = SessionSendDraw.plan(word: parts.word, open: parts.open)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Send and Open the session reply draws. The words stay unspoken. Nothing is sent.
    private func sessionSendParts() -> (word: String, open: String) {
        guard notch.model.presentation == .panel, notch.topBar?.selectedTab == .chat else { return ("Away", "Hidden") }
        let hub = AgentHub.shared
        guard let id = hub.selectedSession, hub.sessions.contains(where: { $0.id == id }) else { return ("Away", "Hidden") }
        let open = AgentTerminals.shared.canJump(to: id) ? "Shown" : "Hidden"
        let word: String
        if hub.sending {
            word = "Busy"
        } else if hub.canReply(to: id), !hub.replyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            word = "Ready"
        } else {
            word = "Dim"
        }
        return (word, open)
    }

    private func sessionSendLine() -> String {
        let parts = sessionSendParts()
        return SessionSendAsk.line(word: parts.word, open: parts.open)
    }

    /// The Polyglot page buttons, or a spoken "what does the polyglot start button say", say those words.
    func sayPolyglotButtons() {
        presentPolyglotButtons(speak: true)
    }

    func answerPolyglotButtons(speak: Bool) -> TurnResult {
        presentPolyglotButtons(speak: speak)
        return TurnResult(spoken: polyglotButtonLine())
    }

    private func presentPolyglotButtons(speak: Bool) {
        let parts = polyglotButtonParts()
        let line = PolyglotButtonAsk.line(run: parts.run, float: parts.float)
        let plan = PolyglotButtonDraw.plan(run: parts.run, float: parts.float)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same Start and Pop out the Polyglot page draws. Nothing is started or popped out.
    private func polyglotButtonParts() -> (run: String, float: String) {
        guard notch.model.presentation == .panel, notch.topBar?.selectedTab == .polyglot else { return ("Away", "Hidden") }
        let polyglot = PolyglotController.shared
        let run = polyglot.isListening || polyglot.isStarting ? "Stop" : "Start"
        let float = polyglot.isPoppedOut ? "Close" : "Pop"
        return (run, float)
    }

    private func polyglotButtonLine() -> String {
        let parts = polyglotButtonParts()
        return PolyglotButtonAsk.line(run: parts.run, float: parts.float)
    }

    /// The Home customize bar, or a spoken "what does the home customize bar say", says the checked slot.
    func sayHomeEdit() {
        presentHomeEdit(speak: true)
    }

    func answerHomeEdit(speak: Bool) -> TurnResult {
        presentHomeEdit(speak: speak)
        return TurnResult(spoken: homeEditLine())
    }

    private func presentHomeEdit(speak: Bool) {
        let parts = homeEditParts()
        let line = HomeEditAsk.line(kind: parts.kind, style: parts.style)
        let plan = HomeEditDraw.plan(kind: parts.kind, style: parts.style)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same slot and style the customize bar draws. Nothing is changed.
    private func homeEditParts() -> (kind: String, style: String) {
        guard notch.model.presentation == .panel,
              let bar = notch.topBar, bar.selectedTab == .home, bar.homeCustomizing else { return ("Away", "Hidden") }
        let slot = bar.homePickerSlot ?? 1
        let slots = HomeSlots((1...HomeSlots.count).map { SettingsStore.shared.string(HomeSlots.settingID(slot: $0)) })
        let widget = slots[slot]
        let stored = SettingsStore.shared.string(widget.variantSettingID)
        let style = widget.variants.first { $0.id == widget.resolveVariant(stored) }?.title ?? "Hidden"
        return (widget.title, widget.variants.isEmpty ? "Hidden" : style)
    }

    private func homeEditLine() -> String {
        let parts = homeEditParts()
        return HomeEditAsk.line(kind: parts.kind, style: parts.style)
    }

    /// The language-pack buttons, or a spoken "what does the language pack button say", say the group button.
    func sayPackButtons() {
        presentPackButtons(speak: true)
    }

    func answerPackButtons(speak: Bool) -> TurnResult {
        presentPackButtons(speak: speak)
        return TurnResult(spoken: packButtonLine())
    }

    private func presentPackButtons(speak: Bool) {
        let parts = packButtonParts()
        let line = PackButtonAsk.line(foot: parts.foot, row: parts.row)
        let plan = PackButtonDraw.plan(foot: parts.foot, row: parts.row)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same group button and pack buttons the card draws. Nothing is installed or removed.
    private func packButtonParts() -> (foot: String, row: String) {
        let state = LanguagePackController.shared.state
        let foot: String
        if state.blockedByLowPower && state.isBusy { foot = "Now" }
        else if state.isBusy { foot = "Stop" }
        else if state.analyzerSupported { foot = "All" }
        else { foot = "Dim" }
        let words = LanguagePackID.allCases.compactMap { pack -> String? in
            switch state.status(of: pack) {
            case .installed: "Remove"
            case .failed: "Again"
            case .notInstalled: "Install"
            default: nil
            }
        }
        let row: String
        if words.isEmpty { row = "Quiet" }
        else if Set(words).count > 1 { row = "Mixed" }
        else { row = words[0] }
        return (foot, row)
    }

    private func packButtonLine() -> String {
        let parts = packButtonParts()
        return PackButtonAsk.line(foot: parts.foot, row: parts.row)
    }

    /// The prompter notes buttons, or a spoken "what does the prompter notes button say", say Try again.
    func sayPrompterNotes() {
        presentPrompterNotes(speak: true)
    }

    func answerPrompterNotes(speak: Bool) -> TurnResult {
        presentPrompterNotes(speak: speak)
        return TurnResult(spoken: prompterNoteLine())
    }

    private func presentPrompterNotes(speak: Bool) {
        let parts = prompterNoteParts()
        let line = PrompterNoteAsk.line(see: parts.see, word: parts.word)
        let plan = PrompterNoteDraw.plan(see: parts.see, word: parts.word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same empty-notes buttons the open window draws. Nothing is reloaded.
    private func prompterNoteParts() -> (see: String, word: String) {
        PrompterHub.shared.noteButtons()
    }

    private func prompterNoteLine() -> String {
        let parts = prompterNoteParts()
        return PrompterNoteAsk.line(see: parts.see, word: parts.word)
    }

    /// The admin-rule button, or a spoken "what does the admin rule button say", says Remove, Set up, or Waiting.
    func sayRuleButtons() {
        presentRuleButtons(speak: true)
    }

    func answerRuleButtons(speak: Bool) -> TurnResult {
        presentRuleButtons(speak: speak)
        return TurnResult(spoken: ruleButtonLine())
    }

    private func presentRuleButtons(speak: Bool) {
        let parts = ruleButtonParts()
        let line = RuleButtonAsk.line(face: parts.face, list: parts.list)
        let plan = RuleButtonDraw.plan(face: parts.face, list: parts.list)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same rule button and freeze-list button the settings page draws. Nothing is installed.
    private func ruleButtonParts() -> (face: String, list: String) {
        let insomnia = InsomniaController.shared
        let face: String
        if insomnia.setup.isReady { face = insomnia.setupBusy ? "Held" : "Remove" }
        else { face = insomnia.setupBusy ? "Wait" : "Setup" }
        let list = InsomniaPageState.shared.pickerOpen ? "Done" : "Add"
        return (face, list)
    }

    private func ruleButtonLine() -> String {
        let parts = ruleButtonParts()
        return RuleButtonAsk.line(face: parts.face, list: parts.list)
    }
}

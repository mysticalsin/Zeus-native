import AppKit
import ZeusCore

@MainActor
extension VoiceTurnController {
    /// The notch Music page, or a spoken "what's playing", says the track and draws it.
    func sayNowPlaying(title: String, artist: String, playing: Bool) {
        presentNowPlaying(title: title, artist: artist, playing: playing, speak: true)
    }

    /// Nothing is on. The screen shows Playing, then Nothing, while Zeus says so.
    func sayNothingPlaying() {
        presentNothingPlaying(speak: true)
    }

    /// The Weather page, or a spoken weather ask, says the forecast and draws it.
    func sayWeather(degrees: Int, phrase: String, place: String) {
        presentWeather(degrees: degrees, phrase: phrase, place: place, speak: true)
    }

    /// No forecast is loaded. The screen shows Weather, then Not ready.
    func sayWeatherNotReady() {
        presentWeatherNotReady(speak: true)
    }

    /// The Home battery card, or a spoken battery ask, says the charge and draws it.
    func sayBattery(level: Int, charging: Bool, pluggedIn: Bool) {
        presentBattery(level: level, charging: charging, pluggedIn: pluggedIn, speak: true)
    }

    /// This Mac has no battery. The screen shows Battery, then None.
    func sayNoBattery() {
        presentNoBattery(speak: true)
    }

    /// The Home calendar card, or a spoken "what's next", says the next event and draws it.
    func sayNextEvent(title: String, when: String, allDay: Bool) {
        presentNextEvent(title: title, when: when, allDay: allDay, speak: true)
    }

    /// Nothing else is left today. The screen shows Next, then None.
    func sayNoNextEvent() {
        presentNoNextEvent(speak: true)
    }

    /// The Home clock, or a spoken "what time is it", says the time and draws it.
    func sayClock(time: String, period: String) {
        presentClock(time: time, period: period, speak: true)
    }

    /// The Home world clock says each city and draws them.
    func sayWorldClock(_ readings: [CityTimeReading]) {
        presentCityTimes(readings, speak: true)
    }

    func answerCityTime(_ city: String, speak: Bool) -> TurnResult {
        guard let zone = CityTimeAsk.zone(named: city) else {
            presentUnknownCity(speak: speak)
            return TurnResult(spoken: CityTimeAsk.unknown)
        }
        let parts = CityTimeAsk.parts(now: Date(), timeZone: zone)
        let name = CityTimeAsk.placeName(for: zone)
        presentCity(name: name, time: parts.time, period: parts.period, speak: speak)
        return TurnResult(spoken: CityTimeAsk.line(city: name, time: parts.time, period: parts.period) ?? CityTimeAsk.unknown)
    }

    private func presentCity(name: String, time: String, period: String, speak: Bool) {
        let line = CityTimeAsk.line(city: name, time: time, period: period) ?? ""
        guard let plan = CityTimeDraw.plan(city: name, time: time, period: period) else {
            if speak, !line.isEmpty { say(line) }
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func presentCityTimes(_ readings: [CityTimeReading], speak: Bool) {
        let line = CityTimeAsk.line(readings: readings) ?? ""
        guard let plan = CityTimeDraw.plan(readings: readings) else {
            if speak, !line.isEmpty { say(line) }
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func presentUnknownCity(speak: Bool) {
        let line = CityTimeAsk.unknown
        let plan = CityTimeDraw.unknown()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Home countdown, or a spoken "what's the countdown", says the count and draws it.
    func sayCountdown(title: String, days: Int) {
        presentCountdown(title: title, days: days, speak: true)
    }

    /// No countdown date is set. The screen shows Countdown, then None.
    func sayNoCountdown() {
        presentNoCountdown(speak: true)
    }

    func answerCountdown(speak: Bool) -> TurnResult {
        let title = SettingsStore.shared.string("home.countdown.title")
        guard let target = TodoQuickAdd.day(SettingsStore.shared.string("home.countdown.date")) else {
            presentNoCountdown(speak: speak)
            return TurnResult(spoken: CountdownAsk.none)
        }
        let days = CountdownAsk.days(to: target, now: Date(), calendar: ZeusDates.calendar())
        presentCountdown(title: title, days: days, speak: speak)
        return TurnResult(spoken: CountdownAsk.line(title: title, days: days))
    }

    private func presentCountdown(title: String, days: Int, speak: Bool) {
        let line = CountdownAsk.line(title: title, days: days)
        let plan = CountdownDraw.plan(title: title, days: days)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func presentNoCountdown(speak: Bool) {
        let line = CountdownAsk.none
        let plan = CountdownDraw.none()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The month card, or a spoken "what's the date", says the day and draws it.
    func sayDate(weekday: String, date: String) {
        presentDate(weekday: weekday, date: date, speak: true)
    }

    func answerDate(speak: Bool) -> TurnResult {
        let parts = DateAsk.parts(now: Date(), timeZone: .current)
        presentDate(weekday: parts.weekday, date: parts.date, speak: speak)
        return TurnResult(spoken: DateAsk.line(weekday: parts.weekday, date: parts.date) ?? "")
    }

    private func presentDate(weekday: String, date: String, speak: Bool) {
        let line = DateAsk.line(weekday: weekday, date: date) ?? ""
        guard let plan = DateDraw.plan(weekday: weekday, date: date) else {
            if speak, !line.isEmpty { say(line) }
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Home note, or a spoken "read my note", says the words and draws them.
    func sayNote(_ text: String) {
        presentNote(text, speak: true)
    }

    /// The pinned note is empty. The screen shows Note, then None.
    func sayNoNote() {
        presentNoNote(speak: true)
    }

    /// The pinned note must not be read. The screen shows Note, then Not stored.
    func saySecretNote() {
        presentSecretNote(speak: true)
    }

    func answerNote(speak: Bool) -> TurnResult {
        let text = notch.topBar?.note ?? ""
        if NoteAsk.refuses(text) {
            presentSecretNote(speak: speak)
            return TurnResult(spoken: NoteAsk.secret)
        }
        guard let line = NoteAsk.line(text) else {
            presentNoNote(speak: speak)
            return TurnResult(spoken: NoteAsk.none)
        }
        presentNote(text, speak: speak)
        return TurnResult(spoken: line)
    }

    private func presentNote(_ text: String, speak: Bool) {
        guard let line = NoteAsk.line(text), let plan = NoteDraw.plan(text: text) else {
            if NoteAsk.refuses(text) {
                presentSecretNote(speak: speak)
            } else {
                presentNoNote(speak: speak)
            }
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func presentNoNote(speak: Bool) {
        let line = NoteAsk.none
        let plan = NoteDraw.none()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func presentSecretNote(speak: Bool) {
        let line = NoteAsk.secret
        let plan = NoteDraw.secret()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Home agents card, or a spoken "what are my agents doing", says who is running and draws it.
    func sayAgents() {
        presentAgents(speak: true)
    }

    func answerAgents(speak: Bool) -> TurnResult {
        presentAgents(speak: speak)
        return TurnResult(spoken: agentStatusLine())
    }

    private func presentAgents(speak: Bool) {
        let sessions = notch.model.sessions
        if sessions.isEmpty {
            presentNoAgents(speak: speak)
            return
        }
        if sessions.count == 1, let session = sessions.first,
           let line = AgentStatusAsk.line(name: session.agent, state: Self.agentState(session.status)),
           let plan = AgentStatusDraw.plan(name: session.agent, state: Self.agentState(session.status)) {
            deliverExplainPlan(plan, line: line, speak: speak)
            return
        }
        let working = sessions.filter { $0.status == .working }.count
        guard let line = AgentStatusAsk.line(count: sessions.count, working: working),
              let plan = AgentStatusDraw.plan(count: sessions.count, working: working) else {
            presentNoAgents(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func agentStatusLine() -> String {
        let sessions = notch.model.sessions
        if sessions.isEmpty { return AgentStatusAsk.none }
        if sessions.count == 1, let session = sessions.first,
           let line = AgentStatusAsk.line(name: session.agent, state: Self.agentState(session.status)) {
            return line
        }
        let working = sessions.filter { $0.status == .working }.count
        return AgentStatusAsk.line(count: sessions.count, working: working) ?? AgentStatusAsk.none
    }

    private static func agentState(_ state: AgentRunState) -> String {
        switch state {
        case .working: "Working"
        case .idle: "Idle"
        case .needsYou: "Needs you"
        case .done: "Done"
        case .failed: "Failed"
        case .stalled: "Stalled"
        }
    }

    private func presentNoAgents(speak: Bool) {
        let line = AgentStatusAsk.none
        let plan = AgentStatusDraw.none()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The focus card, or a spoken "how much time is left", says the remainder and draws it.
    func sayTimeLeft() {
        presentTimeLeft(speak: true)
    }

    func answerTimeLeft(speak: Bool) -> TurnResult {
        presentTimeLeft(speak: speak)
        return TurnResult(spoken: timeLeftLine())
    }

    private func presentTimeLeft(speak: Bool) {
        guard let clock = notch.topBar?.focus, clock.isRunning || clock.isPaused else {
            presentNoTimeLeft(speak: speak)
            return
        }
        let seconds = max(0, Int(clock.remaining(at: Date()).rounded()))
        let state = Self.timeLeftState(clock)
        guard let line = TimerLeftAsk.line(seconds: seconds, state: state),
              let plan = TimerLeftDraw.plan(seconds: seconds, state: state) else {
            presentNoTimeLeft(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func timeLeftLine() -> String {
        guard let clock = notch.topBar?.focus, clock.isRunning || clock.isPaused else {
            return NoTimerDraw.line
        }
        let seconds = max(0, Int(clock.remaining(at: Date()).rounded()))
        return TimerLeftAsk.line(seconds: seconds, state: Self.timeLeftState(clock)) ?? NoTimerDraw.line
    }

    private static func timeLeftState(_ clock: FocusTimer) -> String {
        if clock.isPaused { return "Paused" }
        if clock.phase == .rest { return "Break" }
        if clock.isPlainTimer { return "Running" }
        return "Focus"
    }

    private func presentNoTimeLeft(speak: Bool) {
        let line = NoTimerDraw.line
        guard let plan = NoTimerDraw.from(line: line) else {
            if speak { say(line) }
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Reminders page, or a spoken "what's my next reminder", says it and draws it.
    func sayNextReminder(title: String, when: String) {
        presentNextReminder(title: title, when: when, speak: true)
    }

    /// No reminder is left. The screen shows Due, then None.
    func sayNoNextReminder() {
        presentNoNextReminder(speak: true)
    }

    /// Reminders access is missing. The screen shows Due, then Access.
    func sayNextReminderAccess() {
        presentNextReminderAccess(speak: true)
    }

    func answerNextReminder(speak: Bool) -> TurnResult {
        let reminders = RemindersController.shared
        if !reminders.allowed && reminders.items.isEmpty {
            presentNextReminderAccess(speak: speak)
            return TurnResult(spoken: NextReminderAsk.access)
        }
        guard let item = reminders.items.first(where: { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            presentNoNextReminder(speak: speak)
            return TurnResult(spoken: NextReminderAsk.none)
        }
        let when = item.due.map { ReminderAsk.whenLine($0, hasTime: item.hasTime) } ?? ""
        presentNextReminder(title: item.title, when: when, speak: speak)
        return TurnResult(spoken: NextReminderAsk.line(title: item.title, when: when) ?? NextReminderAsk.none)
    }

    private func presentNextReminder(title: String, when: String, speak: Bool) {
        guard let line = NextReminderAsk.line(title: title, when: when),
              let plan = NextReminderDraw.plan(title: title, when: when) else {
            presentNoNextReminder(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func presentNoNextReminder(speak: Bool) {
        let line = NextReminderAsk.none
        let plan = NextReminderDraw.none()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func presentNextReminderAccess(speak: Bool) {
        let line = NextReminderAsk.access
        let plan = NextReminderDraw.access()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Alerts page, or a spoken "how many notifications", says the count and draws it.
    /// The title and the body are not spoken.
    func sayAlerts() {
        presentAlerts(speak: true)
    }

    func answerAlerts(speak: Bool) -> TurnResult {
        presentAlerts(speak: speak)
        return TurnResult(spoken: alertStatusLine())
    }

    private func presentAlerts(speak: Bool) {
        let alerts = NotificationsController.shared
        if !alerts.enabled {
            presentAlertState(.off, speak: speak)
            return
        }
        if alerts.failure == .noAccess, alerts.visibleItems.isEmpty {
            presentAlertState(.access, speak: speak)
            return
        }
        if alerts.failure != nil, alerts.visibleItems.isEmpty {
            presentAlertState(.failed, speak: speak)
            return
        }
        let visible = alerts.visibleItems
        guard let line = AlertStatusAsk.line(count: visible.count, app: visible.first?.app ?? ""),
              let plan = AlertStatusDraw.plan(count: visible.count, app: visible.first?.app ?? "") else {
            presentAlertState(.none, speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func alertStatusLine() -> String {
        let alerts = NotificationsController.shared
        if !alerts.enabled { return AlertStatusAsk.off }
        if alerts.failure == .noAccess, alerts.visibleItems.isEmpty { return AlertStatusAsk.access }
        if alerts.failure != nil, alerts.visibleItems.isEmpty { return AlertStatusAsk.failed }
        let visible = alerts.visibleItems
        return AlertStatusAsk.line(count: visible.count, app: visible.first?.app ?? "") ?? AlertStatusAsk.none
    }

    private enum AlertCard { case off, access, failed, none }

    private func presentAlertState(_ card: AlertCard, speak: Bool) {
        let line: String
        let plan: AlertStatusDraw
        switch card {
        case .off: line = AlertStatusAsk.off; plan = AlertStatusDraw.off()
        case .access: line = AlertStatusAsk.access; plan = AlertStatusDraw.access()
        case .failed: line = AlertStatusAsk.failed; plan = AlertStatusDraw.failed()
        case .none: line = AlertStatusAsk.none; plan = AlertStatusDraw.none()
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The To-do page, or a spoken "how many to-dos", says the open count and draws it.
    func sayTodoCount() {
        presentTodoCount(speak: true)
    }

    func answerTodoCount(speak: Bool) -> TurnResult {
        presentTodoCount(speak: speak)
        return TurnResult(spoken: todoCountLine())
    }

    private func presentTodoCount(speak: Bool) {
        let todo = TodoController.shared
        let open = todo.open.count
        if todo.items.isEmpty {
            presentTodoCountState(.none, speak: speak)
            return
        }
        if open == 0 {
            presentTodoCountState(.clear, speak: speak)
            return
        }
        let overdue = min(todo.overdueCount, open)
        guard let line = TodoCountAsk.line(open: open, overdue: overdue),
              let plan = TodoCountDraw.plan(open: open, overdue: overdue) else {
            presentTodoCountState(.none, speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func todoCountLine() -> String {
        let todo = TodoController.shared
        if todo.items.isEmpty { return TodoCountAsk.none }
        let open = todo.open.count
        if open == 0 { return TodoCountAsk.done }
        return TodoCountAsk.line(open: open, overdue: min(todo.overdueCount, open)) ?? TodoCountAsk.none
    }

    private enum TodoCountCard { case none, clear }

    private func presentTodoCountState(_ card: TodoCountCard, speak: Bool) {
        let line = card == .none ? TodoCountAsk.none : TodoCountAsk.done
        let plan = card == .none ? TodoCountDraw.none() : TodoCountDraw.clear()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    func answerClock(speak: Bool) -> TurnResult {
        let parts = ClockAsk.parts(now: Date(), timeZone: .current)
        presentClock(time: parts.time, period: parts.period, speak: speak)
        return TurnResult(spoken: ClockAsk.line(time: parts.time, period: parts.period) ?? "")
    }

    private func presentClock(time: String, period: String, speak: Bool) {
        let line = ClockAsk.line(time: time, period: period) ?? ""
        guard let plan = ClockDraw.plan(time: time, period: period) else {
            if speak, !line.isEmpty { say(line) }
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    func answerNextEvent(speak: Bool) -> TurnResult {
        guard let event = notch.topBar?.nextEvent() else {
            presentNoNextEvent(speak: speak)
            return TurnResult(spoken: NextEventAsk.none)
        }
        let when = NextEventAsk.whenLine(event.start, allDay: event.isAllDay)
        presentNextEvent(title: event.title, when: when, allDay: event.isAllDay, speak: speak)
        return TurnResult(spoken: NextEventAsk.line(title: event.title, when: when, allDay: event.isAllDay) ?? NextEventAsk.none)
    }

    private func presentNextEvent(title: String, when: String, allDay: Bool, speak: Bool) {
        guard let line = NextEventAsk.line(title: title, when: when, allDay: allDay),
              let plan = NextEventDraw.plan(title: title, when: when) else {
            presentNoNextEvent(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func presentNoNextEvent(speak: Bool) {
        let line = NextEventAsk.none
        let plan = NextEventDraw.none()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Joining a meeting says the title and draws it.
    func sayMeeting(title: String, place: String) {
        presentMeeting(title: title, place: place, speak: true)
    }

    /// No meeting is left to join. The screen shows Meeting, then None.
    func sayNoMeeting() {
        presentNoMeeting(speak: true)
    }

    func joinSpokenMeeting(speak: Bool) -> TurnResult {
        guard let event = notch.topBar?.nextMeeting(), event.meetingURL != nil else {
            presentNoMeeting(speak: speak)
            return TurnResult(spoken: MeetingAsk.none)
        }
        let place = MeetingAsk.place(of: event.meetingURL!)
        notch.topBar?.join(event, announce: speak)
        if !speak { presentMeeting(title: event.title, place: place, speak: false) }
        return TurnResult(spoken: MeetingAsk.line(title: event.title, place: place) ?? MeetingAsk.none)
    }

    private func presentMeeting(title: String, place: String, speak: Bool) {
        guard let line = MeetingAsk.line(title: title, place: place),
              let plan = MeetingDraw.plan(title: title, place: place) else {
            presentNoMeeting(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func presentNoMeeting(speak: Bool) {
        let line = MeetingAsk.none
        let plan = MeetingDraw.none()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Reminders field, or a spoken new reminder, says the title and draws it.
    func sayReminder(_ result: RemindersController.AddResult) {
        presentReminder(result, speak: true)
    }

    func addSpokenReminder(_ text: String, speak: Bool) -> TurnResult {
        let result = RemindersController.shared.add(text)
        presentReminder(result, speak: speak)
        return TurnResult(spoken: Self.reminderLine(result))
    }

    private static func reminderLine(_ result: RemindersController.AddResult) -> String {
        switch result {
        case .added(let title, let when): return ReminderAsk.added(title: title, when: when) ?? ReminderAsk.notSaved
        case .access: return ReminderAsk.access
        case .notSaved: return ReminderAsk.notSaved
        }
    }

    private func presentReminder(_ result: RemindersController.AddResult, speak: Bool) {
        let line = Self.reminderLine(result)
        let plan: ReminderDraw?
        switch result {
        case .added(let title, let when): plan = ReminderDraw.plan(title: title, when: when)
        case .access: plan = ReminderDraw.access()
        case .notSaved: plan = ReminderDraw.notSaved()
        }
        buddy.idle()
        guard let plan else {
            if speak { say(line) }
            return
        }
        showExplainPlan(plan, speak: speak)
        if speak { say(line) } else { buddy.showCaption(line); buddy.hideCaption() }
        buddy.showCaption(plan.boltCaption(at: 0))
    }

    func answerBattery(speak: Bool) -> TurnResult {
        guard let battery = notch.topBar?.battery else {
            presentNoBattery(speak: speak)
            return TurnResult(spoken: BatteryAsk.none)
        }
        presentBattery(level: battery.level, charging: battery.charging, pluggedIn: battery.pluggedIn, speak: speak)
        let state = BatteryAsk.state(level: battery.level, charging: battery.charging, pluggedIn: battery.pluggedIn)
        return TurnResult(spoken: BatteryAsk.line(level: battery.level, state: state))
    }

    private func presentBattery(level: Int, charging: Bool, pluggedIn: Bool, speak: Bool) {
        let state = BatteryAsk.state(level: level, charging: charging, pluggedIn: pluggedIn)
        guard let plan = BatteryDraw.plan(level: level, state: state) else {
            presentNoBattery(speak: speak)
            return
        }
        let line = BatteryAsk.line(level: level, state: state)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func presentNoBattery(speak: Bool) {
        let line = BatteryAsk.none
        let plan = BatteryDraw.none()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// A keep-awake session the person started or ended. The notch battery notice stays on the notch.
    func sayKeepAwake(_ speech: KeepAwakeSession.Speech) {
        presentKeepAwake(speech, speak: true)
    }

    func performKeepAwake(_ command: KeepAwakeAsk.Command, speak: Bool) -> TurnResult {
        let session = KeepAwakeSession.shared
        switch command {
        case .startSaved:
            return beginKeepAwake(minutes: session.homeMinutes, speak: speak)
        case .start(let minutes):
            return beginKeepAwake(minutes: minutes, speak: speak)
        case .stop:
            if session.isActive {
                session.end()
                presentKeepAwake(.stopped, speak: speak)
                return TurnResult(spoken: KeepAwakeAsk.stopped)
            }
            presentKeepAwake(.notOn, speak: speak)
            return TurnResult(spoken: KeepAwakeAsk.notOn)
        }
    }

    private func beginKeepAwake(minutes: Int?, speak: Bool) -> TurnResult {
        KeepAwakeSession.shared.start(minutes: minutes)
        if let minutes {
            let length = max(1, minutes)
            presentKeepAwake(.length(length), speak: speak)
            return TurnResult(spoken: KeepAwakeAsk.lengthLine(minutes: length))
        }
        presentKeepAwake(.openEnded, speak: speak)
        return TurnResult(spoken: KeepAwakeAsk.openEnded)
    }

    private func presentKeepAwake(_ speech: KeepAwakeSession.Speech, speak: Bool) {
        let line: String
        let plan: KeepAwakeDraw?
        switch speech {
        case .length(let minutes):
            line = KeepAwakeAsk.lengthLine(minutes: minutes)
            plan = KeepAwakeDraw.plan(minutes: minutes)
        case .openEnded:
            line = KeepAwakeAsk.openEnded
            plan = KeepAwakeDraw.openEnded()
        case .stopped:
            line = KeepAwakeAsk.stopped
            plan = KeepAwakeDraw.stopped()
        case .done:
            line = KeepAwakeAsk.done
            plan = KeepAwakeDraw.done()
        case .notOn:
            line = KeepAwakeAsk.notOn
            plan = KeepAwakeDraw.stopped()
        }
        buddy.idle()
        guard let plan else {
            if speak { say(line) }
            return
        }
        showExplainPlan(plan, speak: speak)
        if speak { say(line) } else { buddy.showCaption(line); buddy.hideCaption() }
        buddy.showCaption(plan.boltCaption(at: 0))
    }

    func answerWeather(speak: Bool) -> TurnResult {
        guard let topBar = notch.topBar, let weather = topBar.weather else {
            presentWeatherNotReady(speak: speak)
            return TurnResult(spoken: WeatherAsk.notReady)
        }
        let celsius = weather.temperature
        let value = topBar.useCelsius ? celsius : celsius * 9 / 5 + 32
        let degrees = Int(value.rounded())
        presentWeather(degrees: degrees, phrase: weather.phrase, place: topBar.weatherPlace, speak: speak)
        let line = WeatherAsk.line(degrees: degrees, phrase: weather.phrase, place: topBar.weatherPlace) ?? WeatherAsk.notReady
        return TurnResult(spoken: line)
    }

    private func presentWeather(degrees: Int, phrase: String, place: String, speak: Bool) {
        guard let line = WeatherAsk.line(degrees: degrees, phrase: phrase, place: place),
              let plan = WeatherDraw.plan(phrase: phrase, temperature: "\(degrees) degrees") else {
            presentWeatherNotReady(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func presentWeatherNotReady(speak: Bool) {
        let line = WeatherAsk.notReady
        let plan = WeatherDraw.notReady()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// A spoken "what's the weather and my agenda" says both and draws them.
    /// It reads the forecast and the events already on the notch. It does not fetch or ask for Calendar.
    func answerWeatherAgendaPickup(speak: Bool) -> TurnResult {
        let pickup = weatherAgendaPickup()
        presentWeatherAgendaPickup(pickup, speak: speak)
        return TurnResult(spoken: pickup.spoken)
    }

    private func presentWeatherAgendaPickup(_ pickup: WeatherAgendaPickup, speak: Bool) {
        let plan = WeatherAgendaPickupDraw.plan(weather: pickup.weatherCard, agenda: pickup.agendaCard)
        deliverExplainPlan(plan, line: pickup.spoken, speak: speak)
    }

    /// The same forecast and remaining events the weather and agenda asks already speak.
    private func weatherAgendaPickup() -> WeatherAgendaPickup {
        let degrees: Int?
        let phrase: String
        let place: String
        if let topBar = notch.topBar, let weather = topBar.weather {
            let celsius = weather.temperature
            let value = topBar.useCelsius ? celsius : celsius * 9 / 5 + 32
            degrees = Int(value.rounded())
            phrase = weather.phrase
            place = topBar.weatherPlace
        } else {
            degrees = nil
            phrase = ""
            place = ""
        }
        let items = upcomingAgenda()
        if let first = items.first {
            let when = NextEventAsk.whenLine(first.start, allDay: first.isAllDay)
            return WeatherAgendaPickupAsk.compose(
                degrees: degrees, phrase: phrase, place: place,
                agendaCount: items.count, agendaTitle: first.title, agendaWhen: when,
                agendaAllDay: first.isAllDay, agendaDenied: notch.topBar?.calendarAccess == .denied
            )
        }
        return WeatherAgendaPickupAsk.compose(
            degrees: degrees, phrase: phrase, place: place,
            agendaCount: 0, agendaTitle: "", agendaWhen: "", agendaAllDay: false,
            agendaDenied: notch.topBar?.calendarAccess == .denied
        )
    }

    /// The notch focus controls, or a spoken focus command, say the session and draw it.
    func sayFocus(_ speech: TopBarModel.FocusSpeech) {
        presentFocus(speech, speak: true)
    }

    func performFocus(_ command: FocusSessionAsk.Command, speak: Bool) -> TurnResult {
        guard let topBar = notch.topBar else {
            let line = FocusSessionAsk.notRunning
            presentFocus(.notRunning, speak: speak)
            return TurnResult(spoken: line)
        }
        let speech: TopBarModel.FocusSpeech
        switch command {
        case .start(let seconds): speech = topBar.beginFocus(seconds: seconds)
        case .pause: speech = topBar.pauseFocusSession()
        case .resume: speech = topBar.resumeFocusSession()
        case .stop: speech = topBar.endFocusSession()
        }
        presentFocus(speech, speak: speak)
        return TurnResult(spoken: Self.focusLine(speech))
    }

    private static func focusLine(_ speech: TopBarModel.FocusSpeech) -> String {
        switch speech {
        case .length(let seconds, let breakTime): return FocusSessionAsk.lengthLine(seconds: seconds, breakTime: breakTime)
        case .paused: return FocusSessionAsk.paused
        case .stopped(let breakTime): return breakTime ? FocusSessionAsk.breakStopped : FocusSessionAsk.focusStopped
        case .notRunning: return FocusSessionAsk.notRunning
        case .focusDone: return FocusSessionAsk.focusDone
        case .breakOver: return FocusSessionAsk.breakOver
        }
    }

    private func presentFocus(_ speech: TopBarModel.FocusSpeech, speak: Bool) {
        let line = Self.focusLine(speech)
        let plan: FocusSessionDraw?
        switch speech {
        case .length(let seconds, let breakTime): plan = FocusSessionDraw.plan(seconds: seconds, breakTime: breakTime)
        case .paused: plan = FocusSessionDraw.paused()
        case .stopped(let breakTime): plan = FocusSessionDraw.stopped(breakTime: breakTime)
        case .notRunning: plan = FocusSessionDraw.ready()
        case .focusDone: plan = FocusSessionDraw.focusDone()
        case .breakOver: plan = FocusSessionDraw.breakOver()
        }
        buddy.idle()
        guard let plan else {
            if speak { say(line) }
            return
        }
        showExplainPlan(plan, speak: speak)
        if speak { say(line) } else { buddy.showCaption(line); buddy.hideCaption() }
        buddy.showCaption(plan.boltCaption(at: 0))
    }

    func answerNowPlaying(speak: Bool) -> TurnResult {
        if let item = notch.topBar?.nowPlaying,
           NowPlayingAsk.line(title: item.title, artist: item.artist, playing: item.isPlaying) != nil {
            presentNowPlaying(title: item.title, artist: item.artist, playing: item.isPlaying, speak: speak)
            let line = NowPlayingAsk.line(title: item.title, artist: item.artist, playing: item.isPlaying) ?? ""
            return TurnResult(spoken: line)
        }
        presentNothingPlaying(speak: speak)
        return TurnResult(spoken: NowPlayingAsk.nothing)
    }

    private func presentNowPlaying(title: String, artist: String, playing: Bool, speak: Bool) {
        guard let line = NowPlayingAsk.line(title: title, artist: artist, playing: playing) else {
            presentNothingPlaying(speak: speak)
            return
        }
        buddy.idle()
        guard let plan = NowPlayingDraw.plan(title: title, artist: artist, playing: playing) else {
            if speak { say(line) }
            return
        }
        showExplainPlan(plan, speak: speak)
        if speak { say(line) } else { buddy.showCaption(line); buddy.hideCaption() }
        buddy.showCaption(plan.boltCaption(at: 0))
    }

    private func presentNothingPlaying(speak: Bool) {
        let line = NowPlayingAsk.nothing
        let plan = NowPlayingDraw.nothing()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// A spoken "what's the volume" says the level and draws it. Changing the volume stays silent.
    func answerVolume(speak: Bool) -> TurnResult {
        presentVolume(speak: speak)
        return TurnResult(spoken: volumeLine())
    }

    private func presentVolume(speak: Bool) {
        guard let device = SystemVolume.defaultOutput(),
              let raw = SystemVolume.volume(device),
              let percent = VolumeLevelAsk.percent(of: Double(raw)) else {
            presentVolumeUnread(speak: speak)
            return
        }
        let muted = SystemVolumeControl.isMuted(device: device) || percent == 0
        guard let line = VolumeLevelAsk.line(percent: percent, muted: muted),
              let plan = VolumeLevelDraw.plan(percent: percent, muted: muted) else {
            presentVolumeUnread(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func volumeLine() -> String {
        guard let device = SystemVolume.defaultOutput(),
              let raw = SystemVolume.volume(device),
              let percent = VolumeLevelAsk.percent(of: Double(raw)) else { return VolumeLevelAsk.unread }
        let muted = SystemVolumeControl.isMuted(device: device) || percent == 0
        return VolumeLevelAsk.line(percent: percent, muted: muted) ?? VolumeLevelAsk.unread
    }

    private func presentVolumeUnread(speak: Bool) {
        let line = VolumeLevelAsk.unread
        let plan = VolumeLevelDraw.unread()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// A spoken "how's the brightness" says the level and draws it. The volume stays on its own card.
    func answerBrightness(speak: Bool) -> TurnResult {
        presentBrightness(speak: speak)
        return TurnResult(spoken: brightnessLine())
    }

    private func presentBrightness(speak: Bool) {
        guard let raw = DisplayBrightness.main(),
              let percent = BrightnessLevelAsk.percent(of: raw),
              let line = BrightnessLevelAsk.line(percent: percent),
              let plan = BrightnessLevelDraw.plan(percent: percent) else {
            presentBrightnessUnread(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func brightnessLine() -> String {
        guard let raw = DisplayBrightness.main(),
              let percent = BrightnessLevelAsk.percent(of: raw) else { return BrightnessLevelAsk.unread }
        return BrightnessLevelAsk.line(percent: percent) ?? BrightnessLevelAsk.unread
    }

    private func presentBrightnessUnread(speak: Bool) {
        let line = BrightnessLevelAsk.unread
        let plan = BrightnessLevelDraw.unread()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The agenda list, or a spoken "what's on my agenda", says what is left and draws it.
    func sayAgenda() {
        presentAgenda(speak: true)
    }

    func answerAgenda(speak: Bool) -> TurnResult {
        presentAgenda(speak: speak)
        return TurnResult(spoken: agendaLine())
    }

    private func upcomingAgenda(now: Date = Date()) -> [TopBarModel.CalendarItem] {
        (notch.topBar?.events ?? []).filter { $0.end > now && AgendaAsk.cardTitle($0.title, limit: 200) != nil }
            .sorted { $0.start < $1.start }
    }

    private func presentAgenda(speak: Bool) {
        let items = upcomingAgenda()
        if items.isEmpty {
            if notch.topBar?.calendarAccess == .denied {
                presentAgendaState(.access, speak: speak)
            } else {
                presentAgendaState(.clear, speak: speak)
            }
            return
        }
        let first = items[0]
        let when = NextEventAsk.whenLine(first.start, allDay: first.isAllDay)
        guard let line = AgendaAsk.line(count: items.count, title: first.title, when: when, allDay: first.isAllDay),
              let plan = AgendaDraw.plan(count: items.count, title: first.title, when: when, allDay: first.isAllDay) else {
            presentAgendaState(.clear, speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func agendaLine() -> String {
        let items = upcomingAgenda()
        if items.isEmpty {
            return notch.topBar?.calendarAccess == .denied ? AgendaAsk.access : AgendaAsk.clear
        }
        let first = items[0]
        let when = NextEventAsk.whenLine(first.start, allDay: first.isAllDay)
        return AgendaAsk.line(count: items.count, title: first.title, when: when, allDay: first.isAllDay) ?? AgendaAsk.clear
    }

    private enum AgendaCard { case clear, access }

    private func presentAgendaState(_ card: AgendaCard, speak: Bool) {
        let line = card == .clear ? AgendaAsk.clear : AgendaAsk.access
        let plan = card == .clear ? AgendaDraw.clear() : AgendaDraw.access()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The shelf page, or a spoken "what's on my shelf", says the files and draws them.
    func sayShelf() {
        presentShelf(speak: true)
    }

    func answerShelf(speak: Bool) -> TurnResult {
        presentShelf(speak: speak)
        return TurnResult(spoken: shelfLine())
    }

    private func newestShelfName() -> (count: Int, name: String) {
        let items = (notch.topBar?.shelf ?? []).sorted { $0.addedAt > $1.addedAt }
        return (items.count, items.first?.name ?? "")
    }

    private func presentShelf(speak: Bool) {
        let facts = newestShelfName()
        guard let line = ShelfAsk.line(count: facts.count, name: facts.name),
              let plan = ShelfDraw.plan(count: facts.count, name: facts.name) else {
            presentShelfEmpty(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func shelfLine() -> String {
        let facts = newestShelfName()
        return ShelfAsk.line(count: facts.count, name: facts.name) ?? ShelfAsk.empty
    }

    private func presentShelfEmpty(speak: Bool) {
        let line = ShelfAsk.empty
        let plan = ShelfDraw.empty()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The weather page, or a spoken "will it rain", says when the rain arrives and draws it.
    func sayRain() {
        presentRain(speak: true)
    }

    func answerRain(speak: Bool) -> TurnResult {
        presentRain(speak: speak)
        return TurnResult(spoken: rainLine())
    }

    private enum RainCard { case now, none, notReady, soon(Int) }

    private func rainCard(now: Date = Date()) -> RainCard {
        guard let weather = notch.topBar?.weather else { return .notReady }
        switch weather.sky {
        case .rain, .drizzle, .storm: return .now
        default: break
        }
        guard let hour = weather.rainSoon(after: now),
              let minutes = RainAsk.minutes(until: hour.time, now: now) else { return .none }
        return .soon(minutes)
    }

    private func presentRain(speak: Bool) {
        switch rainCard() {
        case .now:
            presentRainState(line: RainAsk.now, plan: RainDraw.now(), speak: speak)
        case .none:
            presentRainState(line: RainAsk.none, plan: RainDraw.none(), speak: speak)
        case .notReady:
            presentRainState(line: RainAsk.notReady, plan: RainDraw.notReady(), speak: speak)
        case .soon(let minutes):
            guard let line = RainAsk.line(minutes: minutes), let plan = RainDraw.plan(minutes: minutes) else {
                presentRainState(line: RainAsk.none, plan: RainDraw.none(), speak: speak)
                return
            }
            presentRainState(line: line, plan: plan, speak: speak)
        }
    }

    private func rainLine() -> String {
        switch rainCard() {
        case .now: return RainAsk.now
        case .none: return RainAsk.none
        case .notReady: return RainAsk.notReady
        case .soon(let minutes): return RainAsk.line(minutes: minutes) ?? RainAsk.none
        }
    }

    private func presentRainState(line: String, plan: RainDraw, speak: Bool) {
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The week grid, or a spoken "what's my week", says the week and draws the count.
    func sayWeek() {
        presentWeek(speak: true)
    }

    func answerWeek(speak: Bool) -> TurnResult {
        presentWeek(speak: speak)
        return TurnResult(spoken: weekLine())
    }

    private func weekFacts(now: Date = Date()) -> (week: Int, month: String, count: Int)? {
        let calendar = ZeusDates.calendar()
        guard let parts = WeekAsk.parts(now: now, calendar: calendar) else { return nil }
        let topBar = notch.topBar
        let starts = (topBar?.events ?? []).map(\.start) + (topBar?.calendarEvents ?? []).map(\.start)
        let count = WeekAsk.count(starts: starts, now: now, calendar: calendar)
        return (parts.week, parts.month, count)
    }

    private func presentWeek(speak: Bool) {
        guard let facts = weekFacts() else {
            presentWeekAccess(speak: speak)
            return
        }
        if facts.count == 0, notch.topBar?.calendarAccess == .denied {
            presentWeekAccess(speak: speak)
            return
        }
        guard let line = WeekAsk.line(week: facts.week, month: facts.month, count: facts.count),
              let plan = WeekDraw.plan(week: facts.week, month: facts.month, count: facts.count) else {
            presentWeekAccess(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func weekLine() -> String {
        guard let facts = weekFacts() else { return WeekAsk.access }
        if facts.count == 0, notch.topBar?.calendarAccess == .denied { return WeekAsk.access }
        return WeekAsk.line(week: facts.week, month: facts.month, count: facts.count) ?? WeekAsk.access
    }

    private func presentWeekAccess(speak: Bool) {
        let line = WeekAsk.access
        let plan = WeekDraw.access()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The clipboard page, or a spoken "how many clips", says the count and draws the kind.
    /// The words on the clipboard stay off the card.
    func sayClipboard() {
        presentClipboard(speak: true)
    }

    func answerClipboard(speak: Bool) -> TurnResult {
        presentClipboard(speak: speak)
        return TurnResult(spoken: clipboardLine())
    }

    private func clipboardFacts() -> (count: Int, kind: String) {
        let entries = notch.topBar?.clipboard.entries ?? []
        let kind: String
        switch entries.first?.kind {
        case .text: kind = "text"
        case .link: kind = "link"
        case .image: kind = "image"
        case .file: kind = "file"
        case nil: kind = ""
        }
        return (entries.count, kind)
    }

    private func presentClipboard(speak: Bool) {
        let facts = clipboardFacts()
        guard let line = ClipboardCountAsk.line(count: facts.count, kind: facts.kind),
              let plan = ClipboardCountDraw.plan(count: facts.count, kind: facts.kind) else {
            presentClipboardEmpty(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func clipboardLine() -> String {
        let facts = clipboardFacts()
        return ClipboardCountAsk.line(count: facts.count, kind: facts.kind) ?? ClipboardCountAsk.empty
    }

    private func presentClipboardEmpty(speak: Bool) {
        let line = ClipboardCountAsk.empty
        let plan = ClipboardCountDraw.empty()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// A spoken "what's in front" says the app name and draws it. The window title stays off the card.
    func answerFront(speak: Bool) -> TurnResult {
        presentFront(speak: speak)
        return TurnResult(spoken: frontLine())
    }

    /// The front app's name only. The window title is not read.
    private func frontAppName() -> String {
        NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
    }

    private func presentFront(speak: Bool) {
        let name = frontAppName()
        guard let line = FrontAppAsk.line(name: name), let plan = FrontAppDraw.plan(name: name) else {
            presentFrontUnseen(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func frontLine() -> String {
        FrontAppAsk.line(name: frontAppName()) ?? FrontAppAsk.unseen
    }

    private func presentFrontUnseen(speak: Bool) {
        let line = FrontAppAsk.unseen
        let plan = FrontAppDraw.unseen()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// A spoken Caps Lock ask says On or Off and draws it. The notch cue shows the same flag.
    func answerCaps(speak: Bool) -> TurnResult {
        presentCaps(speak: speak)
        return TurnResult(spoken: capsLine())
    }

    private func capsLockOn() -> Bool {
        NSEvent.modifierFlags.contains(.capsLock)
    }

    private func presentCaps(speak: Bool) {
        let on = capsLockOn()
        let line = CapsLockAsk.line(on: on)
        let plan = CapsLockDraw.plan(on: on)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func capsLine() -> String {
        CapsLockAsk.line(on: capsLockOn())
    }

    /// The Focus page, or a spoken "how many rounds", says how many finished today.
    func sayRounds() {
        presentRounds(speak: true)
    }

    func answerRounds(speak: Bool) -> TurnResult {
        presentRounds(speak: speak)
        return TurnResult(spoken: roundsLine())
    }

    private func roundsToday() -> Int {
        notch.topBar?.focus.roundsToday() ?? 0
    }

    private func presentRounds(speak: Bool) {
        let count = roundsToday()
        guard let line = FocusRoundsAsk.line(count: count), let plan = FocusRoundsDraw.plan(count: count) else {
            presentRoundsNone(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func roundsLine() -> String {
        FocusRoundsAsk.line(count: roundsToday()) ?? FocusRoundsAsk.none
    }

    private func presentRoundsNone(speak: Bool) {
        let line = FocusRoundsAsk.none
        let plan = FocusRoundsDraw.none()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The dictation page, or a spoken "how many words today", says the count.
    /// The dictated words stay off the card.
    func sayWords() {
        presentWords(speak: true)
    }

    func answerWords(speak: Bool) -> TurnResult {
        presentWords(speak: speak)
        return TurnResult(spoken: wordsLine())
    }

    /// Words dictated since local midnight. The text of each dictation is not read.
    private func dictatedWordsToday() -> Int {
        let history = notch.topBar?.dictationHistory ?? []
        let start = Calendar.current.startOfDay(for: Date())
        return history.filter { $0.datetime >= start }.reduce(0) { $0 + $1.wordCount }
    }

    private func presentWords(speak: Bool) {
        let count = dictatedWordsToday()
        guard let line = DictationWordsAsk.line(count: count), let plan = DictationWordsDraw.plan(count: count) else {
            presentWordsNone(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func wordsLine() -> String {
        DictationWordsAsk.line(count: dictatedWordsToday()) ?? DictationWordsAsk.none
    }

    private func presentWordsNone(speak: Bool) {
        let line = DictationWordsAsk.none
        let plan = DictationWordsDraw.none()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Scribe or Recordly page, or a spoken "are you recording", says who is capturing.
    /// The words being captured stay off the card.
    func sayRecording() {
        presentRecording(.any, speak: true)
    }

    func answerRecording(_ who: RecordingAsk.Who, speak: Bool) -> TurnResult {
        presentRecording(who, speak: speak)
        return TurnResult(spoken: recordingLine(who))
    }

    private static func recordingSeconds(_ interval: TimeInterval) -> Int {
        guard interval.isFinite, interval > 0 else { return 0 }
        let whole = interval.rounded(.down)
        guard whole < Double(Int.max) else { return 0 }
        return Int(whole)
    }

    private func recordingFacts() -> (scribe: Bool, recordly: Bool, seconds: Int) {
        let scribeOn = ScribeController.shared.isRecording
        let recordlyOn = RecordlyController.shared.isRecording
        let seconds: Int
        if scribeOn {
            seconds = Self.recordingSeconds(ScribeController.shared.elapsed)
        } else if recordlyOn {
            seconds = Self.recordingSeconds(RecordlyController.shared.elapsed)
        } else {
            seconds = 0
        }
        return (scribeOn, recordlyOn, seconds)
    }

    private func presentRecording(_ who: RecordingAsk.Who, speak: Bool) {
        let facts = recordingFacts()
        let line = RecordingAsk.line(who: who, scribe: facts.scribe, recordly: facts.recordly, seconds: facts.seconds)
        let plan = RecordingStatusDraw.plan(who: who, scribe: facts.scribe, recordly: facts.recordly, seconds: facts.seconds)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func recordingLine(_ who: RecordingAsk.Who) -> String {
        let facts = recordingFacts()
        return RecordingAsk.line(who: who, scribe: facts.scribe, recordly: facts.recordly, seconds: facts.seconds)
    }

    /// The Appearance page, or a spoken "is dark mode on", says whether the Mac is dark.
    func sayDarkMode() {
        presentDarkMode(speak: true)
    }

    func answerDarkMode(speak: Bool) -> TurnResult {
        presentDarkMode(speak: speak)
        return TurnResult(spoken: darkModeLine())
    }

    /// Nil when macOS has no light-or-dark match.
    private func macIsDark() -> Bool? {
        let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        if match == .darkAqua { return true }
        if match == .aqua { return false }
        return nil
    }

    private func presentDarkMode(speak: Bool) {
        guard let dark = macIsDark() else {
            presentDarkModeUnread(speak: speak)
            return
        }
        let line = DarkModeAsk.line(dark: dark)
        let plan = DarkModeDraw.plan(dark: dark)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func darkModeLine() -> String {
        guard let dark = macIsDark() else { return DarkModeAsk.unread }
        return DarkModeAsk.line(dark: dark)
    }

    private func presentDarkModeUnread(speak: Bool) {
        let line = DarkModeAsk.unread
        let plan = DarkModeDraw.unread()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Tiling page, or a spoken "is tiling on", says the same word the page shows.
    func sayTiling() {
        presentTiling(speak: true)
    }

    func answerTiling(speak: Bool) -> TurnResult {
        presentTiling(speak: speak)
        return TurnResult(spoken: tilingLine())
    }

    private func tilingState() -> TilingStatusAsk.State {
        switch TilingController.shared.phase {
        case .off: .off
        case .running: .on
        case .paused: .paused
        case .needsAccessibility: .access
        case .keyClash: .clash
        case .keysUnavailable: .keys
        }
    }

    private func presentTiling(speak: Bool) {
        let state = tilingState()
        let line = TilingStatusAsk.line(state)
        let plan = TilingStatusDraw.plan(state)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func tilingLine() -> String {
        TilingStatusAsk.line(tilingState())
    }

    /// The Recordly page, or a spoken "how many screens", says the count and the display in use.
    func sayScreens() {
        presentScreens(speak: true)
    }

    func answerScreens(speak: Bool) -> TurnResult {
        presentScreens(speak: speak)
        return TurnResult(spoken: screensLine())
    }

    /// The displays attached now, and the name of the one under the pointer.
    private func screenFacts() -> (count: Int, name: String) {
        let screens = NSScreen.screens
        let pointer = NSEvent.mouseLocation
        let current = screens.first { $0.frame.contains(pointer) } ?? NSScreen.main ?? screens.first
        return (screens.count, current?.localizedName ?? "")
    }

    private func presentScreens(speak: Bool) {
        let facts = screenFacts()
        guard let line = ScreenCountAsk.line(count: facts.count, name: facts.name),
              let plan = ScreenCountDraw.plan(count: facts.count, name: facts.name) else {
            presentScreensUnseen(speak: speak)
            return
        }
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func screensLine() -> String {
        let facts = screenFacts()
        return ScreenCountAsk.line(count: facts.count, name: facts.name) ?? ScreenCountAsk.unseen
    }

    private func presentScreensUnseen(speak: Bool) {
        let line = ScreenCountAsk.unseen
        let plan = ScreenCountDraw.unseen()
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Music page, or a spoken "are my earbuds connected", says whether the output is Bluetooth.
    func sayEarbuds() {
        presentEarbuds(speak: true)
    }

    func answerEarbuds(speak: Bool) -> TurnResult {
        presentEarbuds(speak: speak)
        return TurnResult(spoken: earbudsLine())
    }

    /// The sound output now. A missing device is unread. Speakers are disconnected, and their name stays off the card.
    private func earbudFacts() -> (connected: Bool?, name: String) {
        let link = EarbudsOutputWatch.currentLink()
        guard link.seen else { return (nil, "") }
        guard link.connected else { return (false, "") }
        guard !MeetingState.hideDetails else { return (true, "") }
        return (true, EarbudsName.display(link.name, hideDetails: false))
    }

    private func presentEarbuds(speak: Bool) {
        let facts = earbudFacts()
        let line = EarbudsStatusAsk.line(connected: facts.connected, name: facts.name)
        let plan = EarbudsStatusDraw.plan(connected: facts.connected, name: facts.name)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func earbudsLine() -> String {
        let facts = earbudFacts()
        return EarbudsStatusAsk.line(connected: facts.connected, name: facts.name)
    }

    /// The Usage page, or a spoken "how much did I use today", says today's tokens.
    func sayUsage() {
        presentUsage(speak: true)
    }

    func answerUsage(speak: Bool) -> TurnResult {
        presentUsage(speak: speak)
        return TurnResult(spoken: usageLine())
    }

    /// The Usage tab's providers. An empty list means the logs have not been read yet.
    private func usageFacts() -> [UsageTodayFact] {
        UsageModel.shared.providers.map {
            UsageTodayFact(name: $0.provider.title, today: $0.todayTokens, hasData: $0.hasData)
        }
    }

    private func presentUsage(speak: Bool) {
        let facts = usageFacts()
        let line = UsageTodayAsk.line(facts: facts)
        let plan = UsageTodayDraw.plan(facts: facts)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func usageLine() -> String {
        UsageTodayAsk.line(facts: usageFacts())
    }

    /// The teleprompter, or a spoken "how's the prompter", says the counts or the rolling word.
    func sayScript() {
        let facts = scriptFacts(countsOnly: false)
        presentScript(facts, speak: true)
    }

    func answerScript(_ transcript: String, speak: Bool) -> TurnResult {
        let facts = scriptFacts(countsOnly: PrompterAsk.wantsCounts(transcript))
        presentScript(facts, speak: speak)
        return TurnResult(spoken: PrompterAsk.line(seen: facts.seen, words: facts.words, cues: facts.cues, live: facts.live))
    }

    /// The script counts, and the status word while the prompter is rolling. The text stays off.
    private func scriptFacts(countsOnly: Bool) -> (seen: Bool, words: Int, cues: Int, live: String?) {
        guard let top = notch.topBar else { return (false, 0, 0, nil) }
        let script = PrompterScript(top.script)
        let live = countsOnly ? nil : scriptLive(top)
        return (true, script.wordCount, script.cues.count, live)
    }

    /// The same word the rolling page shows. Idle stays on the counts.
    private func scriptLive(_ top: TopBarModel) -> String? {
        let roll = top.roll
        switch roll.phase {
        case .idle: return nil
        case .countdown: return "Get ready"
        case .paused: return "Paused"
        case .finished: return "The end"
        case .rolling:
            if top.prompterHovered { return "Holding" }
            if roll.voiceFollow, !roll.isSpeaking() { return "Waiting for you" }
            return "Rolling"
        }
    }

    private func presentScript(_ facts: (seen: Bool, words: Int, cues: Int, live: String?), speak: Bool) {
        let line = PrompterAsk.line(seen: facts.seen, words: facts.words, cues: facts.cues, live: facts.live)
        let plan = PrompterDraw.plan(seen: facts.seen, words: facts.words, cues: facts.cues, live: facts.live)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Insomnia page, or a spoken "how's the lid", says the lid line the page shows.
    func sayLid() {
        presentLid(speak: true)
    }

    func answerLid(speak: Bool) -> TurnResult {
        presentLid(speak: speak)
        return TurnResult(spoken: lidLine())
    }

    private func presentLid(speak: Bool) {
        let word = InsomniaController.shared.lidText
        let line = LidStatusAsk.line(word: word)
        let plan = LidStatusDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func lidLine() -> String {
        LidStatusAsk.line(word: InsomniaController.shared.lidText)
    }

    /// The Music page, or a spoken "where is the sound going", names the marked output.
    func sayOutput() {
        presentOutput(speak: true)
    }

    func answerOutput(speak: Bool) -> TurnResult {
        presentOutput(speak: speak)
        return TurnResult(spoken: outputLine())
    }

    /// The output the menu marks. Blank when none is marked.
    private func outputName() -> String {
        OutputDevices.all().first { $0.isDefault }?.name ?? ""
    }

    private func presentOutput(speak: Bool) {
        let name = outputName()
        let line = OutputAsk.line(name: name)
        let plan = OutputDraw.plan(name: name)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func outputLine() -> String {
        OutputAsk.line(name: outputName())
    }

    /// The dictation page, or a spoken "is dictation on", says the phase. The heard words stay off.
    func sayDictation() {
        presentDictation(speak: true)
    }

    func answerDictation(speak: Bool) -> TurnResult {
        presentDictation(speak: speak)
        return TurnResult(spoken: dictationLine())
    }

    /// The phase the dictation page shows. The partial transcript is not included.
    private func dictationFacts() -> (seen: Bool, phase: String, mode: String) {
        guard let top = notch.topBar else { return (false, "", "") }
        switch top.dictationPhase {
        case .idle, .done: return (true, "Ready", "")
        case .listening: return (true, "Listening", top.dictationModeName)
        case .transcribing: return (true, "Transcribing", "")
        case .rewriting: return (true, "Polishing", top.dictationModeName)
        case .failed: return (true, "Failed", "")
        }
    }

    private func presentDictation(speak: Bool) {
        let facts = dictationFacts()
        let line = DictationLiveAsk.line(seen: facts.seen, phase: facts.phase, mode: facts.mode)
        let plan = DictationLiveDraw.plan(seen: facts.seen, phase: facts.phase, mode: facts.mode)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func dictationLine() -> String {
        let facts = dictationFacts()
        return DictationLiveAsk.line(seen: facts.seen, phase: facts.phase, mode: facts.mode)
    }

    /// The Polyglot page, or a spoken "is translation on", says the phase and the language.
    func sayPolyglot() {
        presentPolyglot(speak: true)
    }

    func answerPolyglot(speak: Bool) -> TurnResult {
        presentPolyglot(speak: speak)
        return TurnResult(spoken: polyglotLine())
    }

    /// The word the Polyglot page shows, and the language it translates to. Captions stay off.
    private func polyglotFacts() -> (phase: String, language: String) {
        let polyglot = PolyglotController.shared
        let phase: String
        if polyglot.isStarting { phase = PolyglotStatusAsk.starting }
        else if polyglot.isListening { phase = "Listening" }
        else { phase = "Ready" }
        return (phase, PolyglotLanguage.name(for: polyglot.settings.target))
    }

    private func presentPolyglot(speak: Bool) {
        let facts = polyglotFacts()
        let line = PolyglotStatusAsk.line(seen: true, phase: facts.phase, language: facts.language)
        let plan = PolyglotStatusDraw.plan(seen: true, phase: facts.phase, language: facts.language)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func polyglotLine() -> String {
        let facts = polyglotFacts()
        return PolyglotStatusAsk.line(seen: true, phase: facts.phase, language: facts.language)
    }

    /// The Chat page, or a spoken "how many chats", says the count. Titles stay off.
    func sayChats() {
        presentChats(countsOnly: false, speak: true)
    }

    func answerChats(_ transcript: String, speak: Bool) -> TurnResult {
        let countsOnly = ChatCountAsk.wantsCount(transcript)
        presentChats(countsOnly: countsOnly, speak: speak)
        let chat = ChatModel.shared
        return TurnResult(spoken: ChatCountAsk.line(writing: chat.isSending, count: chat.conversations.count, countsOnly: countsOnly))
    }

    private func presentChats(countsOnly: Bool, speak: Bool) {
        let chat = ChatModel.shared
        let writing = chat.isSending
        let count = chat.conversations.count
        let line = ChatCountAsk.line(writing: writing, count: count, countsOnly: countsOnly)
        let plan = ChatCountDraw.plan(writing: writing, count: count, countsOnly: countsOnly)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Insomnia page, or a spoken "how's the heat", says the heat word the page shows.
    func sayHeat() {
        presentHeat(speak: true)
    }

    func answerHeat(speak: Bool) -> TurnResult {
        presentHeat(speak: speak)
        return TurnResult(spoken: heatLine())
    }

    private func presentHeat(speak: Bool) {
        let word = InsomniaController.shared.heatText
        let line = HeatAsk.line(word: word)
        let plan = HeatDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func heatLine() -> String {
        HeatAsk.line(word: InsomniaController.shared.heatText)
    }

    /// Voice settings, or a spoken "is Hey Zeus on", says the pill the card shows.
    func sayHeyZeus() {
        presentHeyZeus(speak: true)
    }

    func answerHeyZeus(speak: Bool) -> TurnResult {
        presentHeyZeus(speak: speak)
        return TurnResult(spoken: heyZeusLine())
    }

    private func presentHeyZeus(speak: Bool) {
        let word = heyZeusWord()
        let line = HeyZeusAsk.line(word: word)
        let plan = HeyZeusDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same short word the Settings pill shows. A pause reason stays off the card.
    private func heyZeusWord() -> String {
        let wake = WakeWordController.shared
        if !wake.enabled { return "Off" }
        if wake.listening { return "Listening" }
        if wake.needsPermissions {
            return VoicePermissions.access == .needsPrompt ? "Not asked yet" : "Denied"
        }
        return "Paused"
    }

    private func heyZeusLine() -> String {
        HeyZeusAsk.line(word: heyZeusWord())
    }

    /// The Privacy card, or a spoken "how's face presence", says the status word the card shows.
    func sayFace() {
        presentFace(speak: true)
    }

    func answerFace(speak: Bool) -> TurnResult {
        presentFace(speak: speak)
        return TurnResult(spoken: faceLine())
    }

    private func presentFace(speak: Bool) {
        let word = faceWord()
        let line = FaceAsk.line(word: word)
        let plan = FaceDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same word the status row shows. A face name is not read.
    private func faceWord() -> String {
        let controller = FacePresenceController.shared
        return controller.machine.status(at: controller.environment.uptime()).word
    }

    private func faceLine() -> String {
        FaceAsk.line(word: faceWord())
    }

    /// The Continuity tab, or a spoken "where's my keyboard", says where the input is.
    func sayBeamerPlace() {
        presentBeamerPlace(speak: true)
    }

    func answerBeamerPlace(speak: Bool) -> TurnResult {
        presentBeamerPlace(speak: speak)
        return TurnResult(spoken: beamerPlaceLine())
    }

    private func presentBeamerPlace(speak: Bool) {
        let place = beamerPlace()
        let line = BeamerPlaceAsk.line(phase: place.phase, name: place.name)
        let plan = BeamerPlaceDraw.plan(phase: place.phase, name: place.name)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same place the Continuity headline means. A pause still wins over a crossed link.
    private func beamerPlace() -> (phase: String, name: String) {
        let status = BeamerModel.shared.status
        switch status.availability {
        case .notInstalled: return ("Not installed", "")
        case .notRunning: return ("Not running", "")
        case .needsPermission: return ("Needs access", "")
        case .ready:
            if status.paused == true { return ("Paused", "") }
            switch status.link {
            case .idle: return ("This Mac", "")
            case .driving(let name): return ("Driving", name)
            case .drivenBy(let name): return ("Driven", name)
            }
        }
    }

    private func beamerPlaceLine() -> String {
        let place = beamerPlace()
        return BeamerPlaceAsk.line(phase: place.phase, name: place.name)
    }

    /// Voice settings, or a spoken "which voice", says the Speaks with choice.
    func sayVoiceChoice() {
        presentVoiceChoice(speak: true)
    }

    func answerVoiceChoice(speak: Bool) -> TurnResult {
        presentVoiceChoice(speak: speak)
        return TurnResult(spoken: voiceChoiceLine())
    }

    private func presentVoiceChoice(speak: Bool) {
        let word = voiceChoiceWord()
        let line = VoiceChoiceAsk.line(word: word)
        let plan = VoiceChoiceDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same choice the Speaks with menu shows. A key is not read.
    private func voiceChoiceWord() -> String {
        let voice = VoiceSettings.shared
        return voice.engineAuto ? VoiceChoiceAsk.automatic : voice.ttsProvider.title
    }

    private func voiceChoiceLine() -> String {
        VoiceChoiceAsk.line(word: voiceChoiceWord())
    }

    /// The license row, or a spoken "how's my license", says the title the row shows.
    func sayLicense() {
        presentLicense(speak: true)
    }

    func answerLicense(speak: Bool) -> TurnResult {
        presentLicense(speak: speak)
        return TurnResult(spoken: licenseLine())
    }

    private func presentLicense(speak: Bool) {
        let word = LicenseManager.shared.statusTitle
        let line = LicenseAsk.line(word: word)
        let plan = LicenseDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func licenseLine() -> String {
        LicenseAsk.line(word: LicenseManager.shared.statusTitle)
    }

    /// Permissions, or a spoken "can you see the screen", says whether screen recording is allowed.
    func sayScreenRecording() {
        presentScreenRecording(speak: true)
    }

    func answerScreenRecording(speak: Bool) -> TurnResult {
        presentScreenRecording(speak: speak)
        return TurnResult(spoken: screenRecordingLine())
    }

    private func presentScreenRecording(speak: Bool) {
        let word = screenRecordingWord()
        let line = ScreenRecordingAsk.line(word: word)
        let plan = ScreenRecordingDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same word the Screen Recording row shows. This does not ask macOS.
    private func screenRecordingWord() -> String {
        switch PermissionsModel.CaptureAccess.live.screen() {
        case .authorized: "Allowed"
        case .denied: "Denied"
        case .notDetermined: "Not asked yet"
        }
    }

    private func screenRecordingLine() -> String {
        ScreenRecordingAsk.line(word: screenRecordingWord())
    }

    /// Privacy, or a spoken "can you drive", says how much Zeus may do on its own. It does not start a drive.
    func sayDriveAutonomy() {
        presentDriveAutonomy(speak: true)
    }

    func answerDriveAutonomy(speak: Bool) -> TurnResult {
        presentDriveAutonomy(speak: speak)
        return TurnResult(spoken: driveAutonomyLine())
    }

    private func presentDriveAutonomy(speak: Bool) {
        let word = driveAutonomyWord()
        let line = DriveAutonomyAsk.line(word: word)
        let plan = DriveAutonomyDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same title the Privacy menu shows. An unknown stored value uses the default.
    private func driveAutonomyWord() -> String {
        DriveController.autonomy.title
    }

    private func driveAutonomyLine() -> String {
        DriveAutonomyAsk.line(word: driveAutonomyWord())
    }

    /// General, or a spoken "where's the notch", says which screens show it. It does not move the notch.
    func sayNotchPlace() {
        presentNotchPlace(speak: true)
    }

    func answerNotchPlace(speak: Bool) -> TurnResult {
        presentNotchPlace(speak: speak)
        return TurnResult(spoken: notchPlaceLine())
    }

    private func presentNotchPlace(speak: Bool) {
        let word = notchPlaceWord()
        let line = NotchPlaceAsk.line(word: word)
        let plan = NotchPlaceDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same title the General menu shows. An unknown stored value uses the built-in display.
    private func notchPlaceWord() -> String {
        NotchDisplayMode(label: SettingsStore.shared.string("notch.displays")).rawValue
    }

    private func notchPlaceLine() -> String {
        NotchPlaceAsk.line(word: notchPlaceWord())
    }

    /// Assistant, or a spoken "what's the pointing key", says which keys point. It does not start a turn.
    func sayPointingKeys() {
        presentPointingKeys(speak: true)
    }

    func answerPointingKeys(speak: Bool) -> TurnResult {
        presentPointingKeys(speak: speak)
        return TurnResult(spoken: pointingKeysLine())
    }

    private func presentPointingKeys(speak: Bool) {
        let word = pointingKeysWord()
        let line = PointingKeysAsk.line(word: word)
        let plan = PointingKeysDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same title the Pointing keys menu shows.
    private func pointingKeysWord() -> String {
        PointingSettings.shortcutName
    }

    private func pointingKeysLine() -> String {
        PointingKeysAsk.line(word: pointingKeysWord())
    }

    /// Shortcuts, or a spoken "what's the chat shortcut", says how the chat window opens. It does not open the window.
    func sayChatShortcut() {
        presentChatShortcut(speak: true)
    }

    func answerChatShortcut(speak: Bool) -> TurnResult {
        presentChatShortcut(speak: speak)
        return TurnResult(spoken: chatShortcutLine())
    }

    private func presentChatShortcut(speak: Bool) {
        let word = chatShortcutWord()
        let line = ChatShortcutAsk.line(word: word)
        let plan = ChatShortcutDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same title the Shortcuts menu shows.
    private func chatShortcutWord() -> String {
        ChatHotkeyMonitor.shared.hotkey.menuTitle
    }

    private func chatShortcutLine() -> String {
        ChatShortcutAsk.line(word: chatShortcutWord())
    }

    /// Assistant, or a spoken "who answers", says the provider. It does not read a key.
    func sayProvider() {
        presentProvider(speak: true)
    }

    func answerProvider(speak: Bool) -> TurnResult {
        presentProvider(speak: speak)
        return TurnResult(spoken: providerLine())
    }

    private func presentProvider(speak: Bool) {
        let word = providerWord()
        let line = ProviderAsk.line(word: word)
        let plan = ProviderDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same title the Provider menu shows. A key stays off the card.
    private func providerWord() -> String {
        SettingsStore.shared.string("assistant.provider")
    }

    private func providerLine() -> String {
        ProviderAsk.line(word: providerWord())
    }

    /// Appearance, or a spoken "where's the music from", says which player the notch follows. It does not start playback.
    func sayMusicSource() {
        presentMusicSource(speak: true)
    }

    func answerMusicSource(speak: Bool) -> TurnResult {
        presentMusicSource(speak: speak)
        return TurnResult(spoken: musicSourceLine())
    }

    private func presentMusicSource(speak: Bool) {
        let word = musicSourceWord()
        let line = MusicSourceAsk.line(word: word)
        let plan = MusicSourceDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same title the Show music from menu uses. An unknown stored value follows any player.
    private func musicSourceWord() -> String {
        NowPlayingArbiter.Follow(label: SettingsStore.shared.string(NowPlayingHub.followSettingID)).label
    }

    private func musicSourceLine() -> String {
        MusicSourceAsk.line(word: musicSourceWord())
    }

    /// Appearance, or a spoken "what's the card style", says the selected look. It does not change it.
    func sayCardStyle() {
        presentCardStyle(speak: true)
    }

    func answerCardStyle(speak: Bool) -> TurnResult {
        presentCardStyle(speak: speak)
        return TurnResult(spoken: cardStyleLine())
    }

    private func presentCardStyle(speak: Bool) {
        let word = cardStyleWord()
        let line = CardStyleAsk.line(word: word)
        let plan = CardStyleDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same title the selected picture uses. An unknown stored value is Liquid Glass.
    private func cardStyleWord() -> String {
        CardFinish.resolve(SettingsStore.shared.string("appearance.cardStyle")).rawValue
    }

    private func cardStyleLine() -> String {
        CardStyleAsk.line(word: cardStyleWord())
    }

    /// The pointer row, or a spoken "when do you show up", says when Zeus appears. It does not change that.
    func sayPointerBuddy() {
        presentPointerBuddy(speak: true)
    }

    func answerPointerBuddy(speak: Bool) -> TurnResult {
        presentPointerBuddy(speak: speak)
        return TurnResult(spoken: pointerBuddyLine())
    }

    private func presentPointerBuddy(speak: Bool) {
        let word = pointerBuddyWord()
        let line = PointerBuddyAsk.line(word: word)
        let plan = PointerBuddyDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same title the pointer menu uses. An unknown stored value is When I call him.
    private func pointerBuddyWord() -> String {
        BuddyPreference.shared.show.title
    }

    private func pointerBuddyLine() -> String {
        PointerBuddyAsk.line(word: pointerBuddyWord())
    }

    /// Notch behavior, or a spoken "how does the notch open", says Hover or Click. It does not open the notch.
    func sayNotchOpen() {
        presentNotchOpen(speak: true)
    }

    func answerNotchOpen(speak: Bool) -> TurnResult {
        presentNotchOpen(speak: speak)
        return TurnResult(spoken: notchOpenLine())
    }

    private func presentNotchOpen(speak: Bool) {
        let word = notchOpenWord()
        let line = NotchOpenAsk.line(word: word)
        let plan = NotchOpenDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same title the Open the notch on menu uses. An unknown stored value is Hover.
    private func notchOpenWord() -> String {
        switch NotchOpenTrigger(label: SettingsStore.shared.string("notch.openTrigger")) {
        case .click: return "Click"
        case .hover: return "Hover"
        }
    }

    private func notchOpenLine() -> String {
        NotchOpenAsk.line(word: notchOpenWord())
    }

    /// The light pictures, or a spoken "what's the halo", say the notch light. They do not change it.
    func sayHaloLight() {
        presentHaloLight(speak: true)
    }

    func answerHaloLight(speak: Bool) -> TurnResult {
        presentHaloLight(speak: speak)
        return TurnResult(spoken: haloLightLine())
    }

    private func presentHaloLight(speak: Bool) {
        let word = haloLightWord()
        let line = HaloLightAsk.line(word: word)
        let plan = HaloLightDraw.plan(word: word)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same title the selected picture uses. An unknown stored value is Classic halo.
    private func haloLightWord() -> String {
        HaloStyle.resolve(SettingsStore.shared.string("halo.style")).title
    }

    private func haloLightLine() -> String {
        HaloLightAsk.line(word: haloLightWord())
    }

    /// The Home card, or a spoken "what's on home", says the four widgets. It does not change them.
    func sayHomeCards() {
        presentHomeCards(speak: true)
    }

    func answerHomeCards(speak: Bool) -> TurnResult {
        presentHomeCards(speak: speak)
        return TurnResult(spoken: homeCardsLine())
    }

    private func presentHomeCards(speak: Bool) {
        let words = homeCardWords()
        let line = HomeCardsAsk.line(words: words)
        let plan = HomeCardsDraw.plan(words: words)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same titles the four Home slots use. An unknown stored value takes that slot's default.
    private func homeCardWords() -> [String] {
        let stored = HomeSlots.settingIDs.map { SettingsStore.shared.string($0) }
        return HomeSlots(stored).kinds.map(\.title)
    }

    private func homeCardsLine() -> String {
        HomeCardsAsk.line(words: homeCardWords())
    }

    /// The level-light rows, or a spoken "which notch lights", say which of the three are on. They do not change them.
    func sayNotchLights() {
        presentNotchLights(speak: true)
    }

    func answerNotchLights(speak: Bool) -> TurnResult {
        presentNotchLights(speak: speak)
        return TurnResult(spoken: notchLightsLine())
    }

    private func presentNotchLights(speak: Bool) {
        let words = notchLightWords()
        let line = NotchLightsAsk.line(words: words)
        let plan = NotchLightsDraw.plan(words: words)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Volume, then brightness, then the keyboard, for each light that is on. Unset values follow the page default, on.
    private func notchLightWords() -> [String] {
        let pairs = [("lights.hud.volume", "Volume"), ("lights.hud.brightness", "Brightness"), ("lights.hud.keyboard", "Keyboard")]
        return pairs.compactMap { SettingsStore.shared.bool($0.0) ? $0.1 : nil }
    }

    private func notchLightsLine() -> String {
        NotchLightsAsk.line(words: notchLightWords())
    }

    /// The Top bar tabs card, or a spoken "which tabs are on", says the row. It does not switch a tab.
    func sayTopBarTabs() {
        presentTopBarTabs(speak: true)
    }

    func answerTopBarTabs(speak: Bool) -> TurnResult {
        presentTopBarTabs(speak: speak)
        return TurnResult(spoken: topBarTabsLine())
    }

    private func presentTopBarTabs(speak: Bool) {
        let words = topBarTabWords()
        let line = TopBarTabsAsk.line(words: words)
        let plan = TopBarTabsDraw.plan(words: words)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same titles the open notch shows, Home first. Reading them does not switch a tab.
    private func topBarTabWords() -> [String] {
        TopBarLayout.liveTitles()
    }

    private func topBarTabsLine() -> String {
        TopBarTabsAsk.line(words: topBarTabWords())
    }

    /// The cue rows, or a spoken "what are the cue sounds", say the four styles. They do not play them.
    func sayCueSounds() {
        presentCueSounds(speak: true)
    }

    func answerCueSounds(speak: Bool) -> TurnResult {
        presentCueSounds(speak: speak)
        return TurnResult(spoken: cueSoundsLine())
    }

    private func presentCueSounds(speak: Bool) {
        let styles = cueSoundStyles()
        let line = CueSoundsAsk.line(start: styles.start, requests: styles.requests, answer: styles.answer, done: styles.done)
        let plan = CueSoundsDraw.plan(start: styles.start, requests: styles.requests, answer: styles.answer, done: styles.done)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same names the four menus use. An unknown stored value uses that cue's first sound. Off stays Off.
    private func cueSoundStyles() -> (start: String, requests: String, answer: String, done: String) {
        func style(_ id: String, _ slot: SoundSlot) -> String {
            let value = SettingsStore.shared.string(id)
            if value == "Off" || SoundCatalog.styleNames(for: slot).contains(value) { return value }
            return SoundCatalog.styleNames(for: slot).first ?? "Off"
        }
        return (style("sound.startStyle", .runStart), style("sound.approvalStyle", .request), style("sound.answerStyle", .answer), style("sound.doneStyle", .done))
    }

    private func cueSoundsLine() -> String {
        let styles = cueSoundStyles()
        return CueSoundsAsk.line(start: styles.start, requests: styles.requests, answer: styles.answer, done: styles.done)
    }

    /// The language row, or a spoken "how's dictation set", says the language, the key, and the engine. It does not start dictation.
    func sayDictationSetup() {
        presentDictationSetup(speak: true)
    }

    func answerDictationSetup(speak: Bool) -> TurnResult {
        presentDictationSetup(speak: speak)
        return TurnResult(spoken: dictationSetupLine())
    }

    private func presentDictationSetup(speak: Bool) {
        let setup = dictationSetupWords()
        let line = DictationSetupAsk.line(language: setup.language, key: setup.key, engine: setup.engine)
        let plan = DictationSetupDraw.plan(language: setup.language, key: setup.key, engine: setup.engine)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same titles the menus use. An unknown stored value uses Automatic, Hold to speak, and Parakeet v3.
    private func dictationSetupWords() -> (language: String, key: String, engine: String) {
        let settings = DictationSettings.shared
        return (settings.language.title, settings.selectedBehavior.title, settings.engine.title)
    }

    private func dictationSetupLine() -> String {
        let setup = dictationSetupWords()
        return DictationSetupAsk.line(language: setup.language, key: setup.key, engine: setup.engine)
    }

    /// The Voice cues card, or a spoken "which voice cues", says which of the four play. It does not change them.
    func sayVoiceCues() {
        presentVoiceCues(speak: true)
    }

    func answerVoiceCues(speak: Bool) -> TurnResult {
        presentVoiceCues(speak: speak)
        return TurnResult(spoken: voiceCuesLine())
    }

    private func presentVoiceCues(speak: Bool) {
        let words = voiceCueWords()
        let line = VoiceCuesAsk.line(words: words)
        let plan = VoiceCuesDraw.plan(words: words)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Listening, stopped, the answer, then an error, for each cue that is on. Unset values follow the page default, on.
    private func voiceCueWords() -> [String] {
        let prefs = ExtraPreferences.shared
        let pairs = [(prefs.soundListenStart, "Listening"), (prefs.soundListenStop, "Stopped"), (prefs.soundVoiceDone, "Answer"), (prefs.soundVoiceError, "Error")]
        return pairs.compactMap { $0.0 ? $0.1 : nil }
    }

    private func voiceCuesLine() -> String {
        VoiceCuesAsk.line(words: voiceCueWords())
    }

    /// The Day to day card, or a spoken "what's on day to day", says which switches are on. It does not change them.
    func sayDayToDay() {
        presentDayToDay(speak: true)
    }

    func answerDayToDay(speak: Bool) -> TurnResult {
        presentDayToDay(speak: speak)
        return TurnResult(spoken: dayToDayLine())
    }

    private func presentDayToDay(speak: Bool) {
        let words = dayToDayWords()
        let line = DayToDayAsk.line(words: words)
        let plan = DayToDayDraw.plan(words: words)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Login, awake, music, meeting, sharing, then welcome, for each switch that is on.
    /// An unset value follows the catalog default. Reading them does not change login or sleep.
    private func dayToDayWords() -> [String] {
        let store = SettingsStore.shared
        let pairs = [
            ("general.launchAtLogin", "Login"),
            ("general.keepAwake", "Awake"),
            ("keepAwake.whileMusic", "Music"),
            ("general.meetingMode", "Meeting"),
            ("general.showInScreenSharing", "Sharing"),
            ("general.welcomeBack", "Welcome"),
        ]
        return pairs.compactMap { store.bool($0.0) ? $0.1 : nil }
    }

    private func dayToDayLine() -> String {
        DayToDayAsk.line(words: dayToDayWords())
    }

    /// The Teleprompter card, or a spoken "how's the prompter set", says which switches are on. It does not change them.
    func sayPrompterSetup() {
        presentPrompterSetup(speak: true)
    }

    func answerPrompterSetup(speak: Bool) -> TurnResult {
        presentPrompterSetup(speak: speak)
        return TurnResult(spoken: prompterSetupLine())
    }

    private func presentPrompterSetup(speak: Bool) {
        let words = prompterSetupWords()
        let line = PrompterSetupAsk.line(words: words)
        let plan = PrompterSetupDraw.plan(words: words)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Follow, slides, private, mirror, then countdown, for each switch that is on.
    /// A missing key follows the page default. Reading them does not open the prompter.
    private func prompterSetupWords() -> [String] {
        let pairs = [
            ("prompter.followPresentation", "Follow", false),
            ("prompter.followAdvances", "Slides", false),
            ("prompterWindow.private", "Private", true),
            ("prompterWindow.mirror", "Mirror", false),
            ("prompterWindow.countdown", "Countdown", true),
        ]
        return pairs.compactMap { prompterSwitch($0.0, default: $0.2) ? $0.1 : nil }
    }

    /// The same read as the Teleprompter switches: a missing key keeps the page default.
    private func prompterSwitch(_ key: String, default fallback: Bool) -> Bool {
        guard UserDefaults.standard.object(forKey: key) != nil else { return fallback }
        return UserDefaults.standard.bool(forKey: key)
    }

    private func prompterSetupLine() -> String {
        PrompterSetupAsk.line(words: prompterSetupWords())
    }

    /// The Browser agent card, or a spoken "how's the browser agent set", says the three choices. It does not start a task.
    func sayBrowserAgent() {
        presentBrowserAgent(speak: true)
    }

    func answerBrowserAgent(speak: Bool) -> TurnResult {
        presentBrowserAgent(speak: speak)
        return TurnResult(spoken: browserAgentLine())
    }

    private func presentBrowserAgent(speak: Bool) {
        let parts = browserAgentParts()
        let line = BrowserAgentAsk.line(work: parts.work, steps: parts.steps, browser: parts.browser)
        let plan = BrowserAgentDraw.plan(work: parts.work, steps: parts.steps, browser: parts.browser)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// On or off, the step menu, and the browser menu. An unset value follows the catalog default.
    /// Reading them does not start a web task, and the extra ask-words stay off the card.
    private func browserAgentParts() -> (work: String, steps: String, browser: String) {
        let store = SettingsStore.shared
        let work = store.bool("browserAgent.enabled") ? "On" : "Off"
        return (work, store.string("browserAgent.maxSteps"), store.string("browserAgent.backend"))
    }

    private func browserAgentLine() -> String {
        let parts = browserAgentParts()
        return BrowserAgentAsk.line(work: parts.work, steps: parts.steps, browser: parts.browser)
    }

    /// The Polyglot card, or a spoken "how's polyglot set", says the three choices. It does not start translation.
    func sayPolyglotSetup() {
        presentPolyglotSetup(speak: true)
    }

    func answerPolyglotSetup(speak: Bool) -> TurnResult {
        presentPolyglotSetup(speak: speak)
        return TurnResult(spoken: polyglotSetupLine())
    }

    private func presentPolyglotSetup(speak: Bool) {
        let parts = polyglotSetupParts()
        let line = PolyglotSetupAsk.line(work: parts.work, listen: parts.listen, into: parts.into)
        let plan = PolyglotSetupDraw.plan(work: parts.work, listen: parts.listen, into: parts.into)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// On or off, the listen menu, and a Translate to name. An unknown language stays unread.
    /// Reading them does not start Polyglot, and caption text stays off the card.
    private func polyglotSetupParts() -> (work: String, listen: String, into: String) {
        let settings = PolyglotSettings.shared
        let work = settings.enabled ? "On" : "Off"
        let into = PolyglotLanguage.targets.first { $0.code == settings.target }?.name ?? settings.target
        return (work, settings.source.title, into)
    }

    private func polyglotSetupLine() -> String {
        let parts = polyglotSetupParts()
        return PolyglotSetupAsk.line(work: parts.work, listen: parts.listen, into: parts.into)
    }

    /// The Keep awake card, or a spoken "how's keep awake set", says the three limits. It does not start a session.
    func sayKeepAwakeSetup() {
        presentKeepAwakeSetup(speak: true)
    }

    func answerKeepAwakeSetup(speak: Bool) -> TurnResult {
        presentKeepAwakeSetup(speak: speak)
        return TurnResult(spoken: keepAwakeSetupLine())
    }

    private func presentKeepAwakeSetup(speak: Bool) {
        let parts = keepAwakeSetupParts()
        let line = KeepAwakeSetupAsk.line(length: parts.length, floor: parts.floor, heat: parts.heat)
        let plan = KeepAwakeSetupDraw.plan(length: parts.length, floor: parts.floor, heat: parts.heat)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same reads as the Keep awake card. A missing key keeps the page default.
    /// Reading them does not start a session or take a power assertion.
    private func keepAwakeSetupParts() -> (length: String, floor: String, heat: String) {
        let defaults = UserDefaults.standard
        let minutes: Int?
        if let stored = defaults.object(forKey: "keepAwake.homeMinutes") as? Int {
            minutes = stored > 0 ? stored : nil
        } else {
            minutes = 30
        }
        let floor = defaults.object(forKey: "keepAwake.batteryFloor") as? Int ?? 10
        let hot = defaults.object(forKey: "keepAwake.endWhenHot") as? Bool ?? true
        return (KeepAwakeLength.label(minutes), KeepAwakeRules.floorLabel(floor), hot ? "On" : "Off")
    }

    private func keepAwakeSetupLine() -> String {
        let parts = keepAwakeSetupParts()
        return KeepAwakeSetupAsk.line(length: parts.length, floor: parts.floor, heat: parts.heat)
    }

    /// The Fling card, or a spoken "how's fling set", says the three choices. It does not turn Fling on.
    func sayFlingSetup() {
        presentFlingSetup(speak: true)
    }

    func answerFlingSetup(speak: Bool) -> TurnResult {
        presentFlingSetup(speak: speak)
        return TurnResult(spoken: flingSetupLine())
    }

    private func presentFlingSetup(speak: Bool) {
        let parts = flingSetupParts()
        let line = FlingSetupAsk.line(work: parts.work, see: parts.see, save: parts.save)
        let plan = FlingSetupDraw.plan(work: parts.work, see: parts.see, save: parts.save)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// On or off, who can see this Mac, and where arrivals go. An unset value follows the catalog default.
    /// Reading them does not turn Fling on, and the Mac's name stays off the card.
    private func flingSetupParts() -> (work: String, see: String, save: String) {
        let store = SettingsStore.shared
        let work = store.bool("fling.enabled") ? "On" : "Off"
        return (work, store.string("fling.visibility"), store.string("fling.saveMode"))
    }

    private func flingSetupLine() -> String {
        let parts = flingSetupParts()
        return FlingSetupAsk.line(work: parts.work, see: parts.see, save: parts.save)
    }

    /// The Arrange card, or a spoken "how's tiling set", says the three choices. It does not move a window.
    func sayTilingSetup() {
        presentTilingSetup(speak: true)
    }

    func answerTilingSetup(speak: Bool) -> TurnResult {
        presentTilingSetup(speak: speak)
        return TurnResult(spoken: tilingSetupLine())
    }

    private func presentTilingSetup(speak: Bool) {
        let parts = tilingSetupParts()
        let line = TilingSetupAsk.line(work: parts.work, keys: parts.keys, ring: parts.ring)
        let plan = TilingSetupDraw.plan(work: parts.work, keys: parts.keys, ring: parts.ring)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// On or off, the key menu, and the focus ring. An unset value follows the catalog default.
    /// Reading them does not turn tiling on or move a window.
    private func tilingSetupParts() -> (work: String, keys: String, ring: String) {
        let store = SettingsStore.shared
        let work = store.bool("tiling.enabled") ? "On" : "Off"
        let ring = store.bool("tiling.focusBorder") ? "On" : "Off"
        return (work, store.string("tiling.keyBase"), ring)
    }

    private func tilingSetupLine() -> String {
        let parts = tilingSetupParts()
        return TilingSetupAsk.line(work: parts.work, keys: parts.keys, ring: parts.ring)
    }

    /// The Coding card, or a spoken "how's coding set", says the agent and the terminal. It does not start a session.
    func sayCodingSetup() {
        presentCodingSetup(speak: true)
    }

    func answerCodingSetup(speak: Bool) -> TurnResult {
        presentCodingSetup(speak: speak)
        return TurnResult(spoken: codingSetupLine())
    }

    private func presentCodingSetup(speak: Bool) {
        let parts = codingSetupParts()
        let line = CodingSetupAsk.line(agent: parts.agent, terminal: parts.terminal)
        let plan = CodingSetupDraw.plan(agent: parts.agent, terminal: parts.terminal)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same titles the Coding menus show. An unknown stored value uses that menu's default.
    /// Reading them does not open a terminal.
    private func codingSetupParts() -> (agent: String, terminal: String) {
        let defaults = UserDefaults.standard
        let agent = CodingTool(rawValue: defaults.string(forKey: CodingTool.preferenceKey) ?? "")?.title ?? CodingTool.claude.title
        let terminal = TerminalApp(rawValue: defaults.string(forKey: TerminalApp.preferenceKey) ?? "")?.title ?? "Automatic"
        return (agent, terminal)
    }

    private func codingSetupLine() -> String {
        let parts = codingSetupParts()
        return CodingSetupAsk.line(agent: parts.agent, terminal: parts.terminal)
    }

    /// The Agent notifications card, or a spoken "how's agent notices set", says the three choices. It does not ask macOS.
    func sayNotifySetup() {
        presentNotifySetup(speak: true)
    }

    func answerNotifySetup(speak: Bool) -> TurnResult {
        presentNotifySetup(speak: speak)
        return TurnResult(spoken: notifySetupLine())
    }

    private func presentNotifySetup(speak: Bool) {
        let parts = notifySetupParts()
        let line = NotifySetupAsk.line(errors: parts.errors, stuck: parts.stuck, quiet: parts.quiet)
        let plan = NotifySetupDraw.plan(errors: parts.errors, stuck: parts.stuck, quiet: parts.quiet)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Errors, the stall menu, and quiet while sharing. An unset value follows the page default.
    /// Reading them does not ask macOS, and a notification title stays off the card.
    private func notifySetupParts() -> (errors: String, stuck: String, quiet: String) {
        let store = SettingsStore.shared
        let errors = store.bool("notify.errors") ? "On" : "Off"
        let quiet = ExtraPreferences.shared.quietWhileSharing ? "On" : "Off"
        return (errors, store.string("notify.stallMinutes"), quiet)
    }

    private func notifySetupLine() -> String {
        let parts = notifySetupParts()
        return NotifySetupAsk.line(errors: parts.errors, stuck: parts.stuck, quiet: parts.quiet)
    }

    /// The Receiving card, or a spoken "how's receiving set", says which switches are on. It does not turn Fling on.
    func sayReceiveSetup() {
        presentReceiveSetup(speak: true)
    }

    func answerReceiveSetup(speak: Bool) -> TurnResult {
        presentReceiveSetup(speak: speak)
        return TurnResult(spoken: receiveSetupLine())
    }

    private func presentReceiveSetup(speak: Bool) {
        let words = receiveSetupWords()
        let line = ReceiveSetupAsk.line(words: words)
        let plan = ReceiveSetupDraw.plan(words: words)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Accept, closed, links, papers, then glow, for each switch that is on.
    /// An unset value follows the catalog default. Reading them does not turn Fling on.
    private func receiveSetupWords() -> [String] {
        let store = SettingsStore.shared
        let pairs = [
            ("fling.autoAcceptPaired", "Accept"),
            ("fling.receiveInBackground", "Closed"),
            ("fling.openLinks", "Links"),
            ("fling.papers", "Papers"),
            ("lights.fling", "Glow"),
        ]
        return pairs.compactMap { store.bool($0.0) ? $0.1 : nil }
    }

    private func receiveSetupLine() -> String {
        ReceiveSetupAsk.line(words: receiveSetupWords())
    }

    /// The Zeus and Beamer card, or a spoken "how's beamer set", says the three choices. It does not start Beamer.
    func sayBeamerSetup() {
        presentBeamerSetup(speak: true)
    }

    func answerBeamerSetup(speak: Bool) -> TurnResult {
        presentBeamerSetup(speak: speak)
        return TurnResult(spoken: beamerSetupLine())
    }

    private func presentBeamerSetup(speak: Bool) {
        let parts = beamerSetupParts()
        let line = BeamerSetupAsk.line(start: parts.start, light: parts.light, tab: parts.tab)
        let plan = BeamerSetupDraw.plan(start: parts.start, light: parts.light, tab: parts.tab)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Start, the crossing light, and the Continuity tab. An unset switch follows the catalog default.
    /// Reading them does not start Beamer or move the keyboard. Machine names stay off the card.
    private func beamerSetupParts() -> (start: String, light: String, tab: String) {
        let store = SettingsStore.shared
        let start = store.bool("beamer.autoStart") ? "On" : "Off"
        let light = store.bool("beamer.cue") ? "On" : "Off"
        let tab = BeamerSetupVoice.continuityOn() ? "On" : "Off"
        return (start, light, tab)
    }

    private func beamerSetupLine() -> String {
        let parts = beamerSetupParts()
        return BeamerSetupAsk.line(start: parts.start, light: parts.light, tab: parts.tab)
    }

    /// The Captions card, or a spoken "how's captions set", says the original and the size. It does not start Polyglot.
    func sayCaptionSetup() {
        presentCaptionSetup(speak: true)
    }

    func answerCaptionSetup(speak: Bool) -> TurnResult {
        presentCaptionSetup(speak: speak)
        return TurnResult(spoken: captionSetupLine())
    }

    private func presentCaptionSetup(speak: Bool) {
        let parts = captionSetupParts()
        let line = CaptionSetupAsk.line(original: parts.original, size: parts.size)
        let plan = CaptionSetupDraw.plan(original: parts.original, size: parts.size)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The original switch and the size menu. An unknown stored size is Medium, the same as the menu.
    /// Reading them does not start Polyglot or pop the captions out. Caption text stays off the card.
    private func captionSetupParts() -> (original: String, size: String) {
        let settings = PolyglotSettings.shared
        let original = settings.showOriginal ? "On" : "Off"
        return (original, settings.captionSize.title)
    }

    private func captionSetupLine() -> String {
        let parts = captionSetupParts()
        return CaptionSetupAsk.line(original: parts.original, size: parts.size)
    }

    /// The events card, or a spoken "which events play a sound", says the three switches. It does not play a sound.
    func saySoundEvents() {
        presentSoundEvents(speak: true)
    }

    func answerSoundEvents(speak: Bool) -> TurnResult {
        presentSoundEvents(speak: speak)
        return TurnResult(spoken: soundEventsLine())
    }

    private func presentSoundEvents(speak: Bool) {
        let parts = soundEventsParts()
        let line = SoundEventsAsk.line(requests: parts.requests, done: parts.done, todo: parts.todo)
        let plan = SoundEventsDraw.plan(requests: parts.requests, done: parts.done, todo: parts.todo)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Requests, completion, and a checked to-do. An unset switch follows the page default, on.
    /// Reading them does not play a cue.
    private func soundEventsParts() -> (requests: String, done: String, todo: String) {
        let prefs = ExtraPreferences.shared
        let requests = prefs.soundApproval ? "On" : "Off"
        let done = prefs.soundDone ? "On" : "Off"
        let todo = prefs.soundTodo ? "On" : "Off"
        return (requests, done, todo)
    }

    private func soundEventsLine() -> String {
        let parts = soundEventsParts()
        return SoundEventsAsk.line(requests: parts.requests, done: parts.done, todo: parts.todo)
    }

    /// The Other apps card, or a spoken "how's other apps set", says the three switches. It does not read Notification Center.
    func sayOtherApps() {
        presentOtherApps(speak: true)
    }

    func answerOtherApps(speak: Bool) -> TurnResult {
        presentOtherApps(speak: speak)
        return TurnResult(spoken: otherAppsLine())
    }

    private func presentOtherApps(speak: Bool) {
        let parts = otherAppsParts()
        let line = OtherAppsAsk.line(apps: parts.apps, peek: parts.peek, details: parts.details)
        let plan = OtherAppsDraw.plan(apps: parts.apps, peek: parts.peek, details: parts.details)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The mirror, the peek, and details. An unset peek follows the catalog default, on.
    /// The mirror is the same key the Other apps switch stores. Reading it does not scan Notification Center.
    private func otherAppsParts() -> (apps: String, peek: String, details: String) {
        let apps = UserDefaults.standard.bool(forKey: "notifications.mirror") ? "On" : "Off"
        let store = SettingsStore.shared
        let peek = store.bool("notify.peek") ? "On" : "Off"
        let details = store.bool("notify.peekDetails") ? "On" : "Off"
        return (apps, peek, details)
    }

    private func otherAppsLine() -> String {
        let parts = otherAppsParts()
        return OtherAppsAsk.line(apps: parts.apps, peek: parts.peek, details: parts.details)
    }

    /// The Home style rows, or a spoken "how's home styled", say the four styles. They do not change the cards.
    func sayHomeStyles() {
        presentHomeStyles(speak: true)
    }

    func answerHomeStyles(speak: Bool) -> TurnResult {
        presentHomeStyles(speak: speak)
        return TurnResult(spoken: homeStylesLine())
    }

    private func presentHomeStyles(speak: Bool) {
        let parts = homeStylesParts()
        let line = HomeStylesAsk.line(clock: parts.clock, music: parts.music, weather: parts.weather, calendar: parts.calendar)
        let plan = HomeStylesDraw.plan(clock: parts.clock, music: parts.music, weather: parts.weather, calendar: parts.calendar)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The four style menus. An unset value follows the catalog default.
    /// Reading them does not change which Home cards are showing.
    private func homeStylesParts() -> (clock: String, music: String, weather: String, calendar: String) {
        let store = SettingsStore.shared
        return (
            store.string("home.variant.clock"),
            store.string("home.variant.music"),
            store.string("home.variant.weather"),
            store.string("home.variant.calendar")
        )
    }

    private func homeStylesLine() -> String {
        let parts = homeStylesParts()
        return HomeStylesAsk.line(clock: parts.clock, music: parts.music, weather: parts.weather, calendar: parts.calendar)
    }

    /// The Weather card, or a spoken "where's the forecast from", says the city and the units. It does not fetch a forecast.
    func sayWeatherPlace() {
        presentWeatherPlace(speak: true)
    }

    func answerWeatherPlace(speak: Bool) -> TurnResult {
        presentWeatherPlace(speak: speak)
        return TurnResult(spoken: weatherPlaceLine())
    }

    private func presentWeatherPlace(speak: Bool) {
        let parts = weatherPlaceParts()
        let line = WeatherPlaceAsk.line(place: parts.place, units: parts.units)
        let plan = WeatherPlaceDraw.plan(place: parts.place, units: parts.units)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The city field and the units menu. An empty city is None. A missing units key follows the page: Celsius outside the US.
    /// Reading them does not fetch a forecast.
    private func weatherPlaceParts() -> (place: String, units: String) {
        let raw = UserDefaults.standard.string(forKey: "topBar.weatherCity") ?? ""
        let flat = raw.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let place = flat.isEmpty ? "None" : flat
        let celsius: Bool
        if let stored = UserDefaults.standard.object(forKey: "topBar.celsius") as? Bool {
            celsius = stored
        } else {
            celsius = Locale.current.measurementSystem != .us
        }
        return (place, celsius ? "\u{00B0}C" : "\u{00B0}F")
    }

    private func weatherPlaceLine() -> String {
        let parts = weatherPlaceParts()
        return WeatherPlaceAsk.line(place: parts.place, units: parts.units)
    }

    /// The Insomnia cards, or a spoken "how's insomnia set", say the three switches. They do not install the rule.
    func sayInsomniaSetup() {
        presentInsomniaSetup(speak: true)
    }

    func answerInsomniaSetup(speak: Bool) -> TurnResult {
        presentInsomniaSetup(speak: speak)
        return TurnResult(spoken: insomniaSetupLine())
    }

    private func presentInsomniaSetup(speak: Bool) {
        let parts = insomniaSetupParts()
        let line = InsomniaSetupAsk.line(lid: parts.lid, mute: parts.mute, power: parts.power)
        let plan = InsomniaSetupDraw.plan(lid: parts.lid, mute: parts.mute, power: parts.power)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The same stored switches the Insomnia page keeps. A missing key follows the page default, on.
    /// Reading them does not install the admin rule, close the lid, or read the hotspot.
    private func insomniaSetupParts() -> (lid: String, mute: String, power: String) {
        let defaults = UserDefaults.standard
        func on(_ key: String) -> String {
            let stored = defaults.object(forKey: key) as? Bool ?? true
            return stored ? "On" : "Off"
        }
        return (on("insomnia.lidClosed"), on("insomnia.mute"), on("insomnia.lowPower"))
    }

    private func insomniaSetupLine() -> String {
        let parts = insomniaSetupParts()
        return InsomniaSetupAsk.line(lid: parts.lid, mute: parts.mute, power: parts.power)
    }

    /// The Modes card, or a spoken "which dictation mode", says the built-in mode and switch by app. It does not start dictation.
    func sayDictationMode() {
        presentDictationMode(speak: true)
    }

    func answerDictationMode(speak: Bool) -> TurnResult {
        presentDictationMode(speak: speak)
        return TurnResult(spoken: dictationModeLine())
    }

    private func presentDictationMode(speak: Bool) {
        let parts = dictationModeParts()
        let line = DictationModeAsk.line(mode: parts.mode, apps: parts.apps)
        let plan = DictationModeDraw.plan(mode: parts.mode, apps: parts.apps)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The chosen built-in mode and switch by app. An unset mode is Voice. A custom mode stays unread.
    /// Reading them does not start dictation, and a mode's instructions stay off the card.
    private func dictationModeParts() -> (mode: String, apps: String) {
        let key = UserDefaults.standard.string(forKey: "dictation.mode") ?? "voice"
        let mode = DictationMode.builtIns.first { $0.key == key }?.name ?? key
        let apps = (UserDefaults.standard.object(forKey: "dictation.autoSwitch") as? Bool ?? false) ? "On" : "Off"
        return (mode, apps)
    }

    private func dictationModeLine() -> String {
        let parts = dictationModeParts()
        return DictationModeAsk.line(mode: parts.mode, apps: parts.apps)
    }

    /// The Voice glow card, or a spoken "how's the voice glow set", says the switch and the colors. It does not start dictation.
    func sayVoiceGlow() {
        presentVoiceGlow(speak: true)
    }

    func answerVoiceGlow(speak: Bool) -> TurnResult {
        presentVoiceGlow(speak: speak)
        return TurnResult(spoken: voiceGlowLine())
    }

    private func presentVoiceGlow(speak: Bool) {
        let parts = voiceGlowParts()
        let line = VoiceGlowAsk.line(work: parts.work, color: parts.color)
        let plan = VoiceGlowDraw.plan(work: parts.work, color: parts.color)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// On or off, and the color menu. An unset switch is on. An unknown stored color is Colorful, the same as the menu.
    /// Reading them does not start dictation.
    private func voiceGlowParts() -> (work: String, color: String) {
        let work = (UserDefaults.standard.object(forKey: VoiceGlowSettings.enabledKey) as? Bool ?? true) ? "On" : "Off"
        let color = VoiceGlowVariant.resolve(UserDefaults.standard.string(forKey: VoiceGlowSettings.variantKey)).title
        return (work, color)
    }

    private func voiceGlowLine() -> String {
        let parts = voiceGlowParts()
        return VoiceGlowAsk.line(work: parts.work, color: parts.color)
    }

    /// The Recording card, or a spoken "how's recording set", says the four switches. It does not start dictation.
    func sayDictationRecord() {
        presentDictationRecord(speak: true)
    }

    func answerDictationRecord(speak: Bool) -> TurnResult {
        presentDictationRecord(speak: speak)
        return TurnResult(spoken: dictationRecordLine())
    }

    private func presentDictationRecord(speak: Bool) {
        let parts = dictationRecordParts()
        let line = DictationRecordAsk.line(pill: parts.pill, check: parts.check, music: parts.music, type: parts.type)
        let plan = DictationRecordDraw.plan(pill: parts.pill, check: parts.check, music: parts.music, type: parts.type)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The pill, the check, pause music, and type instead of paste. A missing key follows the page default.
    /// Reading them does not start dictation.
    private func dictationRecordParts() -> (pill: String, check: String, music: String, type: String) {
        func flag(_ key: String, default fallback: Bool) -> String {
            let stored = UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
            return stored ? "On" : "Off"
        }
        return (
            flag(RecorderPill.enabledKey, default: true),
            flag("dictation.preview", default: false),
            flag("dictation.pauseMedia", default: true),
            flag("dictation.alwaysType", default: false)
        )
    }

    private func dictationRecordLine() -> String {
        let parts = dictationRecordParts()
        return DictationRecordAsk.line(pill: parts.pill, check: parts.check, music: parts.music, type: parts.type)
    }

    /// The Agents in tmux card, or a spoken "how's the nudge set", says the switch and the wait. It does not send a nudge.
    func sayAgentNudge() {
        presentAgentNudge(speak: true)
    }

    func answerAgentNudge(speak: Bool) -> TurnResult {
        presentAgentNudge(speak: speak)
        return TurnResult(spoken: agentNudgeLine())
    }

    private func presentAgentNudge(speak: Bool) {
        let parts = agentNudgeParts()
        let line = AgentNudgeAsk.line(work: parts.work, after: parts.after)
        let plan = AgentNudgeDraw.plan(work: parts.work, after: parts.after)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The nudge switch and the Stalled after menu. A missing switch is off. A missing wait is 10 min.
    /// Reading them does not send a nudge or read the hotspot.
    private func agentNudgeParts() -> (work: String, after: String) {
        let work = (UserDefaults.standard.object(forKey: "insomnia.nudge") as? Bool ?? false) ? "On" : "Off"
        let minutes = UserDefaults.standard.object(forKey: "insomnia.nudgeMinutes") as? Int ?? 10
        return (work, "\(minutes) min")
    }

    private func agentNudgeLine() -> String {
        let parts = agentNudgeParts()
        return AgentNudgeAsk.line(work: parts.work, after: parts.after)
    }

    /// The Home frame row, or a spoken "how's the home frame", says the frame and the Physical finish. It does not change the pictures.
    func sayHomeFrame() {
        presentHomeFrame(speak: true)
    }

    func answerHomeFrame(speak: Bool) -> TurnResult {
        presentHomeFrame(speak: speak)
        return TurnResult(spoken: homeFrameLine())
    }

    private func presentHomeFrame(speak: Bool) {
        let parts = homeFrameParts()
        let line = HomeFrameAsk.line(frame: parts.frame, finish: parts.finish)
        let plan = HomeFrameDraw.plan(frame: parts.frame, finish: parts.finish)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Home style menu and the Physical finish menu. An old "Same everywhere" shows as Same all.
    /// Reading them does not change the card pictures.
    private func homeFrameParts() -> (frame: String, finish: String) {
        let store = SettingsStore.shared
        let raw = store.string("appearance.physicalFinish")
        let finish = raw == "Same everywhere" ? "Same all" : raw
        return (store.string("appearance.homeStyle"), finish)
    }

    private func homeFrameLine() -> String {
        let parts = homeFrameParts()
        return HomeFrameAsk.line(frame: parts.frame, finish: parts.finish)
    }

    /// The Screen card, or a spoken "how's the screen corners", says the rounding and the size. It does not move a window.
    func sayScreenCorners() {
        presentScreenCorners(speak: true)
    }

    func answerScreenCorners(speak: Bool) -> TurnResult {
        presentScreenCorners(speak: speak)
        return TurnResult(spoken: screenCornersLine())
    }

    private func presentScreenCorners(speak: Bool) {
        let parts = screenCornerParts()
        let line = ScreenCornerAsk.line(round: parts.round, size: parts.size)
        let plan = ScreenCornerDraw.plan(round: parts.round, size: parts.size)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Rounding and the corner-size menu. An unset switch is off. An unset size is Medium.
    /// Reading them does not move a window.
    private func screenCornerParts() -> (round: String, size: String) {
        let store = SettingsStore.shared
        let round = store.bool("screen.roundBottomCorners") ? "On" : "Off"
        return (round, store.string("screen.cornerRadius"))
    }

    private func screenCornersLine() -> String {
        let parts = screenCornerParts()
        return ScreenCornerAsk.line(round: parts.round, size: parts.size)
    }

    /// The Card details card, or a spoken "how's the notch close", says auto-hide and the delay. It does not close the notch.
    func sayNotchClose() {
        presentNotchClose(speak: true)
    }

    func answerNotchClose(speak: Bool) -> TurnResult {
        presentNotchClose(speak: speak)
        return TurnResult(spoken: notchCloseLine())
    }

    private func presentNotchClose(speak: Bool) {
        let parts = notchCloseParts()
        let line = NotchCloseAsk.line(hide: parts.hide, wait: parts.wait)
        let plan = NotchCloseDraw.plan(hide: parts.hide, wait: parts.wait)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Auto-hide and the close-delay menu. An unset switch is on. An unset delay is 0.5 s.
    /// Reading them does not open or close the notch.
    private func notchCloseParts() -> (hide: String, wait: String) {
        let store = SettingsStore.shared
        let hide = store.bool("notch.autoHide") ? "On" : "Off"
        return (hide, store.string("notch.closeDelay"))
    }

    private func notchCloseLine() -> String {
        let parts = notchCloseParts()
        return NotchCloseAsk.line(hide: parts.hide, wait: parts.wait)
    }

    /// The Everyday actions rows, or a spoken "which everyday lights", say which are on. They do not change them.
    func sayEverydayLights() {
        presentEverydayLights(speak: true)
    }

    func answerEverydayLights(speak: Bool) -> TurnResult {
        presentEverydayLights(speak: speak)
        return TurnResult(spoken: everydayLightsLine())
    }

    private func presentEverydayLights(speak: Bool) {
        let words = everydayLightWords()
        let line = EverydayLightsAsk.line(words: words)
        let plan = EverydayLightsDraw.plan(words: words)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Battery through caps, for each light that is on. An unset value follows the catalog default, on.
    /// Reading them does not change the lights.
    private func everydayLightWords() -> [String] {
        let store = SettingsStore.shared
        let pairs = [
            ("lights.battery", "Battery"),
            ("lights.rain", "Rain"),
            ("lights.timer", "Timer"),
            ("lights.micGlow", "Mic"),
            ("lights.reminderGlow", "Reminder"),
            ("lights.copy", "Copy"),
            ("lights.shelf", "Shelf"),
            ("lights.capsLock", "Caps"),
        ]
        return pairs.compactMap { store.bool($0.0) ? $0.1 : nil }
    }

    private func everydayLightsLine() -> String {
        EverydayLightsAsk.line(words: everydayLightWords())
    }

    /// The halo arm row, or a spoken "how's the halo arm", says the arm and the island. It does not change the light.
    func sayHaloArm() {
        presentHaloArm(speak: true)
    }

    func answerHaloArm(speak: Bool) -> TurnResult {
        presentHaloArm(speak: speak)
        return TurnResult(spoken: haloArmLine())
    }

    private func presentHaloArm(speak: Bool) {
        let parts = haloArmParts()
        let line = HaloArmAsk.line(arm: parts.arm, island: parts.island)
        let plan = HaloArmDraw.plan(arm: parts.arm, island: parts.island)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The arm menu and the island menu. An unset value follows the catalog default.
    /// Reading them does not change the light picture.
    private func haloArmParts() -> (arm: String, island: String) {
        let store = SettingsStore.shared
        return (store.string("halo.armWidth"), store.string(NotchBackground.settingID))
    }

    private func haloArmLine() -> String {
        let parts = haloArmParts()
        return HaloArmAsk.line(arm: parts.arm, island: parts.island)
    }

    /// The Music rows, or a spoken "which music lights", say the four lights. They do not start playback.
    func sayMusicLights() {
        presentMusicLights(speak: true)
    }

    func answerMusicLights(speak: Bool) -> TurnResult {
        presentMusicLights(speak: speak)
        return TurnResult(spoken: musicLightsLine())
    }

    private func presentMusicLights(speak: Bool) {
        let parts = musicLightsParts()
        let line = MusicLightsAsk.line(wave: parts.wave, outline: parts.outline, words: parts.words, sound: parts.sound)
        let plan = MusicLightsDraw.plan(wave: parts.wave, outline: parts.outline, words: parts.words, sound: parts.sound)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The wave, the outline, word lights, and the sound reaction. A missing wave is on. Sound reaction is off until it is turned on.
    /// Reading them does not start playback or ask for system audio.
    private func musicLightsParts() -> (wave: String, outline: String, words: String, sound: String) {
        let store = SettingsStore.shared
        func flag(_ on: Bool) -> String { on ? "On" : "Off" }
        return (
            flag(MusicLightsVoice.wingsOn()),
            flag(store.bool("lights.musicProgress")),
            flag(store.bool("lyrics.wordByWord")),
            flag(store.bool("lights.liveSpectrum"))
        )
    }

    private func musicLightsLine() -> String {
        let parts = musicLightsParts()
        return MusicLightsAsk.line(wave: parts.wave, outline: parts.outline, words: parts.words, sound: parts.sound)
    }

    /// The Running card, or a spoken "how's the running card set", says the look, how it opens, and the hover delay. It does not open the notch.
    func sayRunningCard() {
        presentRunningCard(speak: true)
    }

    func answerRunningCard(speak: Bool) -> TurnResult {
        presentRunningCard(speak: speak)
        return TurnResult(spoken: runningCardLine())
    }

    private func presentRunningCard(speak: Bool) {
        let parts = runningCardParts()
        let line = RunningCardAsk.line(look: parts.look, open: parts.open, wait: parts.wait)
        let plan = RunningCardDraw.plan(look: parts.look, open: parts.open, wait: parts.wait)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The running-card pictures, Open the notch on, and the hover delay. An unset value follows the catalog default.
    /// Reading them does not open the notch.
    private func runningCardParts() -> (look: String, open: String, wait: String) {
        let store = SettingsStore.shared
        return (store.string("appearance.runningCard"), store.string("notch.openTrigger"), store.string("notch.openDelay"))
    }

    private func runningCardLine() -> String {
        let parts = runningCardParts()
        return RunningCardAsk.line(look: parts.look, open: parts.open, wait: parts.wait)
    }

    /// The voice style rows, or a spoken "how's the voice styled", say replies, personality, the orb, and the effect. They do not change the voice.
    func sayVoiceStyle() {
        presentVoiceStyle(speak: true)
    }

    func answerVoiceStyle(speak: Bool) -> TurnResult {
        presentVoiceStyle(speak: speak)
        return TurnResult(spoken: voiceStyleLine())
    }

    private func presentVoiceStyle(speak: Bool) {
        let parts = voiceStyleParts()
        let line = VoiceStyleAsk.line(speak: parts.speak, tone: parts.tone, orb: parts.orb, effect: parts.effect)
        let plan = VoiceStyleDraw.plan(speak: parts.speak, tone: parts.tone, orb: parts.orb, effect: parts.effect)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Spoken replies, personality, the orb, and the Ultron effect. An unknown personality is Ultron. An unknown orb is Mascot.
    /// Reading them does not change the voice.
    private func voiceStyleParts() -> (speak: String, tone: String, orb: String, effect: String) {
        let speak = SettingsStore.shared.bool("voice.speakReplies") ? "On" : "Off"
        let tone = ZeusPersonality.current().title
        let orb = VoiceOrbStyle.resolve(UserDefaults.standard.string(forKey: VoiceOrbStyle.defaultsKey)).title
        let effect = UltronVoiceEffect.enabled ? "On" : "Off"
        return (speak, tone, orb, effect)
    }

    private func voiceStyleLine() -> String {
        let parts = voiceStyleParts()
        return VoiceStyleAsk.line(speak: parts.speak, tone: parts.tone, orb: parts.orb, effect: parts.effect)
    }

    /// Lock and wake, or a spoken "how's lock and wake set", says the switch and whether each chime is built in or chosen. It does not play a chime.
    func sayLockChimes() {
        presentLockChimes(speak: true)
    }

    func answerLockChimes(speak: Bool) -> TurnResult {
        presentLockChimes(speak: speak)
        return TurnResult(spoken: lockChimeLine())
    }

    private func presentLockChimes(speak: Bool) {
        let parts = lockChimeParts()
        let line = LockChimeAsk.line(work: parts.work, lock: parts.lock, wake: parts.wake)
        let plan = LockChimeDraw.plan(work: parts.work, lock: parts.lock, wake: parts.wake)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The lock and wake switch, and Built-in when a path is empty. A chosen file is named only as Chosen.
    /// Reading them does not play a chime.
    private func lockChimeParts() -> (work: String, lock: String, wake: String) {
        let store = SettingsStore.shared
        func kind(_ id: String) -> String {
            store.string(id).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Built-in" : "Chosen"
        }
        return (store.bool(ChimeSettingsKey.enabled) ? "On" : "Off", kind(ChimeSettingsKey.closePath), kind(ChimeSettingsKey.openPath))
    }

    private func lockChimeLine() -> String {
        let parts = lockChimeParts()
        return LockChimeAsk.line(work: parts.work, lock: parts.lock, wake: parts.wake)
    }

    /// Face presence settings, or a spoken "how's face presence set", say the switch and the lock wait. They do not open the camera or lock the Mac.
    func sayFacePresenceSet() {
        presentFacePresenceSet(speak: true)
    }

    func answerFacePresenceSet(speak: Bool) -> TurnResult {
        presentFacePresenceSet(speak: speak)
        return TurnResult(spoken: facePresenceSetLine())
    }

    private func presentFacePresenceSet(speak: Bool) {
        let parts = facePresenceSetParts()
        let line = FacePresenceSetAsk.line(work: parts.work, wait: parts.wait)
        let plan = FacePresenceSetDraw.plan(work: parts.work, wait: parts.wait)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The face-presence switch and Lock after absent for. An empty wait follows the catalog default.
    /// Reading them does not open the camera or lock the Mac.
    private func facePresenceSetParts() -> (work: String, wait: String) {
        let store = SettingsStore.shared
        let stored = store.string("face.lockAfter").trimmingCharacters(in: .whitespacesAndNewlines)
        let wait = stored.isEmpty ? "2 minutes" : stored
        return (store.bool("face.presence") ? "On" : "Off", wait)
    }

    private func facePresenceSetLine() -> String {
        let parts = facePresenceSetParts()
        return FacePresenceSetAsk.line(work: parts.work, wait: parts.wait)
    }

    /// Research settings, or a spoken "how's research set", say the depth and where reports save. They do not start research.
    func sayResearchSetup() {
        presentResearchSetup(speak: true)
    }

    func answerResearchSetup(speak: Bool) -> TurnResult {
        presentResearchSetup(speak: speak)
        return TurnResult(spoken: researchSetupLine())
    }

    private func presentResearchSetup(speak: Bool) {
        let parts = researchSetupParts()
        let line = ResearchSetupAsk.line(depth: parts.depth, save: parts.save)
        let plan = ResearchSetupDraw.plan(depth: parts.depth, save: parts.save)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Depth menu, and Default when the folder path is empty. A chosen folder is named only as Chosen.
    /// Reading them does not start research.
    private func researchSetupParts() -> (depth: String, save: String) {
        let store = SettingsStore.shared
        let stored = store.string("research.depth").trimmingCharacters(in: .whitespacesAndNewlines)
        let depth = stored.isEmpty ? "Quick" : stored
        let folder = store.string("research.folder").trimmingCharacters(in: .whitespacesAndNewlines)
        return (depth, folder.isEmpty ? "Default" : "Chosen")
    }

    private func researchSetupLine() -> String {
        let parts = researchSetupParts()
        return ResearchSetupAsk.line(depth: parts.depth, save: parts.save)
    }

    /// Scribe settings, or a spoken "how's scribe set", say when a meeting starts and what holds an automatic start. They do not start a meeting.
    func sayScribeSetup() {
        presentScribeSetup(speak: true)
    }

    func answerScribeSetup(speak: Bool) -> TurnResult {
        presentScribeSetup(speak: speak)
        return TurnResult(spoken: scribeSetupLine())
    }

    private func presentScribeSetup(speak: Bool) {
        let parts = scribeSetupParts()
        let line = ScribeSetupAsk.line(start: parts.start, hold: parts.hold)
        let plan = ScribeSetupDraw.plan(start: parts.start, hold: parts.hold)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// When a meeting starts, and the hold the Scribe card would show. An empty start follows the catalog default.
    /// Reading them does not start a meeting or ask for the microphone.
    private func scribeSetupParts() -> (start: String, hold: String) {
        let store = SettingsStore.shared
        let stored = store.string(ScribeAutoStartMode.settingID).trimmingCharacters(in: .whitespacesAndNewlines)
        let start = stored.isEmpty ? "Ask me" : stored
        let hold: String
        switch store.autoStartBlock() {
        case .microphoneNotAsked: hold = "Not yet"
        case .microphoneDenied: hold = "Denied"
        case .firstRecordingOwed: hold = "Once"
        case .notChosen, .noOptIn, nil: hold = "Clear"
        }
        return (start, hold)
    }

    private func scribeSetupLine() -> String {
        let parts = scribeSetupParts()
        return ScribeSetupAsk.line(start: parts.start, hold: parts.hold)
    }

    /// The language packs, or a spoken "which language packs", say the four packs. They do not install or remove one.
    func sayLanguagePacks() {
        presentLanguagePacks(speak: true)
    }

    func answerLanguagePacks(speak: Bool) -> TurnResult {
        presentLanguagePacks(speak: speak)
        return TurnResult(spoken: languagePackLine())
    }

    private func presentLanguagePacks(speak: Bool) {
        let parts = languagePackParts()
        let line = LanguagePackAsk.line(english: parts.english, french: parts.french, spanish: parts.spanish, portuguese: parts.portuguese)
        let plan = LanguagePackDraw.plan(english: parts.english, french: parts.french, spanish: parts.spanish, portuguese: parts.portuguese)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The four packs in card order. Reading them does not install or remove a pack.
    private func languagePackParts() -> (english: String, french: String, spanish: String, portuguese: String) {
        let state = LanguagePackController.shared.state
        func word(_ status: LanguagePackStatus) -> String {
            switch status {
            case .installed: "Installed"
            case .installing: "Installing"
            case .queued: "Queued"
            case .deferredForLowPower: "Waiting"
            case .failed: "Failed"
            case .unsupportedOnThisMac: "Unavailable"
            case .notInstalled: "Missing"
            }
        }
        return (
            word(state.status(of: .english)),
            word(state.status(of: .french)),
            word(state.status(of: .spanish)),
            word(state.status(of: .portuguese))
        )
    }

    private func languagePackLine() -> String {
        let parts = languagePackParts()
        return LanguagePackAsk.line(english: parts.english, french: parts.french, spanish: parts.spanish, portuguese: parts.portuguese)
    }

    /// Speaker recognition, or a spoken "how's speaker recognition set", says the two models and call-window names. It does not download a model.
    func saySpeakerSetup() {
        presentSpeakerSetup(speak: true)
    }

    func answerSpeakerSetup(speak: Bool) -> TurnResult {
        presentSpeakerSetup(speak: speak)
        return TurnResult(spoken: speakerSetupLine())
    }

    private func presentSpeakerSetup(speak: Bool) {
        let parts = speakerSetupParts()
        let line = SpeakerSetupAsk.line(apart: parts.apart, live: parts.live, names: parts.names)
        let plan = SpeakerSetupDraw.plan(apart: parts.apart, live: parts.live, names: parts.names)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The two model rows and whether call-window names are already on. A refresh only re-reads disk.
    /// Reading them does not download a model or ask for Accessibility.
    private func speakerSetupParts() -> (apart: String, live: String, names: String) {
        let live = StreamingDiarizerModelController.shared
        live.refresh()
        func word(_ state: ModelPreparation.State) -> String {
            switch state {
            case .ready: "Ready"
            case .preparing: "Downloading"
            case .failed: "Failed"
            case .idle: "Off"
            }
        }
        return (SpeakerModelSpokenState.word(), word(live.state), SpeakerSetupVoice.namesOn() ? "On" : "Off")
    }

    private func speakerSetupLine() -> String {
        let parts = speakerSetupParts()
        return SpeakerSetupAsk.line(apart: parts.apart, live: parts.live, names: parts.names)
    }

    /// The microphone, speech recognition and the camera, or a spoken "which voice permissions", say those three. They do not ask macOS.
    func sayAccessSet() {
        presentAccessSet(speak: true)
    }

    func answerAccessSet(speak: Bool) -> TurnResult {
        presentAccessSet(speak: speak)
        return TurnResult(spoken: accessSetLine())
    }

    private func presentAccessSet(speak: Bool) {
        let parts = AccessVoice.parts()
        let line = AccessSetAsk.line(mic: parts.mic, speech: parts.speech, camera: parts.camera)
        let plan = AccessSetDraw.plan(mic: parts.mic, speech: parts.speech, camera: parts.camera)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func accessSetLine() -> String {
        let parts = AccessVoice.parts()
        return AccessSetAsk.line(mic: parts.mic, speech: parts.speech, camera: parts.camera)
    }

    /// The extra agent sounds, or a spoken "which extra sounds", say the four switches. They do not play a sound.
    func sayExtraSounds() {
        presentExtraSounds(speak: true)
    }

    func answerExtraSounds(speak: Bool) -> TurnResult {
        presentExtraSounds(speak: speak)
        return TurnResult(spoken: extraSoundsLine())
    }

    private func presentExtraSounds(speak: Bool) {
        let parts = extraSoundParts()
        let line = ExtraSoundsAsk.line(timer: parts.timer, fail: parts.fail, start: parts.start, loop: parts.loop)
        let plan = ExtraSoundsDraw.plan(timer: parts.timer, fail: parts.fail, start: parts.start, loop: parts.loop)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Timer alarms, the failure sound, the start chime, and the working loop. Reading them does not play a sound.
    private func extraSoundParts() -> (timer: String, fail: String, start: String, loop: String) {
        let store = SettingsStore.shared
        func flag(_ id: String) -> String { store.bool(id) ? "On" : "Off" }
        return (flag("sound.timer"), flag("sound.failure"), flag("sound.agentStart"), flag("sound.runningLoop"))
    }

    private func extraSoundsLine() -> String {
        let parts = extraSoundParts()
        return ExtraSoundsAsk.line(timer: parts.timer, fail: parts.fail, start: parts.start, loop: parts.loop)
    }

    /// The other notch lights, or a spoken "which other notch lights", say which are on. They do not change them.
    func sayHudExtras() {
        presentHudExtras(speak: true)
    }

    func answerHudExtras(speak: Bool) -> TurnResult {
        presentHudExtras(speak: speak)
        return TurnResult(spoken: hudExtrasLine())
    }

    private func presentHudExtras(speak: Bool) {
        let words = hudExtraWords()
        let line = HudExtrasAsk.line(words: words)
        let plan = HudExtrasDraw.plan(words: words)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Mute, the system HUD, the screen edge, shortcut peeks, and an added event, for each one that is on.
    /// Reading them does not change the lights.
    private func hudExtraWords() -> [String] {
        let store = SettingsStore.shared
        let pairs = [
            ("lights.hud.mute", "Mute"),
            ("lights.hud.replaceSystem", "HUD"),
            ("lights.hud.screenEdge", "Edge"),
            ("lights.shortcutPeeks", "Peeks"),
            ("lights.eventGlow", "Event"),
        ]
        return pairs.compactMap { store.bool($0.0) ? $0.1 : nil }
    }

    private func hudExtrasLine() -> String {
        HudExtrasAsk.line(words: hudExtraWords())
    }

    /// The waves, or a spoken "how's the waves set", say the style and whether system audio is allowed. They do not ask or start the spectrum.
    func sayWavesSetup() {
        presentWavesSetup(speak: true)
    }

    func answerWavesSetup(speak: Bool) -> TurnResult {
        presentWavesSetup(speak: speak)
        return TurnResult(spoken: wavesSetupLine())
    }

    private func presentWavesSetup(speak: Bool) {
        let parts = wavesSetupParts()
        let line = WavesSetupAsk.line(style: parts.style, hear: parts.hear)
        let plan = WavesSetupDraw.plan(style: parts.style, hear: parts.hear)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Waves style menu, and the stored system-audio state. An empty style follows the catalog default.
    /// Reading them does not ask for system audio or start the spectrum.
    private func wavesSetupParts() -> (style: String, hear: String) {
        let stored = SettingsStore.shared.string("waves.style").trimmingCharacters(in: .whitespacesAndNewlines)
        let style = stored.isEmpty ? "Bars" : stored
        return (style, AudioSpectrumService.shared.permission.label)
    }

    private func wavesSetupLine() -> String {
        let parts = wavesSetupParts()
        return WavesSetupAsk.line(style: parts.style, hear: parts.hear)
    }

    /// Displays without a notch, or a spoken "how's the notchless shape", say Pill or Notch and whether it is shown. They do not change the shape.
    func sayNotchless() {
        presentNotchless(speak: true)
    }

    func answerNotchless(speak: Bool) -> TurnResult {
        presentNotchless(speak: speak)
        return TurnResult(spoken: notchlessLine())
    }

    private func presentNotchless(speak: Bool) {
        let parts = notchlessParts()
        let line = NotchlessAsk.line(shape: parts.shape, see: parts.see)
        let plan = NotchlessDraw.plan(shape: parts.shape, see: parts.see)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Shape control, and whether a display without a notch is showing it. Anything but Notch is Pill.
    /// Reading them does not change the shape or start calibration.
    private func notchlessParts() -> (shape: String, see: String) {
        let model = DrawnNotchModel.shared
        let shape = model.style == .drawn ? "Notch" : "Pill"
        let see: String
        switch model.availability {
        case .ready: see = "Shown"
        case .notShown: see = "Not shown"
        case .noDisplay: see = "No display"
        }
        return (shape, see)
    }

    private func notchlessLine() -> String {
        let parts = notchlessParts()
        return NotchlessAsk.line(shape: parts.shape, see: parts.see)
    }

    /// The Home backdrop, or a spoken "what's the home backdrop", says the drawing and whether it moves. It does not change the backdrop.
    func sayHomeBackdrop() {
        presentHomeBackdrop(speak: true)
    }

    func answerHomeBackdrop(speak: Bool) -> TurnResult {
        presentHomeBackdrop(speak: speak)
        return TurnResult(spoken: homeBackdropLine())
    }

    private func presentHomeBackdrop(speak: Bool) {
        let parts = homeBackdropParts()
        let line = HomeBackdropAsk.line(look: parts.look, motion: parts.motion)
        let plan = HomeBackdropDraw.plan(look: parts.look, motion: parts.motion)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Home backdrop picture. An unknown stored value is None, the same as the card. Reading it does not change the backdrop.
    private func homeBackdropParts() -> (look: String, motion: String) {
        let backdrop = HomeBackdrop.resolve(SettingsStore.shared.string(HomeBackdrop.settingID))
        return (backdrop.title, backdrop.movesByNature ? "Moves" : "Still")
    }

    private func homeBackdropLine() -> String {
        let parts = homeBackdropParts()
        return HomeBackdropAsk.line(look: parts.look, motion: parts.motion)
    }

    /// The start and stop sound, or a spoken "what's the dictation sound", says the cue. It does not play it.
    func sayDictationSound() {
        presentDictationSound(speak: true)
    }

    func answerDictationSound(speak: Bool) -> TurnResult {
        presentDictationSound(speak: speak)
        return TurnResult(spoken: dictationSoundLine())
    }

    private func presentDictationSound(speak: Bool) {
        let style = dictationSoundStyle()
        let line = DictationSoundAsk.line(style: style)
        let plan = DictationSoundDraw.plan(style: style)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Start and stop sound menu. An unknown saved value is Crystal, the same as the card.
    /// Reading it does not play the sound.
    private func dictationSoundStyle() -> String {
        DictationSettings.shared.cueStyle.title
    }

    private func dictationSoundLine() -> String {
        DictationSoundAsk.line(style: dictationSoundStyle())
    }

    /// Dictation history, or a spoken "how long is dictation kept", says the retention. It does not open history or delete anything.
    func sayDictationKeep() {
        presentDictationKeep(speak: true)
    }

    func answerDictationKeep(speak: Bool) -> TurnResult {
        presentDictationKeep(speak: speak)
        return TurnResult(spoken: dictationKeepLine())
    }

    private func presentDictationKeep(speak: Bool) {
        let span = dictationKeepSpan()
        let line = DictationKeepAsk.line(span: span)
        let plan = DictationKeepDraw.plan(span: span)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Keep for menu, including a custom day count. Zero or less is Forever, the same as the card.
    /// Reading it does not open history or delete anything.
    private func dictationKeepSpan() -> String {
        let days = DictationSettings.shared.keepDays
        return days <= 0 ? "Forever" : "\(days) days"
    }

    private func dictationKeepLine() -> String {
        DictationKeepAsk.line(span: dictationKeepSpan())
    }

    /// Accessibility, Calendar, and Reminders, or a spoken "which other permissions", say those three. They do not ask macOS.
    func sayGrantSet() {
        presentGrantSet(speak: true)
    }

    func answerGrantSet(speak: Bool) -> TurnResult {
        presentGrantSet(speak: speak)
        return TurnResult(spoken: grantSetLine())
    }

    private func presentGrantSet(speak: Bool) {
        let parts = PermissionsModel.grantWords()
        let line = GrantSetAsk.line(access: parts.access, calendar: parts.calendar, reminders: parts.reminders)
        let plan = GrantSetDraw.plan(access: parts.access, calendar: parts.calendar, reminders: parts.reminders)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func grantSetLine() -> String {
        let parts = PermissionsModel.grantWords()
        return GrantSetAsk.line(access: parts.access, calendar: parts.calendar, reminders: parts.reminders)
    }

    /// Jev, or a spoken "how's jev set", says whether it is on, whether a key is saved, and whether a limit is set. It does not read the key or the amount.
    func sayJevSetup() {
        presentJevSetup(speak: true)
    }

    func answerJevSetup(speak: Bool) -> TurnResult {
        presentJevSetup(speak: speak)
        return TurnResult(spoken: jevSetupLine())
    }

    private func presentJevSetup(speak: Bool) {
        let parts = jevSetupParts()
        let line = JevSetupAsk.line(work: parts.work, key: parts.key, limit: parts.limit)
        let plan = JevSetupDraw.plan(work: parts.work, key: parts.key, limit: parts.limit)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Whether Jev is ready, whether a key is saved, and whether a monthly limit is set. The key and the amount stay unread.
    private func jevSetupParts() -> (work: String, key: String, limit: String) {
        let center = IntelligenceCenter.shared
        let work = center.jevReadiness == .ready ? "On" : "Off"
        let key = center.hasJevKey ? "Saved" : "None"
        let limit = (center.jevBudget.monthlyCap ?? 0) > 0 ? "Set" : "None"
        return (work, key, limit)
    }

    private func jevSetupLine() -> String {
        let parts = jevSetupParts()
        return JevSetupAsk.line(work: parts.work, key: parts.key, limit: parts.limit)
    }

    /// The agent picker, or a spoken "what's the agent picker shortcut", says keyboard answers and the picker key. It does not change a shortcut.
    func sayPickerSetup() {
        presentPickerSetup(speak: true)
    }

    func answerPickerSetup(speak: Bool) -> TurnResult {
        presentPickerSetup(speak: speak)
        return TurnResult(spoken: pickerSetupLine())
    }

    private func presentPickerSetup(speak: Bool) {
        let parts = pickerSetupParts()
        let line = PickerSetupAsk.line(answer: parts.answer, open: parts.open)
        let plan = PickerSetupDraw.plan(answer: parts.answer, open: parts.open)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Keyboard answers, and the Open the agent picker menu. An unknown saved shortcut is Option-Command-Z, the same as the menu.
    /// Reading them does not change a shortcut.
    private func pickerSetupParts() -> (answer: String, open: String) {
        let answer = SettingsStore.shared.bool("shortcut.answerKeys") ? "On" : "Off"
        return (answer, ExtraPreferences.shared.openNotch.title)
    }

    private func pickerSetupLine() -> String {
        let parts = pickerSetupParts()
        return PickerSetupAsk.line(answer: parts.answer, open: parts.open)
    }

    /// The default agent, or a spoken "which default agent", says who opens a new chat. It does not open a chat.
    func sayDefaultAgent() {
        presentDefaultAgent(speak: true)
    }

    func answerDefaultAgent(speak: Bool) -> TurnResult {
        presentDefaultAgent(speak: speak)
        return TurnResult(spoken: defaultAgentLine())
    }

    private func presentDefaultAgent(speak: Bool) {
        let agent = defaultAgentName()
        let line = DefaultAgentAsk.line(agent: agent)
        let plan = DefaultAgentDraw.plan(agent: agent)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The two agent pictures. An empty saved value is Codex, the same as those pictures. Reading it does not open a chat.
    private func defaultAgentName() -> String {
        let stored = SettingsStore.shared.string("general.defaultAgent").trimmingCharacters(in: .whitespacesAndNewlines)
        if stored.isEmpty { return "Codex" }
        return stored
    }

    private func defaultAgentLine() -> String {
        DefaultAgentAsk.line(agent: defaultAgentName())
    }

    /// Location, Full Disk Access, and key access, or a spoken "how's location set", say those three. They do not ask macOS.
    func sayLocalAccess() {
        presentLocalAccess(speak: true)
    }

    func answerLocalAccess(speak: Bool) -> TurnResult {
        presentLocalAccess(speak: speak)
        return TurnResult(spoken: localAccessLine())
    }

    private func presentLocalAccess(speak: Bool) {
        let parts = PermissionsModel.localGrantWords()
        let line = LocalAccessAsk.line(place: parts.place, disk: parts.disk, keys: parts.keys)
        let plan = LocalAccessDraw.plan(place: parts.place, disk: parts.disk, keys: parts.keys)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    private func localAccessLine() -> String {
        let parts = PermissionsModel.localGrantWords()
        return LocalAccessAsk.line(place: parts.place, disk: parts.disk, keys: parts.keys)
    }

    /// The fast path, or a spoken "is the fast path on", says whether simple commands run at once. It does not run a command.
    func sayFastPath() {
        presentFastPath(speak: true)
    }

    func answerFastPath(speak: Bool) -> TurnResult {
        presentFastPath(speak: speak)
        return TurnResult(spoken: fastPathLine())
    }

    private func presentFastPath(speak: Bool) {
        let work = fastPathWork()
        let line = FastPathAsk.line(work: work)
        let plan = FastPathDraw.plan(work: work)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Fast path switch. An unset value is on, the same as the catalog. Reading it does not run a command.
    private func fastPathWork() -> String {
        SettingsStore.shared.bool("fastPath.enabled") ? "On" : "Off"
    }

    private func fastPathLine() -> String {
        FastPathAsk.line(work: fastPathWork())
    }

    /// Flick sensitivity, or a spoken "how's flick set", says Low, Normal, or High. It does not send a file.
    func sayFlickSetup() {
        presentFlickSetup(speak: true)
    }

    func answerFlickSetup(speak: Bool) -> TurnResult {
        presentFlickSetup(speak: speak)
        return TurnResult(spoken: flickSetupLine())
    }

    private func presentFlickSetup(speak: Bool) {
        let speed = flickSetupSpeed()
        let line = FlickSetupAsk.line(speed: speed)
        let plan = FlickSetupDraw.plan(speed: speed)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Flick sensitivity menu. An empty value is Normal, the catalog default. Reading it does not send a file.
    private func flickSetupSpeed() -> String {
        let stored = SettingsStore.shared.string("fling.flickSensitivity").trimmingCharacters(in: .whitespacesAndNewlines)
        return stored.isEmpty ? "Normal" : stored
    }

    private func flickSetupLine() -> String {
        FlickSetupAsk.line(speed: flickSetupSpeed())
    }

    /// The halo entrance, or a spoken "what's the halo entrance", says the animation. It does not play it.
    func sayHaloEntrance() {
        presentHaloEntrance(speak: true)
    }

    func answerHaloEntrance(speak: Bool) -> TurnResult {
        presentHaloEntrance(speak: speak)
        return TurnResult(spoken: haloEntranceLine())
    }

    private func presentHaloEntrance(speak: Bool) {
        let move = haloEntranceMove()
        let line = HaloEntranceAsk.line(move: move)
        let plan = HaloEntranceDraw.plan(move: move)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The Entrance animation menu. An unknown saved value is Sweep, the same as the menu. Reading it does not play the animation.
    private func haloEntranceMove() -> String {
        HaloEntrance.resolve(SettingsStore.shared.string("halo.entrance")).title
    }

    private func haloEntranceLine() -> String {
        HaloEntranceAsk.line(move: haloEntranceMove())
    }

    /// The talk microphone, or a spoken "which talk microphone", says where talk listens. It does not start listening or name a device.
    func sayTalkMic() {
        presentTalkMic(speak: true)
    }

    func answerTalkMic(speak: Bool) -> TurnResult {
        presentTalkMic(speak: speak)
        return TurnResult(spoken: talkMicLine())
    }

    private func presentTalkMic(speak: Bool) {
        let hear = talkMicHear()
        let line = TalkMicAsk.line(hear: hear)
        let plan = TalkMicDraw.plan(hear: hear)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// Automatic, this Mac's microphone, a chosen input, or unavailable when a loaded list no longer has it.
    /// A device name is not spoken. An empty device list does not start a scan. Reading does not start listening.
    private func talkMicHear() -> String {
        let choice = TalkMicrophoneChoice(stored: SettingsStore.shared.string(TalkMicrophoneChoice.settingID))
        switch choice {
        case .automatic: return "Automatic"
        case .builtIn: return TalkMicrophoneChoice.builtInTitle
        case .device(let uid):
            let devices = MicrophoneTester.shared.devices
            if !devices.isEmpty, !devices.contains(where: { $0.uid == uid }) { return "Unavailable" }
            return "Chosen"
        }
    }

    private func talkMicLine() -> String {
        TalkMicAsk.line(hear: talkMicHear())
    }

    /// Visual explanation, or a spoken "how's the explanation set", says the shortcut and whether requests stay on this Mac. It does not start one.
    func sayExplainSetup() {
        presentExplainSetup(speak: true)
    }

    func answerExplainSetup(speak: Bool) -> TurnResult {
        presentExplainSetup(speak: speak)
        return TurnResult(spoken: explainSetupLine())
    }

    private func presentExplainSetup(speak: Bool) {
        let parts = explainSetupParts()
        let line = ExplainSetupAsk.line(key: parts.key, local: parts.local)
        let plan = ExplainSetupDraw.plan(key: parts.key, local: parts.local)
        deliverExplainPlan(plan, line: line, speak: speak)
    }

    /// The spoken-request shortcut and local-only. Anything but Command-Shift-V uses Command-Shift-Space, the same as the Speak button.
    /// Reading them does not start an explanation.
    private func explainSetupParts() -> (key: String, local: String) {
        let store = SettingsStore.shared
        let stored = store.string("explanation.shortcut")
        let key = stored == "Command-Shift-V" ? stored : "Command-Shift-Space"
        let local = store.string("explanation.localOnly") == "true" ? "On" : "Off"
        return (key, local)
    }

    private func explainSetupLine() -> String {
        let parts = explainSetupParts()
        return ExplainSetupAsk.line(key: parts.key, local: parts.local)
    }

    /// Proactive notices, or a spoken "how's proactive set", say the morning brief and due to-dos. They do not show a brief.
    func sayProactiveSetup() {
        presentProactiveSetup(speak: true)
    }
}

import Foundation

/// What Zeus does with a reminder-shaped request.
public enum ReminderAction: Equatable, Sendable {
    /// An Apple Reminder due at `due`, with an alarm at that time.
    case timedReminder(title: String, due: Date)
    /// A countdown that rings as a local notification.
    case timer(seconds: Int)
    /// No clock time: today's to-do behaviour, with the words as said ("call Mom on Friday").
    case todo(String)
}

/// A request turned into one action and the sentence Zeus says back. Pure, like `ReminderParse`.
public struct ReminderPlan: Equatable, Sendable {
    public let action: ReminderAction
    /// The confirmation, in the language of the request.
    public let spoken: String
    public let isFrench: Bool

    public init(action: ReminderAction, spoken: String, isFrench: Bool) {
        self.action = action
        self.spoken = spoken
        self.isFrench = isFrench
    }

    /// Timer phrases first, then reminders. Nil when the words are neither.
    public static func make(_ text: String, now: Date, locale: Locale, timeZone: TimeZone) -> ReminderPlan? {
        if let timer = timer(text) { return timer }
        guard let result = ReminderParse.parse(text, now: now, locale: locale, timeZone: timeZone) else { return nil }
        let french = result.isFrench
        guard let due = result.due, result.hasClock else {
            return ReminderPlan(action: .todo(result.text), spoken: french ? "Ajouté à tes tâches : \(result.text)." : "Added to your to-dos: \(result.text).", isFrench: french)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        let when: String
        if let relative = result.relativeSeconds {
            when = (french ? "dans " : "in ") + durationText(relative, french: french)
        } else {
            let label = dayLabel(due, now: now, calendar: calendar, french: french)
            when = french ? "à \(clockText(due, calendar: calendar, french: true)) \(label)" : "for \(clockText(due, calendar: calendar, french: false)) \(label)"
        }
        let spoken = french ? "Rappel programmé \(when) : \(result.task)." : "Reminder set \(when): \(result.task)."
        return ReminderPlan(action: .timedReminder(title: result.task, due: due), spoken: spoken, isFrench: french)
    }

    // MARK: Timers

    private static let timerWords: Set<String> = ["timer", "minuteur", "countdown"]
    private static let timerVerbs: Set<String> = ["set", "start", "create", "make", "put", "run", "begin", "please", "zeus",
                                                  "mets", "met", "lance", "demarre", "regle", "programme"]
    private static let articles: Set<String> = ["a", "an", "the", "un", "une", "le"]
    private static let prepositions: Set<String> = ["for", "of", "at", "to", "de", "pour", "sur"]
    private static let politeTail: Set<String> = ["please", "stp", "svp", "pls"]
    private static let frenchTimer: Set<String> = ["minuteur", "mets", "met", "lance", "demarre", "regle", "programme", "pour", "sur", "de"]

    /// "set a timer for 10 minutes", "a 25 minute timer", "timer 90 seconds", "minuteur 10 minutes", "mets un minuteur de 5 minutes".
    /// Strict: only glue words around one length of at most 24 hours, so a question about a timer is not a timer.
    private static func timer(_ text: String) -> ReminderPlan? {
        let n = ReminderParse.tokens(text).map(\.norm)
        guard let at = n.firstIndex(where: { timerWords.contains($0) }) else { return nil }
        var before = Array(n[..<at])
        var after = Array(n[(at + 1)...])
        while let first = before.first, timerVerbs.contains(first) { before.removeFirst() }
        while let last = after.last, politeTail.contains(last) { after.removeLast() }
        if before.count == 1, articles.contains(before[0]) { before = [] }
        while let first = after.first, prepositions.contains(first) { after.removeFirst() }

        func whole(_ words: [String]) -> Int? {
            guard !words.isEmpty, let span = ReminderParse.duration(words, from: 0), span.length == words.count else { return nil }
            let seconds = span.days * 86_400 + span.seconds
            return (1...86_400).contains(seconds) ? seconds : nil
        }
        var seconds: Int?
        if !before.isEmpty {
            seconds = whole(before) ?? (articles.contains(before[0]) ? whole(Array(before.dropFirst())) : nil)
            guard seconds != nil else { return nil }
        }
        if !after.isEmpty {
            guard seconds == nil, let tail = whole(after) else { return nil }
            seconds = tail
        }
        guard let seconds else { return nil }
        let french = n.contains { frenchTimer.contains($0) }
        let length = durationText(seconds, french: french)
        return ReminderPlan(action: .timer(seconds: seconds), spoken: french ? "Minuteur réglé sur \(length)." : "Timer set for \(length).", isFrench: french)
    }

    // MARK: Words said back

    /// "1 hour 30 minutes", "20 minutes", "3 days"; French: "1 heure 30 minutes".
    static func durationText(_ total: Int, french: Bool) -> String {
        let parts: [(Int, String, String, String, String)] = [
            (total / 86_400, "day", "days", "jour", "jours"),
            (total % 86_400 / 3600, "hour", "hours", "heure", "heures"),
            (total % 3600 / 60, "minute", "minutes", "minute", "minutes"),
            (total % 60, "second", "seconds", "seconde", "secondes"),
        ]
        let words = parts.filter { $0.0 > 0 }.map { count, one, many, frOne, frMany in
            "\(count) " + (french ? (count == 1 ? frOne : frMany) : (count == 1 ? one : many))
        }
        return words.isEmpty ? (french ? "0 seconde" : "0 seconds") : words.joined(separator: " ")
    }

    private static func clockText(_ date: Date, calendar: Calendar, french: Bool) -> String {
        let hour = calendar.component(.hour, from: date), minute = calendar.component(.minute, from: date)
        let padded = minute < 10 ? "0\(minute)" : "\(minute)"
        if french { return minute == 0 ? "\(hour) h" : "\(hour) h \(padded)" }
        let twelve = hour % 12 == 0 ? 12 : hour % 12
        return (minute == 0 ? "\(twelve)" : "\(twelve):\(padded)") + (hour < 12 ? " AM" : " PM")
    }

    private static let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let frenchWeekdays = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let frenchMonths = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."]

    private static func dayLabel(_ due: Date, now: Date, calendar: Calendar, french: Bool) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        let weekday = calendar.component(.weekday, from: due) - 1
        let day = calendar.component(.day, from: due), month = calendar.component(.month, from: due) - 1
        switch days {
        case 0: return french ? "aujourd'hui" : "today"
        case 1: return french ? "demain" : "tomorrow"
        case 2...6: return french ? frenchWeekdays[weekday] : weekdayNames[weekday]
        default: return french ? "le \(day) \(frenchMonths[month])" : "on \(months[month]) \(day)"
        }
    }
}

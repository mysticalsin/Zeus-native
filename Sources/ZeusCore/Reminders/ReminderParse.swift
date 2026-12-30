import Foundation

/// Reads a reminder request ("remind me to call Mom at 7", "rappelle-moi dans 20 minutes de vérifier le four") into a task
/// and an optional due date. Pure: the caller passes `now`, the locale and the time zone, so nothing here reads the clock.
/// English and French. Written fresh for Zeus from the plan's phrase list; no OpenUltron code is used.
///
/// Rules, in the order a person would check them:
/// When unsure the reader returns no time and the words fall through; it never guesses a wrong one.
/// - A clock time with no am/pm ("at 7") takes the next 7:00 or 19:00 still ahead today; on a later day only a morning hour
///   (9 to 11) is read, other bare hours fall through. "At 12" is noon, "at 12am" and "midnight" are 00:00.
///   With "tonight" or "this evening", 12 is midnight (the next day) and 1 to 4 (5 at night) fall through.
/// - French h-forms ("19h", "7 heures") are 24-hour. A bare "at N" counts only at the end, right after the lead, beside a day
///   or part of the day, or before to/that/de/pour; an h-form needs a marker word or a day beside it.
/// - A time already past today rolls to tomorrow only when no day was said; an explicit today that is past gives no time.
///   A weekday is the next one, today included while it is still ahead; "next friday" said earlier in that week gives no time.
/// - "In 3 days" keeps the wall-clock time across a daylight-saving change; "in 8 hours" is exactly 8 hours.
/// - A day with no clock ("on Friday", "tomorrow") is a date, not a time: `hasClock` is false and the due hour is a 9:00 placeholder.
public enum ReminderParse {
    public struct Result: Equatable, Sendable {
        /// What to remember, with the lead and the time words removed ("call Mom").
        public let task: String
        /// Everything after the lead with the time words kept ("call Mom on Friday"), for the untimed to-do.
        public let text: String
        /// The due time, or nil when the words carry no day or time.
        public let due: Date?
        /// True for a clock time, a part of the day or "in 20 minutes". False for a day alone and when there is no due date.
        public let hasClock: Bool
        /// Seconds from now when the request was "in 20 minutes" (days counted as 86 400), else nil.
        public let relativeSeconds: Int?
        public let isFrench: Bool
    }

    // MARK: Entry

    public static func parse(_ text: String, now: Date, locale: Locale, timeZone: TimeZone) -> Result? {
        let all = tokens(text)
        guard let lead = leads.first(where: { lead in all.count >= lead.words.count && zip(all, lead.words).allSatisfy { $0.norm == $1 } }) else { return nil }
        let rest = Array(all.dropFirst(lead.words.count))
        guard !rest.isEmpty else { return nil }
        let norm = rest.map(\.norm)
        guard !questionWords.contains(norm[0]) else { return nil }
        let french = lead.french || norm.contains { frenchMarkers.contains($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale

        let found = scan(norm, french: french)
        let task = clean(rest.enumerated().filter { !found.consumed.contains($0.offset) }.map(\.element))
        let whole = clean(rest)
        let unread = hasUnreadDate(norm, found: found, french: french)
        guard let due = found.hasTime && !unread ? resolve(found, now: now, calendar: calendar) : nil else {
            return whole.isEmpty ? nil : Result(task: whole, text: whole, due: nil, hasClock: false, relativeSeconds: nil, isFrench: french)
        }
        guard !task.isEmpty else { return nil }
        let relative = found.relative.map { $0.days * 86_400 + $0.seconds }
        return Result(task: task, text: whole, due: due, hasClock: found.hasClock, relativeSeconds: relative, isFrench: french)
    }

    // MARK: Words

    struct Token: Equatable {
        let raw: String
        let norm: String
    }

    private static let outerPunctuation = CharacterSet(charactersIn: ",.;:!?\"()[]\u{201C}\u{201D}\u{00AB}\u{00BB}")

    static func tokens(_ text: String) -> [Token] {
        let cleaned = text.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
        return cleaned.split(whereSeparator: \.isWhitespace).compactMap { piece in
            let raw = String(piece)
            var norm = raw.lowercased().folding(options: .diacriticInsensitive, locale: nil).trimmingCharacters(in: outerPunctuation)
            norm = norm.replacingOccurrences(of: "a.m", with: "am").replacingOccurrences(of: "p.m", with: "pm")
            return norm.isEmpty ? nil : Token(raw: raw, norm: norm)
        }
    }

    private static let leads: [(words: [String], french: Bool)] = [
        (["remind", "me"], false), (["remind", "us"], false),
        (["set", "a", "reminder"], false), (["set", "reminder"], false), (["add", "a", "reminder"], false),
        (["create", "a", "reminder"], false), (["make", "a", "reminder"], false),
        (["rappelle-moi"], true), (["rappelle", "moi"], true),
        (["mets", "un", "rappel"], true), (["ajoute", "un", "rappel"], true), (["cree", "un", "rappel"], true), (["programme", "un", "rappel"], true),
    ]

    /// "remind me what's in 10 minutes on my calendar" asks something; it is not a reminder.
    private static let questionWords: Set<String> = [
        "what", "what's", "when", "where", "which", "how", "why", "who", "if", "whether",
        "quoi", "quand", "comment", "pourquoi", "qui", "si", "ou", "quel", "quelle",
        "whats", "est-ce", "qu'est-ce",
    ]

    private static let frenchMarkers: Set<String> = [
        "demain", "apres-demain", "aujourd'hui", "soir", "matin", "midi", "minuit", "heure", "heures", "dans",
        "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche", "prochain",
    ]

    private static let weekdays: [String: Int] = [
        "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7,
        "dimanche": 1, "lundi": 2, "mardi": 3, "mercredi": 4, "jeudi": 5, "vendredi": 6, "samedi": 7,
    ]

    private static let numberWords: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18,
        "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60,
        "un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "sept": 7, "huit": 8, "neuf": 9, "dix": 10,
        "onze": 11, "douze": 12, "treize": 13, "quatorze": 14, "quinze": 15, "seize": 16, "vingt": 20, "trente": 30,
        "quarante": 40, "cinquante": 50, "soixante": 60,
    ]

    private enum Unit { case second, minute, hour, day, week }

    private static let units: [String: Unit] = [
        "sec": .second, "secs": .second, "second": .second, "seconds": .second, "seconde": .second, "secondes": .second,
        "min": .minute, "mins": .minute, "minute": .minute, "minutes": .minute, "mn": .minute,
        "h": .hour, "hr": .hour, "hrs": .hour, "hour": .hour, "hours": .hour, "heure": .hour, "heures": .hour,
        "day": .day, "days": .day, "jour": .day, "jours": .day,
        "week": .week, "weeks": .week, "semaine": .week, "semaines": .week,
    ]

    // MARK: Durations

    struct Span: Equatable {
        var days = 0
        var seconds = 0
        var length = 0
    }

    private static func numberValue(_ word: String) -> Int? {
        if let value = numberWords[word] { return value }
        let parts = word.split(separator: "-").map(String.init)
        if parts.count == 2, let tens = numberWords[parts[0]], let ones = numberWords[parts[1]], tens >= 20, ones < 10 { return tens + ones }
        return nil
    }

    /// An amount at `index`: digits (with a decimal point), a number word, a compound like "twenty five", or "a"/"an" before a unit.
    private static func amount(_ n: [String], _ index: Int) -> (value: Double, length: Int)? {
        let word = n[index]
        if !word.isEmpty, word.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }), let value = Double(word.replacingOccurrences(of: ",", with: ".")) {
            return (value, 1)
        }
        if var value = numberValue(word) {
            if value >= 20, value < 100, index + 1 < n.count, let ones = numberWords[n[index + 1]], ones < 10, units[n[index + 1]] == nil {
                value += ones
                return (Double(value), 2)
            }
            return (Double(value), 1)
        }
        if ["a", "an"].contains(word), index + 1 < n.count, units[n[index + 1]] != nil { return (1, 1) }
        return nil
    }

    private static func add(_ amount: Double, _ unit: Unit, to span: inout Span) {
        switch unit {
        case .second: span.seconds += Int(amount.rounded())
        case .minute: span.seconds += Int((amount * 60).rounded())
        case .hour: span.seconds += Int((amount * 3600).rounded())
        case .day, .week:
            let days = amount * (unit == .week ? 7 : 1)
            span.days += Int(days.rounded(.down))
            span.seconds += Int(((days - days.rounded(.down)) * 86_400).rounded())
        }
    }

    private static let compounds: [(words: [String], seconds: Int)] = [
        (["a", "quarter", "of", "an", "hour"], 900), (["quarter", "of", "an", "hour"], 900), (["un", "quart", "d'heure"], 900),
        (["half", "an", "hour"], 1800), (["half", "a", "hour"], 1800), (["half", "hour"], 1800),
        (["une", "demi", "heure"], 1800), (["une", "demi-heure"], 1800), (["demi-heure"], 1800),
    ]

    /// "1 hour 30" and "1 h 30": a bare number right after an hour amount, with nothing after it but a connector, is the minutes.
    private static func addBareMinutes(_ n: [String], to span: inout Span, at tail: Int) {
        guard tail < n.count, n[tail].count <= 2, let minutes = Int(n[tail]), (1..<60).contains(minutes) else { return }
        let after = tail + 1
        guard after >= n.count || ["to", "that", "de", "pour", "que", "d'", "qu'", "please", "stp"].contains(n[after])
                || n[after].hasPrefix("d'") || n[after].hasPrefix("qu'") else { return }
        add(Double(minutes), .minute, to: &span)
        span.length += 1
    }

    /// One chunk of a duration starting at `index`: "20 minutes", "an hour", "half an hour", "20min", "1h30", "2 heures et demie".
    private static func chunk(_ n: [String], _ index: Int) -> Span? {
        for compound in compounds where index + compound.words.count <= n.count && Array(n[index..<(index + compound.words.count)]) == compound.words {
            return Span(days: 0, seconds: compound.seconds, length: compound.words.count)
        }
        let word = n[index]
        // "1h30", "20min", "2h"
        if let first = word.firstIndex(where: { !$0.isNumber && $0 != "." }), first != word.startIndex,
           let value = Double(word[..<first]) {
            let suffix = String(word[first...])
            if suffix.hasPrefix("h"), let minutes = Int(suffix.dropFirst()), (0..<60).contains(minutes) {
                var span = Span(length: 1)
                add(value, .hour, to: &span); add(Double(minutes), .minute, to: &span)
                return span
            }
            if let unit = units[suffix] {
                var span = Span(length: 1)
                add(value, unit, to: &span)
                if unit == .hour { addBareMinutes(n, to: &span, at: index + 1) }
                return span
            }
            return nil
        }
        guard let (value, valueLength) = amount(n, index), index + valueLength < n.count, let unit = units[n[index + valueLength]] else { return nil }
        var span = Span(length: valueLength + 1)
        add(value, unit, to: &span)
        if unit == .hour {
            let tail = index + span.length
            let extras: [([String], Int)] = [(["and", "a", "half"], 1800), (["et", "demie"], 1800), (["et", "demi"], 1800), (["and", "a", "quarter"], 900), (["et", "quart"], 900)]
            var extended = false
            for (words, seconds) in extras where tail + words.count <= n.count && Array(n[tail..<(tail + words.count)]) == words {
                span.seconds += seconds; span.length += words.count
                extended = true
                break
            }
            if !extended { addBareMinutes(n, to: &span, at: tail) }
        }
        return span
    }

    /// Chunks joined by "and" / "et": "2 hours and 15 minutes". Nil when nothing parses or the total is zero or over a year.
    static func duration(_ n: [String], from start: Int) -> Span? {
        var total = Span()
        var index = start
        while index < n.count {
            var at = index
            if total.length > 0, n[at] == "and" || n[at] == "et" { at += 1 }
            guard at < n.count, let next = chunk(n, at) else { break }
            total.days += next.days; total.seconds += next.seconds
            index = at + next.length
            total.length = index - start
        }
        let seconds = total.days * 86_400 + total.seconds
        guard total.length > 0, seconds > 0, seconds <= 366 * 86_400 else { return nil }
        return total
    }

    // MARK: Scanning for time words

    private enum DayRef: Equatable {
        case offset(Int)
        case weekday(Int, next: Bool)
    }

    private enum Part { case morning, afternoon, evening, night }

    private struct Clock {
        /// 0...23 when `fixed`; otherwise 1...11, still waiting for a morning or evening reading.
        var hour: Int
        var minute: Int
        var fixed: Bool
        /// A 12 with no am/pm: noon, unless "tonight" or "this evening" makes it midnight.
        var twelveHour = false
        /// Written "19h" or "7 heures": 24-hour, except that 1 to 11 with a part of the day reads through the part table.
        var hForm = false
    }

    private struct Found {
        var consumed = Set<Int>()
        var day: DayRef?
        var part: Part?
        var clock: Clock?
        var relative: (days: Int, seconds: Int)?
        /// A mix the reader cannot place ("in 5 minutes tomorrow"): no time at all.
        var invalid = false
        var hasTime: Bool { day != nil || part != nil || clock != nil || relative != nil }
        var hasClock: Bool { clock != nil || part != nil || relative != nil }
    }

    private static let partWords: [String: Part] = [
        "morning": .morning, "matin": .morning, "afternoon": .afternoon, "apres-midi": .afternoon, "l'apres-midi": .afternoon,
        "evening": .evening, "soir": .evening, "night": .night, "nuit": .night,
    ]

    private static func scan(_ n: [String], french: Bool) -> Found {
        var found = Found()
        var lastEnd = -1
        var todayWord: Range<Int>?
        var index = 0
        while index < n.count {
            if found.relative == nil, let match = relative(n, index) {
                found.relative = match.value
                found.consumed.formUnion(index..<(index + match.length))
                index += match.length
                lastEnd = index
                continue
            }
            if found.clock == nil, let match = clock(n, index, french: french, adjacent: lastEnd == index) {
                found.clock = match.value
                found.consumed.formUnion(index..<(index + match.length))
                index += match.length
                lastEnd = index
                continue
            }
            if found.day == nil, let match = day(n, index) {
                found.day = match.day
                if let part = match.part { found.part = found.part ?? part }
                if match.bareToday { todayWord = index..<(index + match.length) }
                found.consumed.formUnion(index..<(index + match.length))
                index += match.length
                lastEnd = index
                continue
            }
            if found.part == nil, let match = part(n, index, adjacent: lastEnd == index) {
                found.part = match.value
                found.consumed.formUnion(index..<(index + match.length))
                index += match.length
                continue
            }
            index += 1
        }
        // "in 2 days at 9am": a whole-day span plus a clock or part of day is a day and a clock; any other mix is unreadable.
        if let relative = found.relative, found.day != nil || found.clock != nil || found.part != nil {
            if found.day == nil, relative.days > 0, relative.seconds == 0 {
                found.day = .offset(relative.days)
                found.relative = nil
            } else {
                found.invalid = true
            }
        }
        // "today" on its own says nothing the sentence needs; leave it in the words.
        if let todayWord, found.clock == nil, found.part == nil, found.relative == nil, !found.invalid {
            found.consumed.subtract(todayWord)
            found.day = nil
        }
        return found
    }

    private static func relative(_ n: [String], _ index: Int) -> (value: (days: Int, seconds: Int), length: Int)? {
        guard n[index] == "in" || n[index] == "dans", let span = duration(n, from: index + 1) else { return nil }
        return ((span.days, span.seconds), 1 + span.length)
    }

    private static let dayPrefixes: Set<String> = ["on", "next", "this", "le", "ce", "cet", "coming"]

    private static func day(_ n: [String], _ index: Int) -> (day: DayRef, part: Part?, length: Int, bareToday: Bool)? {
        var at = index
        var next = false
        var demonstrative = false
        while at < n.count, dayPrefixes.contains(n[at]) {
            if n[at] == "next" { next = true }
            if ["this", "ce", "cet"].contains(n[at]) { demonstrative = true }
            at += 1
        }
        guard at < n.count else { return nil }
        let word = n[at]
        func used(_ count: Int) -> Int { at + count - index }
        if word == "day", at + 2 < n.count, n[at + 1] == "after", n[at + 2] == "tomorrow" { return (.offset(2), nil, used(3), false) }
        if word == "after", at + 1 < n.count, n[at + 1] == "tomorrow" { return (.offset(2), nil, used(2), false) }
        if word == "apres-demain" { return (.offset(2), nil, used(1), false) }
        if word == "apres", at + 1 < n.count, n[at + 1] == "demain" { return (.offset(2), nil, used(2), false) }
        if word == "tomorrow" || word == "demain" { return (.offset(1), nil, used(1), false) }
        if word == "today" || word == "aujourd'hui" { return (.offset(0), nil, used(1), true) }
        if word == "tonight" { return (.offset(0), .night, used(1), false) }
        if demonstrative, let part = partWords[word] { return (.offset(0), part, used(1), false) }
        if let weekday = weekdays[word] {
            var length = used(1)
            if at + 1 < n.count, n[at + 1] == "prochain" { next = true; length += 1 }
            return (.weekday(weekday, next: next), nil, length, false)
        }
        return nil
    }

    private static func part(_ n: [String], _ index: Int, adjacent: Bool) -> (value: Part, length: Int)? {
        var at = index
        var prefixed = false
        if n[at] == "in", at + 1 < n.count, n[at + 1] == "the" {
            at += 2; prefixed = true
        } else if ["in", "this", "du", "le", "de", "ce"].contains(n[at]) {
            at += 1; prefixed = true
        }
        guard at < n.count, let part = partWords[n[at]], prefixed || adjacent else { return nil }
        return (part, at + 1 - index)
    }

    private static let setWords: [String: Int] = ["noon": 12, "midi": 12, "midnight": 0, "minuit": 0]

    private static let politeWords: Set<String> = ["please", "pls", "stp", "svp", "thanks", "thx", "merci", "s'il", "te", "vous", "plait"]
    private static let afterTimeWords: Set<String> = ["to", "that", "de", "pour", "que", "d'", "qu'"]

    /// Whether a bare time that ends at `end` sits where a person would put one: the end of the sentence, right after the lead,
    /// or before the task ("at 7 to call", "a 7h de ranger") or a day or part of the day.
    private static func boundary(_ n: [String], start: Int, end: Int) -> Bool {
        if start == 0 { return true }
        if end >= n.count || n[end...].allSatisfy({ politeWords.contains($0) }) { return true }
        let next = n[end]
        // "look at 3 to 5 options": a number after "to" makes it a range, not the end of a time.
        if next == "to", end + 1 < n.count, Int(n[end + 1]) != nil || numberValue(n[end + 1]) != nil { return false }
        if afterTimeWords.contains(next) || next.hasPrefix("d'") || next.hasPrefix("qu'") { return true }
        return day(n, end) != nil || part(n, end, adjacent: true) != nil
    }

    private static func clock(_ n: [String], _ index: Int, french: Bool, adjacent: Bool) -> (value: Clock, length: Int)? {
        var at = index
        var marked = false
        var pour = false
        if ["at", "around", "vers"].contains(n[at]) || (french && ["a", "pour"].contains(n[at])) {
            marked = true
            pour = n[at] == "pour"
            at += 1
        }
        guard at < n.count else { return nil }
        if let hour = setWords[n[at]] {
            guard marked || adjacent else { return nil }
            return (Clock(hour: hour, minute: 0, fixed: true), at + 1 - index)
        }
        var word = n[at]
        var meridian: Bool?   // true = pm
        for (suffix, isPM) in [("am", false), ("pm", true)] where word.hasSuffix(suffix) && word.count > suffix.count {
            word = String(word.dropLast(suffix.count)); meridian = isPM
        }
        var hour: Int, minute = 0
        var hasH = false, hasColon = false, oclock = false
        if let colon = word.firstIndex(of: ":") {
            guard let h = Int(word[..<colon]), let m = Int(word[word.index(after: colon)...]), word[word.index(after: colon)...].count == 2 else { return nil }
            hour = h; minute = m; hasColon = true
        } else if let h = word.firstIndex(of: "h"), word[..<h].allSatisfy(\.isNumber), !word[..<h].isEmpty {
            guard let hh = Int(word[..<h]) else { return nil }
            let tail = word[word.index(after: h)...]
            if tail.isEmpty { minute = 0 } else if tail.count == 2, let m = Int(tail) { minute = m } else { return nil }
            hour = hh; hasH = true
        } else if let h = Int(word), word.count <= 2 {
            hour = h
        } else {
            return nil
        }
        var length = at + 1 - index
        let bare = !hasColon && !hasH
        // "7 pm", "7 o'clock", "19 h", "19 h 30", "7 heures 30"
        if meridian == nil, at + 1 < n.count {
            let next = n[at + 1]
            if next == "am" || next == "pm" {
                meridian = next == "pm"; length += 1
            } else if next == "o'clock", bare {
                length += 1; oclock = true
            } else if bare, ["h", "heure", "heures"].contains(next) {
                length += 1; hasH = true
                if at + 2 < n.count, n[at + 2].count <= 2, let m = Int(n[at + 2]), (0..<60).contains(m) { minute = m; length += 1 }
            }
        }
        guard (0...23).contains(hour), (0..<60).contains(minute) else { return nil }
        // "pour" also means "for" ("une table pour 4", "au four pour 2h"): it marks only an h-form of 12-23, or 5-11 with minutes.
        if pour { guard hasH, hour >= 12 || (hour >= 5 && minute != 0) else { return nil } }
        let placed = boundary(n, start: index, end: index + length)
        if let isPM = meridian {
            guard (1...12).contains(hour), marked || adjacent || placed else { return nil }
            return (Clock(hour: hour % 12 + (isPM ? 12 : 0), minute: minute, fixed: true), length)
        }
        if hasH {
            // 24-hour, and "2h" or "2 heures" inside a title ("the 2h documentary") is a length, not a time.
            guard marked || adjacent else { return nil }
            return (Clock(hour: hour, minute: minute, fixed: true, hForm: true), length)
        }
        if bare, !oclock {
            // A bare "at N" counts only where the sentence puts a time ("look at 3 options" does not).
            guard marked, adjacent || placed else { return nil }
        } else {
            guard marked || adjacent || placed else { return nil }
        }
        return (Clock(hour: hour, minute: minute, fixed: hour == 0 || hour >= 12, twelveHour: hour == 12), length)
    }

    // MARK: Dates the reader does not read

    private static let monthWords: Set<String> = [
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november",
        "december", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
        "janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre",
    ]

    private static let ordinalWords: Set<String> = [
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh",
        "twelfth", "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth",
        "twentieth", "thirtieth", "premier",
    ]

    /// "5", "5th", "1er": a number that can be the day of a month. `ordinalOnly` leaves a plain number out.
    private static func isDayNumber(_ word: String, ordinalOnly: Bool = false) -> Bool {
        if ordinalWords.contains(word) { return true }
        var digits = Substring(word)
        let suffixed = ["st", "nd", "rd", "th", "er"].contains { digits.hasSuffix($0) }
        if suffixed { digits = digits.dropLast(2) }
        guard suffixed || !ordinalOnly, let day = Int(digits) else { return false }
        return (1...31).contains(day)
    }

    /// A month date or "next week" that was not read. Taking the clock time alone would set it for today or tomorrow.
    /// "may" and "march" are ordinary words, so a month counts only beside a day number. A day the reader did read
    /// as today or tomorrow, or a duration, wins: the date then belongs to the task.
    private static func hasUnreadDate(_ n: [String], found: Found, french: Bool) -> Bool {
        if found.relative != nil { return false }
        if case .offset? = found.day { return false }
        for index in n.indices where !found.consumed.contains(index) {
            let word = n[index]
            let previous = index > 0 ? n[index - 1] : ""
            let next = index + 1 < n.count ? n[index + 1] : ""
            if monthWords.contains(word) || (word == "sept" && !french) {
                // "january 5", "5 january", "5th of january"
                var before = index - 1
                if before >= 0, n[before] == "of" { before -= 1 }
                if isDayNumber(next) || (before >= 0 && isDayNumber(n[before])) { return true }
            }
            if ["next", "coming"].contains(word), ["week", "month", "year", "weekend"].contains(next) { return true }
            if ["semaine", "mois", "annee"].contains(word), ["prochain", "prochaine"].contains(next) { return true }
            if ["weekend", "week-end"].contains(word), ["this", "the", "ce", "le"].contains(previous) { return true }
            if word == "end", next == "of" {
                let unit = index + 2 < n.count && n[index + 2] == "the" ? index + 3 : index + 2
                if unit < n.count, ["week", "month", "year"].contains(n[unit]) { return true }
            }
            if word == "fin", ["du", "de"].contains(next), index + 2 < n.count,
               ["mois", "semaine", "annee"].contains(n[index + 2]) { return true }
            // "on the 21st", "le 1er", "le 5 a 15h"
            if previous == "the", index > 1, n[index - 2] == "on", isDayNumber(word, ordinalOnly: true) { return true }
            if previous == "le", isDayNumber(word),
               next.isEmpty || found.consumed.contains(index + 1) || ["a", "vers", "pour", "de"].contains(next) { return true }
            // "on 1/5", "le 2027-01-05"
            if ["on", "le"].contains(previous),
               word.range(of: #"^(\d{1,2}/\d{1,2}(/\d{2,4})?|\d{4}-\d{2}-\d{2})$"#, options: .regularExpression) != nil {
                return true
            }
        }
        return false
    }

    // MARK: Turning the words into a date

    private static func resolve(_ found: Found, now: Date, calendar: Calendar) -> Date? {
        guard !found.invalid else { return nil }
        if let relative = found.relative {
            guard let base = calendar.date(byAdding: .day, value: relative.days, to: now) else { return nil }
            return base.addingTimeInterval(TimeInterval(relative.seconds))
        }
        let today = calendar.startOfDay(for: now)
        let explicitToday: Bool = { if case .offset(0)? = found.day { return true } else { return false } }()
        let sameDay = found.day == nil || explicitToday
        var minute = 0
        var dayShift = 0
        let hours: [Int]
        if let clock = found.clock {
            minute = clock.minute
            let partOfDay = found.part == .afternoon || found.part == .evening || found.part == .night
            let hFormByPart = clock.hForm && (1...12).contains(clock.hour) && partOfDay
            if clock.fixed && !hFormByPart && !(clock.twelveHour && (found.part == .night || found.part == .evening)) {
                hours = [clock.hour]
            } else if clock.twelveHour {
                // "tonight at 12" is midnight, the start of the next day.
                hours = [0]; dayShift = 1
            } else {
                switch found.part {
                case .morning?: hours = [clock.hour]
                case .afternoon?: hours = (1...7).contains(clock.hour) ? [clock.hour + 12] : []
                case .evening?: hours = (5...11).contains(clock.hour) ? [clock.hour + 12] : []
                case .night?: hours = (6...11).contains(clock.hour) ? [clock.hour + 12] : []
                // A bare hour on a later day is a guess unless it is a morning hour.
                case nil: hours = sameDay ? [clock.hour, clock.hour + 12] : (9...11).contains(clock.hour) ? [clock.hour] : []
                }
            }
        } else {
            switch found.part {
            case .morning?: hours = [9]
            case .afternoon?: hours = [15]
            case .evening?: hours = [19]
            case .night?: hours = [20]
            case nil: hours = [9]
            }
        }
        let offsets: [Int]
        switch found.day {
        case nil:
            // "à 7h" said at 10:00 is colloquially tonight, not tomorrow morning: a past morning h-form is not guessed.
            let morningHForm = found.clock.map { $0.hForm && (1...11).contains($0.hour) } ?? false
            offsets = morningHForm && found.part == nil ? [0] : [0, 1]
        case .offset(0)?: offsets = [0]   // an explicit today that is already past is not tomorrow
        case .offset(let days)?: offsets = [days]
        case .weekday(let weekday, let next)?:
            func index(of weekday: Int) -> Int { (weekday + 5) % 7 }   // Monday = 0
            let todayIndex = index(of: calendar.component(.weekday, from: today))
            if next, index(of: weekday) > todayIndex {
                offsets = []   // "next friday" said on a Wednesday: this week's or next week's, so no guess
            } else {
                let window = next ? 1...7 : 0...7
                offsets = window.filter { offset in
                    calendar.date(byAdding: .day, value: offset, to: today).map { calendar.component(.weekday, from: $0) == weekday } ?? false
                }
            }
        }
        for offset in offsets {
            guard let day = calendar.date(byAdding: .day, value: offset + dayShift, to: today) else { continue }
            for hour in hours {
                if let due = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day, matchingPolicy: .nextTime,
                                           repeatedTimePolicy: .first, direction: .forward), due > now { return due }
            }
        }
        return nil
    }

    // MARK: The words left over

    private static let leadingConnectors: Set<String> = ["to", "that", "about", "for", "of", "de", "pour", "que", "d'", "qu'"]
    private static let trailingWords: Set<String> = ["to", "de", "d'", "and", "et", "please", "stp", "svp", "pls"]
    private static let trailingPhrases: [[String]] = [["s'il", "te", "plait"], ["s'il", "vous", "plait"]]

    private static func clean(_ tokens: [Token]) -> String {
        var words = tokens
        var changed = true
        while changed, let first = words.first {
            changed = false
            if leadingConnectors.contains(first.norm) {
                words.removeFirst(); changed = true
            } else if first.norm.hasPrefix("d'") || first.norm.hasPrefix("qu'") {
                let cut = first.norm.hasPrefix("d'") ? 2 : 3
                if first.norm.count > cut {
                    words[0] = Token(raw: String(first.raw.dropFirst(cut)), norm: String(first.norm.dropFirst(cut)))
                } else {
                    words.removeFirst(); changed = true
                }
            }
        }
        changed = true
        while changed, let last = words.last {
            changed = false
            if trailingWords.contains(last.norm) {
                words.removeLast(); changed = true
                continue
            }
            for phrase in trailingPhrases where words.count >= phrase.count && words.suffix(phrase.count).map(\.norm) == phrase {
                words.removeLast(phrase.count); changed = true
                break
            }
        }
        return words.map(\.raw).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!? ").union(.whitespaces))
    }
}

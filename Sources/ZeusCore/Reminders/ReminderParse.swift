import Foundation

/// Reads a reminder request ("remind me to call Mom at 7", "rappelle-moi dans 20 minutes de vérifier le four") into a task
/// and an optional due date. Pure: the caller passes `now`, the locale and the time zone, so nothing here reads the clock.
/// English and French. Written fresh for Zeus from the plan's phrase list; no OpenUltron code is used.
///
/// Rules, in the order a person would check them:
/// - A clock time with no am/pm ("at 7") takes the next 7:00 or 19:00 still ahead today; on a later day it takes the working-hours
///   reading (1 to 6 is the afternoon, 7 to 11 the morning). "At 12" is noon, "at 12am" and "midnight" are 00:00.
/// - A time already past today rolls to its next occurrence. A weekday is the next one, today included while it is still ahead.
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
        let french = lead.french || norm.contains { frenchMarkers.contains($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale

        let found = scan(norm, french: french)
        let task = clean(rest.enumerated().filter { !found.consumed.contains($0.offset) }.map(\.element))
        let whole = clean(rest)
        guard let due = found.hasTime ? resolve(found, now: now, calendar: calendar) : nil else {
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
            for (words, seconds) in extras where tail + words.count <= n.count && Array(n[tail..<(tail + words.count)]) == words {
                span.seconds += seconds; span.length += words.count
                break
            }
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
    }

    private struct Found {
        var consumed = Set<Int>()
        var day: DayRef?
        var part: Part?
        var clock: Clock?
        var relative: (days: Int, seconds: Int)?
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
        // "today" on its own says nothing the sentence needs; leave it in the words.
        if let todayWord, found.clock == nil, found.part == nil, found.relative == nil {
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

    private static func clock(_ n: [String], _ index: Int, french: Bool, adjacent: Bool) -> (value: Clock, length: Int)? {
        var at = index
        var marked = false
        if ["at", "around", "vers"].contains(n[at]) || (french && n[at] == "a") {
            marked = true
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
        var hasH = false, hasColon = false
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
                length += 1; marked = true
            } else if bare, ["h", "heure", "heures"].contains(next) {
                length += 1; marked = true
                if at + 2 < n.count, n[at + 2].count <= 2, let m = Int(n[at + 2]), (0..<60).contains(m) { minute = m; length += 1 }
            }
        }
        guard (0...23).contains(hour), (0..<60).contains(minute) else { return nil }
        if let isPM = meridian {
            guard (1...12).contains(hour) else { return nil }
            return (Clock(hour: hour % 12 + (isPM ? 12 : 0), minute: minute, fixed: true), length)
        }
        // Without a marker a bare number is not a time; a colon time needs a day beside it or a 24-hour hour.
        if bare, !marked { return nil }
        if hasColon, !marked, !adjacent, hour < 13 { return nil }
        let fixed = hour == 0 || hour >= 12
        return (Clock(hour: hour, minute: minute, fixed: fixed), length)
    }

    // MARK: Turning the words into a date

    private static func resolve(_ found: Found, now: Date, calendar: Calendar) -> Date? {
        if let relative = found.relative {
            guard let base = calendar.date(byAdding: .day, value: relative.days, to: now) else { return nil }
            return base.addingTimeInterval(TimeInterval(relative.seconds))
        }
        let today = calendar.startOfDay(for: now)
        let sameDay: Bool = switch found.day {
        case nil, .offset(0)?: true
        default: false
        }
        var minute = 0
        let hours: [Int]
        if let clock = found.clock {
            minute = clock.minute
            if clock.fixed {
                hours = [clock.hour]
            } else {
                switch found.part {
                case .morning?: hours = [clock.hour]
                case .afternoon?, .evening?, .night?: hours = [clock.hour + 12]
                case nil: hours = sameDay ? [clock.hour, clock.hour + 12] : [clock.hour <= 6 ? clock.hour + 12 : clock.hour]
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
        case nil, .offset(0)?: offsets = [0, 1]
        case .offset(let days)?: offsets = [days]
        case .weekday(let weekday, let next)?:
            let window = next ? 1...7 : 0...7
            offsets = window.filter { offset in
                calendar.date(byAdding: .day, value: offset, to: today).map { calendar.component(.weekday, from: $0) == weekday } ?? false
            }
        }
        for offset in offsets {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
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

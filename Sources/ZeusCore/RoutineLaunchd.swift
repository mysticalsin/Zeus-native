import Foundation

/// Writes LaunchAgent plists for scheduled routines. Tests use `FakeLaunchctl`, never real launchctl.
public enum RoutineLaunchAgent {
    public static let labelPrefix = "app.zeus.mac.routine."

    public static func label(for routine: Routine) -> String { labelPrefix + routine.id.uuidString.lowercased() }

    public static func plist(routine: Routine, zeusBinary: String, uid: Int = Int(getuid())) -> [String: Any] {
        var interval: [String: Any] = [
            "Hour": routine.schedule.hour,
            "Minute": routine.schedule.minute,
        ]
        if routine.schedule.days == .weekdays {
            interval["Weekday"] = [2, 3, 4, 5, 6]
        }
        return [
            "Label": label(for: routine),
            "ProgramArguments": [zeusBinary, "routine-run", routine.id.uuidString],
            "StartCalendarInterval": interval,
            "StandardOutPath": "/tmp/zeus-routine-\(routine.id.uuidString).log",
            "StandardErrorPath": "/tmp/zeus-routine-\(routine.id.uuidString).err",
            "EnvironmentVariables": ["ZEUS_ROUTINE_UID": "\(uid)"],
        ]
    }
}

/// In-memory launchctl for unit tests and silent eval.
public final class FakeLaunchctl: @unchecked Sendable {
    public private(set) var agentsDirectory: URL
    public private(set) var bootstrapped: Set<String> = []
    public private(set) var fireLog: [(label: String, date: Date)] = []

    public init(agentsDirectory: URL) { self.agentsDirectory = agentsDirectory }

    public func bootstrap(label: String, plistURL: URL) throws {
        _ = plistURL
        bootstrapped.insert(label)
    }

    public func bootout(label: String) { bootstrapped.remove(label) }

    public func simulateFire(label: String, at date: Date) { fireLog.append((label, date)) }
}

/// Prevents the same calendar slot from running twice after an app relaunch.
public struct RoutineRelaunchGuard: Equatable, Sendable {
    public private(set) var lastFiredSlot: [UUID: Date] = [:]

    public init() {}

    public mutating func shouldRun(routine: Routine, scheduled: Date, calendar: Calendar = .current) -> Bool {
        guard let previous = lastFiredSlot[routine.id] else { return true }
        return calendar.compare(previous, to: scheduled, toGranularity: .minute) != .orderedSame
    }

    public mutating func markRan(routineID: UUID, scheduled: Date) {
        lastFiredSlot[routineID] = scheduled
    }
}

public enum RoutineVoiceParse {
    public struct Parsed: Equatable, Sendable {
        public var name: String
        public var prompt: String
        public var schedule: RoutineSchedule
    }

    /// "every weekday at 8, summarize my calendar". A routine needs a schedule form ("every day", "daily at",
    /// "every weekday") as whole words, and either a time or the schedule at the start. Anything else is a question.
    public static func parse(_ text: String) -> Parsed? {
        var utterance = Utterance(text)
        utterance.stripFiller()
        let words = utterance.words
        guard let first = words.first, !questionWords.contains(first) else { return nil }
        let time = clockTime(words)
        guard let phrase = schedulePhrase(words, time: time?.words),
              time != nil || phrase.words.lowerBound == 0 else { return nil }
        var used = Set(phrase.words)
        if let time { used.formUnion(time.words) }
        let prompt = leftover(utterance, used: used)
        guard !prompt.isEmpty else { return nil }
        let name = prompt.split(separator: " ").prefix(4).joined(separator: " ")
        let hour = time.map { hour24($0, part: phrase.part) } ?? phrase.part?.defaultHour ?? 8
        return Parsed(name: name.capitalized, prompt: prompt,
                      schedule: RoutineSchedule(days: phrase.days, hour: hour, minute: time?.minute ?? 0))
    }

    private static let questionWords: Set<String> = [
        "what", "why", "how", "who", "when", "where", "which", "is", "are", "does", "do", "did", "should", "explain",
    ]

    private enum Part: String {
        case morning, afternoon, evening, night

        var defaultHour: Int {
            switch self {
            case .morning: 8
            case .afternoon: 15
            case .evening: 18
            case .night: 20
            }
        }
    }

    private struct Phrase {
        var words: Range<Int>
        var days: RoutineSchedule.Days
        var part: Part?
    }

    private struct ClockTime {
        var words: Range<Int>
        var hour: Int
        var minute: Int
        /// nil when neither am nor pm was said.
        var pm: Bool?
        var part: Part?
    }

    private static func schedulePhrase(_ words: [String], time: Range<Int>?) -> Phrase? {
        for index in words.indices {
            let next = index + 1 < words.count ? words[index + 1] : ""
            if words[index] == "every" || words[index] == "each" {
                let range = index..<(index + 2)
                if next == "day" { return Phrase(words: range, days: .daily) }
                if next == "weekday" || next == "weekdays" { return Phrase(words: range, days: .weekdays) }
                if let part = Part(rawValue: next) { return Phrase(words: range, days: .daily, part: part) }
            }
            if words[index] == "on", next == "weekdays" { return Phrase(words: index..<(index + 2), days: .weekdays) }
            // "daily" and "weekdays" alone only count beside the time ("daily at 9", "at 5 pm daily").
            if let time, words[index] == "daily" || words[index] == "weekdays",
               time.lowerBound == index + 1 || time.upperBound == index {
                return Phrase(words: index..<(index + 1), days: words[index] == "daily" ? .daily : .weekdays)
            }
        }
        return nil
    }

    /// "at 5", "at 8:30", "at 5 pm", "at 5pm", "at noon", "at 6 in the evening".
    private static func clockTime(_ words: [String]) -> ClockTime? {
        for index in words.indices where words[index] == "at" && index + 1 < words.count {
            var value = words[index + 1]
            var end = index + 2
            if value == "noon" || value == "midnight" {
                return ClockTime(words: index..<end, hour: value == "noon" ? 12 : 0, minute: 0)
            }
            var pm: Bool?
            for (suffix, isPM) in [("a.m", false), ("p.m", true), ("am", false), ("pm", true)]
            where pm == nil && value.hasSuffix(suffix) {
                value = String(value.dropLast(suffix.count)); pm = isPM
            }
            let parts = value.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count <= 2, parts[0].count <= 2, let hour = Int(parts[0]), (0...23).contains(hour) else { continue }
            var minute = 0
            if parts.count == 2 {
                guard parts[1].count == 2, let said = Int(parts[1]), (0..<60).contains(said) else { continue }
                minute = said
            }
            if pm == nil, end < words.count, ["am", "a.m", "pm", "p.m"].contains(words[end]) {
                pm = words[end].hasPrefix("p"); end += 1
            }
            if end < words.count, words[end] == "o'clock" { end += 1 }
            var part: Part?
            if end + 2 < words.count, words[end] == "in", words[end + 1] == "the", let said = Part(rawValue: words[end + 2]) {
                part = said; end += 3
            }
            return ClockTime(words: index..<end, hour: hour, minute: minute, pm: pm, part: part)
        }
        return nil
    }

    private static func hour24(_ time: ClockTime, part: Part?) -> Int {
        if let pm = time.pm { return time.hour % 12 + (pm ? 12 : 0) }
        guard let said = time.part ?? part, said != .morning, (1..<12).contains(time.hour) else { return time.hour }
        return time.hour + 12
    }

    /// The words outside the schedule, as typed or heard, punctuation inside kept.
    private static func leftover(_ utterance: Utterance, used: Set<Int>) -> String {
        let joiners: Set<String> = ["to", "and", "then", "please"]
        var kept = utterance.words.indices.filter { !used.contains($0) }
        while let first = kept.first, joiners.contains(utterance.words[first]) { kept.removeFirst() }
        while let last = kept.last, joiners.contains(utterance.words[last]) { kept.removeLast() }
        var runs: [Range<Int>] = []
        for index in kept {
            if let run = runs.last, run.upperBound == index {
                runs[runs.count - 1] = run.lowerBound..<(index + 1)
            } else {
                runs.append(index..<(index + 1))
            }
        }
        return runs.map { utterance.source($0) }.joined(separator: " ")
    }
}

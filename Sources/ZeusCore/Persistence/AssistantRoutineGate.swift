import Foundation

/// Schedule control for a routine the person asked for. Creating or changing a schedule
/// does nothing unless they asked. A future slot is not a run now. A missed slot is
/// admitted once, matching `RoutineSchedule.missed` (the latest missed slot, not one per
/// missed day). The date itself comes from that existing schedule.
public enum AssistantRoutineGate {
    public static let missedPolicy = "The latest missed run is caught up once. Earlier missed days are skipped. An offline Mac does not catch up until it is online."

    public enum Status: String, Equatable, Sendable, Codable {
        case inactive, scheduled, running, paused, failed, stopped
    }

    public struct Record: Equatable, Sendable, Codable {
        public var id: UUID
        public var status: Status
        public var timeZoneID: String
        public var nextRun: Date?
        public var missedSlot: Date?
        public var ranSlotIDs: [String]
        public var frequencySummary: String

        public init(id: UUID, status: Status, timeZoneID: String, nextRun: Date? = nil, missedSlot: Date? = nil,
                    ranSlotIDs: [String] = [], frequencySummary: String) {
            self.id = id
            self.status = status
            self.timeZoneID = timeZoneID
            self.nextRun = nextRun
            self.missedSlot = missedSlot
            self.ranSlotIDs = ranSlotIDs
            self.frequencySummary = frequencySummary
        }
    }

    public enum Command: Equatable, Sendable {
        case schedule(nextRun: Date?, frequencySummary: String)
        case pause
        case resume
        case change(nextRun: Date?, frequencySummary: String)
        case stop
        case runNow
    }

    public enum Decision: Equatable, Sendable {
        case updated(Record)
        case refused(String)
    }

    public struct Summary: Equatable, Sendable {
        public var frequency: String
        public var timeZoneID: String
        public var nextRun: Date?
        public var status: Status
        public var missedPolicy: String

        public init(frequency: String, timeZoneID: String, nextRun: Date?, status: Status, missedPolicy: String) {
            self.frequency = frequency
            self.timeZoneID = timeZoneID
            self.nextRun = nextRun
            self.status = status
            self.missedPolicy = missedPolicy
        }
    }

    public static func summary(_ record: Record) -> Summary {
        Summary(frequency: record.frequencySummary, timeZoneID: record.timeZoneID, nextRun: record.nextRun,
                status: record.status, missedPolicy: missedPolicy)
    }

    /// Pause, resume, change, and stop apply only to the named routine.
    public static func apply(_ command: Command, intendedID: UUID, userAsked: Bool, to record: Record) -> Decision {
        guard intendedID == record.id else { return .refused("That is a different routine.") }
        return apply(command, userAsked: userAsked, to: record)
    }

    public static func apply(_ command: Command, userAsked: Bool, to record: Record) -> Decision {
        guard userAsked else { return .refused("A routine changes only when you ask.") }
        guard !record.timeZoneID.isEmpty else { return .refused("A routine needs a time zone.") }
        var record = record
        switch command {
        case .schedule(let nextRun, let frequency):
            guard record.status == .inactive || record.status == .stopped else {
                return .refused("This routine is already on the schedule.")
            }
            guard !frequency.isEmpty else { return .refused("A routine needs a frequency.") }
            record.status = .scheduled
            record.nextRun = nextRun
            record.frequencySummary = frequency
            record.missedSlot = nil
        case .pause:
            guard record.status == .scheduled else { return .refused("Only a scheduled routine can pause.") }
            record.status = .paused
        case .resume:
            guard record.status == .paused || record.status == .failed else {
                return .refused("Only a paused or failed routine can resume.")
            }
            record.status = .scheduled
        case .change(let nextRun, let frequency):
            guard record.status == .scheduled || record.status == .paused else {
                return .refused("Only a scheduled routine can change.")
            }
            guard !frequency.isEmpty else { return .refused("A routine needs a frequency.") }
            record.nextRun = nextRun
            record.frequencySummary = frequency
        case .stop:
            guard record.status != .inactive else { return .refused("This routine is already stopped.") }
            record.status = .stopped
            record.nextRun = nil
            record.missedSlot = nil
        case .runNow:
            guard record.status == .scheduled || record.status == .paused else {
                return .refused("There is no routine to run.")
            }
            record.status = .running
        }
        return .updated(record)
    }

    /// One catch-up when the Mac is online and `missedSlot` is set. A second call does not run again.
    public static func catchUp(_ record: inout Record, macOnline: Bool) -> String? {
        guard macOnline, record.status == .scheduled, let slot = record.missedSlot else { return nil }
        let runID = "\(record.id.uuidString.lowercased())-\(Int(slot.timeIntervalSince1970))"
        guard !record.ranSlotIDs.contains(runID) else { return nil }
        record.ranSlotIDs.append(runID)
        record.status = .running
        record.missedSlot = nil
        return runID
    }

    public static func save(_ record: Record, to url: URL) -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(record) else { return false }
        return GuidanceFile.write(data, to: url)
    }

    public static func load(from url: URL) -> Record? {
        guard let data = GuidanceFile.read(url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Record.self, from: data)
    }
}

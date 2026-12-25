import Foundation

/// Background job lifecycle for work Zeus already runs. This is not a digest and it
/// does not store screen contents. A job waiting on the person is not completed.
/// An irreversible effect is issued once per idempotency key, including after recovery.
public enum AssistantJobLedger {
    public struct ResultCard: Equatable, Sendable, Codable {
        public enum Kind: String, Equatable, Sendable, Codable {
            case confirmedChange, draft, finding, blocker, file
        }

        public var kind: Kind
        public var title: String
        public var detail: String
        public var destination: String?

        public init(kind: Kind, title: String, detail: String, destination: String? = nil) {
            self.kind = kind
            self.title = title
            self.detail = detail
            self.destination = destination
        }

        /// A draft or a blocker does not open as though the change were confirmed.
        public var resolvesLink: Bool {
            switch kind {
            case .confirmedChange, .file, .finding:
                return destination?.isEmpty == false
            case .draft, .blocker:
                return false
            }
        }

        /// The destination string itself, when the card is allowed to open it.
        public func openedDestination() -> String? {
            guard resolvesLink, let destination else { return nil }
            let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, Self.isLocalPath(trimmed) else { return nil }
            return trimmed
        }

        /// A result card opens a local path. A scheme, a scheme-relative URL, a UNC path,
        /// a control character, and those same forms after percent-decoding stay closed.
        /// An undecodable percent sequence stays closed too.
        private static func isLocalPath(_ value: String) -> Bool {
            var current = value
            for _ in 0..<8 {
                if Self.hasClosedForm(current) { return false }
                let lower = current.lowercased()
                if lower.contains("password") || lower.contains("otp") { return false }
                guard let decoded = current.removingPercentEncoding else { return false }
                guard decoded != current else { return true }
                current = decoded
            }
            return false
        }

        private static func hasClosedForm(_ value: String) -> Bool {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.contains(":") || trimmed.hasPrefix("//") || trimmed.contains("\\") { return true }
            if trimmed.split(separator: "/").contains("..") { return true }
            return value.unicodeScalars.contains { scalar in
                if scalar.value < 0x20 || scalar.value == 0x7F || (0x80...0x9F).contains(scalar.value) { return true }
                let cat = scalar.properties.generalCategory
                if cat == .lineSeparator || cat == .paragraphSeparator { return true }
                if cat == .format && scalar != "\u{200C}" && scalar != "\u{200D}" { return true }
                return false
            }
        }
    }

    public struct Suggestion: Equatable, Sendable {
        public var id: String
        public var title: String
        public var limitation: String?

        public init(id: String, title: String, limitation: String? = nil) {
            self.id = id
            self.title = title
            self.limitation = limitation
        }
    }

    public enum SuggestionSelection: Equatable, Sendable {
        case request(id: String, title: String)
        case blocked(String)
    }

    /// A suggestion does nothing until it is selected. A limitation is shown and does not run.
    public static func select(_ suggestion: Suggestion, chosen: Bool) -> SuggestionSelection? {
        guard chosen else { return nil }
        if let limitation = suggestion.limitation, !limitation.isEmpty {
            return .blocked(limitation)
        }
        guard !suggestion.id.isEmpty, !suggestion.title.isEmpty else { return .blocked("That suggestion is incomplete.") }
        return .request(id: suggestion.id, title: suggestion.title)
    }

    public enum Phase: String, Equatable, Sendable, Codable {
        case draft, queued, running, waitingForUser, completed, failed, canceled, interrupted
    }

    public struct Job: Equatable, Sendable, Codable {
        public var id: UUID
        public var goal: String
        public var scope: String
        public var phase: Phase
        public var progress: String
        public var waitingCondition: String?
        public var idempotencyKey: String
        public var dependencies: [String]
        public var irreversibleCommitted: Bool
        public var result: ResultCard?

        public init(id: UUID = UUID(), goal: String, scope: String, phase: Phase = .draft, progress: String = "",
                    waitingCondition: String? = nil, idempotencyKey: String, dependencies: [String] = [],
                    irreversibleCommitted: Bool = false, result: ResultCard? = nil) {
            self.id = id
            self.goal = goal
            self.scope = scope
            self.phase = phase
            self.progress = progress
            self.waitingCondition = waitingCondition
            self.idempotencyKey = idempotencyKey
            self.dependencies = dependencies
            self.irreversibleCommitted = irreversibleCommitted
            self.result = result
        }
    }

    public struct Snapshot: Equatable, Sendable, Codable {
        public var generation: Int
        public var jobs: [Job]

        public init(generation: Int, jobs: [Job]) {
            self.generation = generation
            self.jobs = jobs
        }
    }

    public enum FileFailure: Equatable, Error, Sendable {
        case unreadable, conflict(expected: Int, found: Int), failedToWrite
    }

    public enum Event: Equatable, Sendable {
        case queue
        case start
        case wait(String)
        case resume
        case complete(ResultCard)
        case fail(String)
        case cancel
        case interrupt
        case commitIrreversible
        case recover
    }

    public enum Effect: Equatable, Sendable {
        case run
        case waitForUser(String)
        case sideEffect(String)
        case doNotRepeat(String)
        case show(ResultCard)
        case blocked(String)
    }

    public static func reduce(_ job: Job, _ event: Event) -> (job: Job, effects: [Effect]) {
        var job = job
        let effects = apply(&job, event)
        return (job, effects)
    }

    private static func apply(_ job: inout Job, _ event: Event) -> [Effect] {
        switch event {
        case .queue:
            guard job.phase == .draft else { return [.blocked("Only a draft can be queued.")] }
            job.phase = .queued
            return []
        case .start:
            guard job.phase == .queued else { return [.blocked("Only a queued job can start.")] }
            job.phase = .running
            return [.run]
        case .wait(let condition):
            guard job.phase == .running else { return [.blocked("Only a running job can wait.")] }
            let condition = condition.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !condition.isEmpty else { return [.blocked("Say what the job is waiting for.")] }
            job.phase = .waitingForUser
            job.waitingCondition = condition
            return [.waitForUser(condition)]
        case .resume:
            guard job.phase == .waitingForUser || job.phase == .interrupted else {
                return [.blocked("This job is not waiting to resume.")]
            }
            job.phase = .running
            job.waitingCondition = nil
            return [.run]
        case .complete(let card):
            guard job.phase == .running else { return [.blocked("A job that is still waiting is not completed.")] }
            job.phase = .completed
            job.result = card
            job.progress = card.title
            return [.show(card)]
        case .fail(let reason):
            guard !terminal(job.phase) else { return [.blocked("This job already ended.")] }
            job.phase = .failed
            job.progress = reason
            return []
        case .cancel:
            guard !terminal(job.phase) else { return [.blocked("This job already ended.")] }
            job.phase = .canceled
            return []
        case .interrupt:
            guard job.phase == .running || job.phase == .queued else { return [.blocked("This job is not running.")] }
            job.phase = .interrupted
            return []
        case .commitIrreversible:
            guard job.phase == .running else { return [.blocked("An irreversible step runs only while the job is running.")] }
            guard !job.idempotencyKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return [.blocked("An irreversible step requires a non-empty idempotency key.")]
            }
            if job.irreversibleCommitted { return [.doNotRepeat(job.idempotencyKey)] }
            job.irreversibleCommitted = true
            return [.sideEffect(job.idempotencyKey)]
        case .recover:
            switch job.phase {
            case .running, .queued:
                job.phase = .interrupted
                return job.irreversibleCommitted ? [.doNotRepeat(job.idempotencyKey)] : []
            case .waitingForUser, .interrupted, .completed, .failed, .canceled, .draft:
                return job.irreversibleCommitted ? [.doNotRepeat(job.idempotencyKey)] : []
            }
        }
    }

    public static func save(_ jobs: [Job], to url: URL, expecting expected: Int) -> Result<Snapshot, FileFailure> {
        guard expected >= 0, expected < Int.max else { return .failure(.failedToWrite) }
        let found: Int
        if FileManager.default.fileExists(atPath: url.path) {
            switch load(from: url) {
            case .success(let snapshot): found = snapshot.generation
            case .failure(let failure): return .failure(failure)
            }
        } else {
            found = 0
        }
        guard found == expected else { return .failure(.conflict(expected: expected, found: found)) }
        let snapshot = Snapshot(generation: expected + 1, jobs: jobs)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return .failure(.failedToWrite) }
        guard GuidanceFile.write(data, to: url) else { return .failure(.failedToWrite) }
        return .success(snapshot)
    }

    public static func load(from url: URL) -> Result<Snapshot, FileFailure> {
        guard let data = GuidanceFile.read(url) else { return .failure(.unreadable) }
        guard let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              snapshot.generation >= 0 else { return .failure(.unreadable) }
        return .success(snapshot)
    }

    private static func terminal(_ phase: Phase) -> Bool {
        switch phase {
        case .completed, .failed, .canceled: true
        case .draft, .queued, .running, .waitingForUser, .interrupted: false
        }
    }
}

import Foundation

/// Words and controls for memory settings, a background job, a routine row, and its result card.
///
/// Labels do not change when motion is reduced. A waiting job is not offered a Done button.
/// A password or one-time code is not copied and is not saved. Nothing here runs a job or a routine.
public enum MemoryJobRoutinePolish {
    /// Shared hit height for Run now, Resume, Delete, and the result-card actions.
    public static let actionHeight: Double = 28
    public static let primaryRole = "primary"
    public static let quietRole = "quiet"
    public static let dangerRole = "danger"

    public struct RoutineChrome: Equatable, Sendable {
        public var title: String
        public var status: String
        public var note: String
        public var runTitle: String
        public var runEnabled: Bool
        public var runRole: String
        public var deleteTitle: String
        public var deleteRole: String
        public var voiceOver: String
        /// A routine row never grows a Done button. Running stays Running.
        public var showsDone: Bool
    }

    public struct HistoryChrome: Equatable, Sendable {
        public var title: String
        public var status: String
        public var note: String
        public var voiceOver: String
    }

    public struct CardChrome: Equatable, Sendable {
        public var status: String
        public var canCopy: Bool
        public var copyTitle: String
        public var canSave: Bool
        public var saveTitle: String
        public var withheld: String?
        public var voiceOver: String
    }

    public struct JobChrome: Equatable, Sendable {
        public var status: String
        public var detail: String
        public var primaryTitle: String?
        public var primaryRole: String
        public var cancelTitle: String?
        public var cancelRole: String
        public var showsDone: Bool
        public var voiceOver: String
    }

    public struct VaultChrome: Equatable, Sendable {
        public var accessEnabled: Bool
        public var accessNote: String
        public var inboxValue: String
        public var inboxNote: String
        public var disconnectShown: Bool
    }

    public static func routine(name: String, schedule: String, enabled: Bool, running: Bool, prompt: String,
                               reducedMotion: Bool = false) -> RoutineChrome {
        _ = reducedMotion
        let title = displayName(name, fallback: "Untitled routine")
        let status = enabled ? "On" : "Off"
        let promptBlank = prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let runTitle = running ? "Running…" : "Run now"
        let runEnabled = !running && !promptBlank
        var note = "\(status) · \(schedule)"
        if running {
            note += " · Running"
        } else if promptBlank {
            note += " · Add a prompt before this can run."
        }
        let voice: String
        if running {
            voice = "\(title), \(status), \(schedule). Running. This is not finished."
        } else if runEnabled {
            voice = "\(title), \(status), \(schedule). Run now is ready."
        } else {
            voice = "\(title), \(status), \(schedule). Run now is not ready."
        }
        return RoutineChrome(title: title, status: status, note: note, runTitle: runTitle, runEnabled: runEnabled,
                             runRole: primaryRole, deleteTitle: "Delete", deleteRole: dangerRole,
                             voiceOver: voice, showsDone: false)
    }

    public static func history(name: String, failed: Bool, when: String, engine: String?,
                               reducedMotion: Bool = false) -> HistoryChrome {
        _ = reducedMotion
        let title = displayName(name, fallback: "Untitled routine")
        let status = failed ? "Failed" : "Finished"
        var note = status
        if let engine {
            let trimmed = engine.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { note += " · \(trimmed)" }
        }
        let clock = when.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clock.isEmpty { note += " · \(clock)" }
        return HistoryChrome(title: title, status: status, note: note,
                             voiceOver: "\(title), \(status).")
    }

    public static func card(failed: Bool, output: String, reducedMotion: Bool = false) -> CardChrome {
        _ = reducedMotion
        let status = failed ? "Couldn't finish" : "Finished"
        let secret = withholdsCopy(output)
        let empty = output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let canCopy = !secret && !empty
        let withheld = secret ? "A password or code is not copied." : nil
        let voice = withheld.map { "\(status). \($0)" } ?? status
        return CardChrome(status: status, canCopy: canCopy, copyTitle: "Copy", canSave: canCopy,
                          saveTitle: "Save to Brain…", withheld: withheld, voiceOver: voice)
    }

    /// Resume is the primary while the person is needed. Done is never a button, including after the job ends.
    public static func job(phase: AssistantJobLedger.Phase, goal: String, waiting: String?, irreversibleCommitted: Bool,
                           reducedMotion: Bool = false) -> JobChrome {
        _ = reducedMotion
        let title = displayName(goal, fallback: "Untitled job")
        let condition = waiting?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let status: String
        var detail = title
        var primary: String?
        var cancel: String?
        switch phase {
        case .draft:
            status = "Draft"
        case .queued:
            status = "Queued"
            cancel = "Cancel"
        case .running:
            status = "Running"
            cancel = "Cancel"
        case .waitingForUser:
            status = "Waiting for you"
            if !condition.isEmpty { detail = "\(title). \(condition)" }
            primary = "Resume"
            cancel = "Cancel"
        case .interrupted:
            status = "Interrupted"
            if irreversibleCommitted { detail = "\(title). That step will not run again." }
            primary = "Resume"
            cancel = "Cancel"
        case .completed:
            status = "Done"
        case .failed:
            status = "Failed"
        case .canceled:
            status = "Canceled"
        }
        var voice = "\(status). \(detail)."
        if let primary { voice += " \(primary)." }
        voice += " No Done button."
        return JobChrome(status: status, detail: detail, primaryTitle: primary, primaryRole: primaryRole,
                         cancelTitle: cancel, cancelRole: quietRole, showsDone: false, voiceOver: voice)
    }

    public static func vault(connected: Bool, inboxFolder: String?, reducedMotion: Bool = false) -> VaultChrome {
        _ = reducedMotion
        if !connected {
            return VaultChrome(accessEnabled: false,
                               accessNote: "Connect a vault before choosing access.",
                               inboxValue: "Not connected",
                               inboxNote: "New notes would land in ZEUS/Inbox.",
                               disconnectShown: false)
        }
        let folder = inboxFolder?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let inbox = folder.isEmpty ? "ZEUS/Inbox" : folder
        return VaultChrome(accessEnabled: true,
                           accessNote: "Writes only go to the ZEUS inbox or the chosen to-do note. Existing notes are never rewritten.",
                           inboxValue: inbox,
                           inboxNote: "New notes land here.",
                           disconnectShown: true)
    }

    private static func displayName(_ name: String, fallback: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

    /// The same refusal as a stored preference, plus a one-time code. The text itself is not returned.
    private static func withholdsCopy(_ output: String) -> Bool {
        if UserMemoryStore.isSensitive(output) { return true }
        let lower = output.lowercased()
        if lower.range(of: #"\botp\b"#, options: .regularExpression) != nil { return true }
        if lower.contains("one-time code") || lower.contains("one time code") { return true }
        return false
    }
}

import Foundation

/// One settlement for a notification that is open on the notch capsule, the Alerts page, or both.
///
/// Accept and dismiss both remove that id from both lists. Accept also opens the source.
/// Dismiss does not. A later action on a settled id changes nothing, so it cannot reopen the source
/// or put the notification back. An id that is on neither list is left alone. Snooze is not a settlement.
public enum NotificationDecision {
    public enum Kind: Equatable, Sendable {
        case accept
        case dismiss
    }

    public struct Surfaces: Equatable, Sendable {
        public var notch: Set<String>
        public var page: Set<String>

        public init(notch: Set<String> = [], page: Set<String> = []) {
            self.notch = notch
            self.page = page
        }
    }

    public struct Effect: Equatable, Sendable {
        public var kind: Kind
        public var id: String
        /// Accept opens the source app. Dismiss never does.
        public var openSource: Bool
        public var notch: Set<String>
        public var page: Set<String>

        public init(kind: Kind, id: String, openSource: Bool, notch: Set<String>, page: Set<String>) {
            self.kind = kind
            self.id = id
            self.openSource = openSource
            self.notch = notch
            self.page = page
        }
    }

    /// Applies `kind` to `id` when that id is still open on at least one surface.
    /// The returned surfaces omit that id. A blank id, an absent id, or an id that already
    /// settled returns the same ledger and no effect.
    public static func apply(
        _ kind: Kind,
        id: String,
        settled: [String: Kind],
        surfaces: Surfaces
    ) -> (settled: [String: Kind], effect: Effect?) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, settled[trimmed] == nil else { return (settled, nil) }
        guard surfaces.notch.contains(trimmed) || surfaces.page.contains(trimmed) else { return (settled, nil) }
        var next = settled
        next[trimmed] = kind
        var notch = surfaces.notch
        var page = surfaces.page
        notch.remove(trimmed)
        page.remove(trimmed)
        let effect = Effect(
            kind: kind,
            id: trimmed,
            openSource: kind == .accept,
            notch: notch,
            page: page
        )
        return (next, effect)
    }
}

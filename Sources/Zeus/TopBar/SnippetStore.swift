import AppKit
import Foundation
import Observation
import ZeusCore

/// Persists `SnippetDesk` triggers in `ZeusPaths.supportDirectory/snippets.json` and expands
/// `{{clipboard}}`, `{{date}}`, and `{{time}}` placeholders on demand for Command Bar and Clipboard UI.
@MainActor
@Observable
final class SnippetStore {
    static let shared = SnippetStore()

    private(set) var state: SnippetDesk.State = .closed

    private struct StoredEntry: Codable {
        var trigger: String
        var body: String
        var pinned: Bool
    }

    @ObservationIgnored private var loaded = false

    private init() {
        loadIfNeeded()
    }

    private static var storeURL: URL {
        ZeusPaths.supportDirectory.appendingPathComponent("snippets.json")
    }

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        guard let data = try? Data(contentsOf: Self.storeURL),
              let decoded = try? JSONDecoder().decode([StoredEntry].self, from: data) else { return }
        var next = SnippetDesk.State.closed
        for entry in decoded {
            next = SnippetDesk.reduce(next, .save(trigger: entry.trigger, body: entry.body))
            if entry.pinned {
                next = SnippetDesk.reduce(next, .pin(trigger: entry.trigger))
            }
        }
        state = next
    }

    var snippets: [SnippetDesk.Snippet] {
        state.snippets
    }

    @discardableResult
    func save(trigger: String, body: String) -> String {
        loadIfNeeded()
        let before = state
        let after = SnippetDesk.reduce(before, .save(trigger: trigger, body: body))
        state = after
        if after != before {
            persist()
            KeyboardUtilityController.shared.refreshSnippetTriggers()
        }
        return SnippetDesk.saveReadout(trigger: trigger, body: body)
    }

    /// Saves multiple imported snippets in one disk write and one trigger-table refresh.
    func saveBatch(_ entries: [(trigger: String, body: String)]) {
        guard !entries.isEmpty else { return }
        loadIfNeeded()
        let before = state
        var next = before
        for entry in entries {
            next = SnippetDesk.reduce(next, .save(trigger: entry.trigger, body: entry.body))
        }
        state = next
        if next != before {
            persist()
            KeyboardUtilityController.shared.refreshSnippetTriggers()
        }
    }

    func remove(trigger: String) {
        loadIfNeeded()
        let before = state
        let after = SnippetDesk.reduce(before, .remove(trigger: trigger))
        state = after
        if after != before {
            persist()
            KeyboardUtilityController.shared.refreshSnippetTriggers()
        }
    }

    func togglePin(trigger: String) {
        loadIfNeeded()
        let before = state
        let isPinned = before.snippets.first(where: { $0.trigger == trigger })?.pinned ?? false
        let after = SnippetDesk.reduce(before, isPinned ? .unpin(trigger: trigger) : .pin(trigger: trigger))
        state = after
        if after != before { persist() }
    }

    func expand(trigger: String) -> String? {
        loadIfNeeded()
        let now = Date()
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .none
        let timeFormatter = DateFormatter()
        timeFormatter.dateStyle = .none
        timeFormatter.timeStyle = .short
        let context = SnippetDesk.Context(
            clipboard: NSPasteboard.general.string(forType: .string) ?? "",
            dateText: dateFormatter.string(from: now),
            timeText: timeFormatter.string(from: now)
        )
        return SnippetDesk.expand(trigger, in: state, context: context)
    }

    private func persist() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        let entries = state.snippets.map { StoredEntry(trigger: $0.trigger, body: $0.body, pinned: $0.pinned) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(entries) else { return }
        let url = Self.storeURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

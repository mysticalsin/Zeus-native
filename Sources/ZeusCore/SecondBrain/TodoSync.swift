import Foundation

/// The to-do list on disk plus its optional two-way link to a Markdown note.
/// ZEUS keeps its own copy (todos.json) and, when the connection is read-write, mirrors it into
/// the chosen note. Edits made in the note (Obsidian, Logseq, any editor) are picked up on `pull`.
/// It never writes anywhere `BrainConnection.mayWrite` refuses.
public struct TodoSync: Sendable {
    public var list: TodoList
    public var connection: BrainConnection?
    public let storeFile: URL
    public private(set) var lastSync: Date?
    /// Set when todos.json could not be read at launch: where the unreadable file went, or why it stayed.
    public private(set) var loadNotice: String?
    /// The last time ZEUS's own copy could not be written; cleared by the next good save.
    public private(set) var saveError: String?
    /// Why the connected note could not be read or ZEUS's copy could not be saved during `pull`; cleared by the next good pass.
    public private(set) var syncError: String?
    /// True after a `pull` changed the list but the save failed: the next `pull` (or `noteMayHaveChanged`) retries it.
    public private(set) var pendingSave = false
    /// What the list and the note both held when they were last in step, in the note's order.
    private var synced: Snapshot?
    private var noteStamp: Date?
    private var noteURLCache: String?
    /// True when an unreadable file could not be moved aside: saving would overwrite it, so nothing is saved.
    private var storeLocked = false

    public init(storeFile: URL, connection: BrainConnection? = nil) {
        self.storeFile = storeFile
        self.connection = connection
        let loaded = Self.loadStore(at: storeFile)
        list = loaded.list
        loadNotice = loaded.notice
        synced = loaded.synced
        storeLocked = loaded.locked
    }

    struct Snapshot: Codable, Equatable, Sendable {
        var note: String
        /// In the note's order.
        var items: [TodoItem]
        /// The order of ZEUS's list then, to tell a move made in ZEUS from the two orders simply differing.
        var order: [UUID]
    }

    /// todos.json: the list, plus the last synced snapshot. Older files have no snapshot.
    private struct Stored: Codable {
        var items: [TodoItem]
        var synced: Snapshot?
    }

    /// Reads the saved list. A missing file is a fresh start; a file that exists but does not decode
    /// is moved aside (never overwritten) so the next save cannot destroy what is still on disk.
    static func loadStore(at file: URL, now: Date = Date()) -> (list: TodoList, synced: Snapshot?, notice: String?, locked: Bool) {
        let manager = FileManager.default
        guard manager.fileExists(atPath: file.path) else { return (TodoList(), nil, nil, false) }
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Stored.self, from: data) {
            return (TodoList(items: saved.items), saved.synced, nil, false)
        }
        let stamp = Int(now.timeIntervalSince1970)
        let suffix = UUID().uuidString.prefix(4).lowercased()
        let aside = file.deletingLastPathComponent()
            .appendingPathComponent("\(file.deletingPathExtension().lastPathComponent).corrupt-\(stamp)-\(suffix).\(file.pathExtension)")
        do {
            try manager.moveItem(at: file, to: aside)
            return (TodoList(), nil, "Your to-do file could not be read. It was kept as \(aside.lastPathComponent) next to it, and a new list was started.", false)
        } catch {
            return (TodoList(), nil, "Your to-do file could not be read and could not be moved aside, so Zeus will not save to-dos until it is fixed or removed.", true)
        }
    }

    /// Connects (or disconnects) the note. The next pass is a first sync: it merges, and deletes nothing.
    public mutating func connect(_ connection: BrainConnection?) {
        self.connection = connection
        synced = nil
        noteURLCache = nil
        noteStamp = nil
    }

    /// The note this list mirrors today, if any. Nil for read-only or unconnected brains.
    public func noteURL(on date: Date = Date()) -> URL? {
        guard let connection, connection.access == .readWrite, let url = connection.todoURL(on: date),
              connection.mayWrite(url, on: date) else { return nil }
        return url
    }

    /// A cheap, non-mutating check: whether `pull` would read the note. Lets a timer skip the
    /// mutating call (which would notify observers) on every tick where nothing changed.
    public func noteMayHaveChanged(now: Date = Date()) -> Bool {
        if pendingSave { return true }
        guard let url = noteURL(on: now) else { return false }
        if noteURLCache != url.path { return true }
        guard let stamp = Self.modified(url) else { return false }
        return stamp != noteStamp
    }

    /// Reads the note if it changed since we last saw it and merges it. True if the list changed.
    @discardableResult
    public mutating func pull(now: Date = Date()) -> Bool {
        if pendingSave {
            pendingSave = (try? saveStore()) == nil
        }
        guard let url = noteURL(on: now) else { return false }
        if noteURLCache != url.path { noteURLCache = url.path; noteStamp = nil }
        guard let stamp = Self.modified(url), stamp != noteStamp else { return false }
        let before = list
        let snapshot = synced
        do {
            try reconcile(url, pushing: false)
        } catch {
            // The stamp stays unseen so the next tick retries.
            syncError = "The note \(url.lastPathComponent) could not be synced: \(error.localizedDescription)"
            return list != before
        }
        syncError = nil
        lastSync = now
        if list != before || synced != snapshot {
            do { try saveStore() } catch { pendingSave = true }
        }
        return list != before
    }

    /// Saves ZEUS's copy and, when allowed, merges it with the note (only task lines change).
    /// A note that exists but cannot be read is never treated as empty: this throws and leaves it alone.
    public mutating func commit(now: Date = Date()) throws {
        try saveStore()
        pendingSave = false
        guard let url = noteURL(on: now) else { return }
        do {
            try reconcile(url, pushing: true)
        } catch {
            syncError = "The note \(url.lastPathComponent) could not be synced, so Zeus left it unchanged: \(error.localizedDescription)"
            throw error
        }
        syncError = nil
        noteURLCache = url.path
        lastSync = now
        try saveStore()
    }

    /// The note's text, nil when there is no note. A cloud placeholder or an unreadable file throws.
    private static func read(_ url: URL) throws -> String? {
        let manager = FileManager.default
        if manager.fileExists(atPath: url.path) { return try String(contentsOf: url, encoding: .utf8) }
        let placeholder = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        if manager.fileExists(atPath: placeholder.path) { throw CocoaError(.fileReadUnknown) }
        return nil
    }

    /// One three-way pass. `pushing` means the person changed something in ZEUS.
    private mutating func reconcile(_ url: URL, pushing: Bool) throws {
        // The note is read again right before writing; if it moved on meanwhile, the pass starts over.
        for _ in 0..<3 {
            let text = try Self.read(url)
            // A daily note moves on every day. That is not a new connection.
            let previous = synced.flatMap { $0.note != url.path && connection?.todo == .dailyNote ? $0 : nil }
            let first = previous == nil && synced?.note != url.path
            let blank = text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
            let before = synced?.order ?? []
            let current = list.items.map(\.id)
            let movedInZeus = current.filter(Set(before).contains) != before.filter(Set(current).contains)
            let merged: [TodoItem]
            let noteIDs: [UUID?]
            if let previous, !blank || pushing {
                let result = TodoNoteMerge.rollOver(ours: list.items, base: previous.items,
                                                    note: TodoMarkdown.items(in: text ?? ""))
                merged = result.items
                noteIDs = result.noteIDs
            } else if blank {
                // Nothing to learn from a missing or empty note, and never a reason to delete.
                guard pushing || first else { noteStamp = Self.modified(url); return }
                merged = list.items
                noteIDs = []
            } else {
                let result = TodoNoteMerge.merge(ours: list.items, base: first ? nil : synced?.items,
                                                 note: TodoMarkdown.items(in: text ?? ""))
                merged = result.items
                noteIDs = result.noteIDs
            }
            let output = TodoMarkdown.rewrite(merged, noteIDs: noteIDs, reorder: !first && previous == nil && movedInZeus, in: text ?? "")
            var written = false
            if output.text != (text ?? ""), !(text == nil && merged.isEmpty) {
                guard try Self.read(url) == text else { continue }
                list.items = merged
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try output.text.write(to: url, atomically: true, encoding: .utf8)
                written = true
            }
            list.items = merged
            let byID = Dictionary(merged.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            synced = Snapshot(note: url.path, items: output.order.compactMap { byID[$0] }, order: merged.map(\.id))
            if written || text != nil { noteStamp = Self.modified(url) }
            return
        }
        throw CocoaError(.fileWriteUnknown)
    }

    /// Writes ZEUS's copy atomically. Throws (and records `saveError`) instead of failing silently.
    private mutating func saveStore() throws {
        if storeLocked {
            saveError = "Zeus will not save to-dos until the unreadable to-do file is fixed or removed."
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            let data = try JSONEncoder().encode(Stored(items: list.items, synced: synced))
            try FileManager.default.createDirectory(at: storeFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: storeFile, options: .atomic)
            saveError = nil
        } catch {
            saveError = "Your to-dos could not be saved: \(error.localizedDescription)"
            throw error
        }
    }

    static func modified(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}

/// Repairs a saved tab row that an earlier launch left behind: it saved every one-time migration flag
/// without saving the upgraded row, so no migration condition is true any more. Versioned (the app stores
/// `version` once it has run) and idempotent. Kept here so ZeusCore tests can reach it.
public enum TopBarLayoutRepair {
    public static let version = 2
    /// The tabs the one-time row upgrades switch on.
    public static let upgradeTabs: [TopBarTab] = [.music, .tiling, .agents, .teleprompter, .insomnia, .polyglot, .recordly, .scribe]

    /// Adds each upgrade tab the row lacks and the person never had the chance to turn off (it is not in
    /// the `known` list saved with the row), then puts the default row in front. Tabs they removed
    /// while the build knew them stay off.
    public static func repaired(_ layout: TopBarLayout, savedKnown: String?) -> TopBarLayout {
        let knownRaw = savedKnown?.data(using: .utf8).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
        let known = Set(knownRaw)
        let missing = upgradeTabs.filter { !layout.contains($0) && !known.contains($0.rawValue) }
        guard !missing.isEmpty else { return layout }
        return TopBarLayout(tabs: layout.tabs + missing).defaultRowOrdered()
    }
}

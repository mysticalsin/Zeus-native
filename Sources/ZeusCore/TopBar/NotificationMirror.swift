import Foundation
import SQLite3

/// Recent notifications from other apps, read from macOS's local Notification Center store
/// (`~/Library/Group Containers/group.com.apple.usernoted/db2/db`). Read-only (the database is
/// opened with SQLITE_OPEN_READONLY), needs Full Disk Access, never leaves the Mac.
public struct MirroredNotification: Equatable, Sendable, Identifiable {
    public var id: Int64
    public var app: String
    public var title: String
    public var subtitle: String?
    public var body: String
    public var date: Date

    public init(id: Int64, app: String, title: String, subtitle: String?, body: String, date: Date) {
        self.id = id; self.app = app; self.title = title; self.subtitle = subtitle; self.body = body; self.date = date
    }
}

public enum NotificationMirror {
    public static var databaseURL: URL {
        let sequoia = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db")
        // Prefer a real open(2) over isReadableFile / access(2): TCC can lie about readability
        // while still blocking the open that SQLite needs.
        if canOpenReadOnly(sequoia.path) { return sequoia }
        if let legacy = legacyDatabaseURL(), canOpenReadOnly(legacy.path) {
            return legacy
        }
        return sequoia
    }

    /// Full Disk Access as a real read: the notification store when present, otherwise Safari
    /// Bookmarks (a TCC-protected file). Never uses `access(2)` / `isReadableFile`.
    public static func hasFullDiskAccess() -> Bool {
        if canOpenReadOnly(databaseURL.path) { return true }
        let bookmarks = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Safari/Bookmarks.plist")
        return canOpenReadOnly(bookmarks.path)
    }

    /// macOS 14 and earlier store Notification Center's `db2/db` under `DARWIN_USER_DIR`.
    public static func legacyDatabaseURL() -> URL? {
        #if os(macOS)
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let written = confstr(_CS_DARWIN_USER_DIR, &buffer, buffer.count)
        guard written > 0, written <= buffer.count else { return nil }
        let base = String(cString: buffer)
        guard !base.isEmpty else { return nil }
        return URL(fileURLWithPath: base, isDirectory: true)
            .appendingPathComponent("com.apple.notificationcenter/db2/db")
        #else
        return nil
        #endif
    }

    public enum Failure: Error, Equatable { case noAccess, unreadable }

    /// The newest modification time of the store and its write-ahead log: unchanged means nothing new
    /// was delivered, so a poller can skip opening the database (a `stat` instead of an `open` + query).
    /// nil when the store cannot be statted (no access, or Notification Center never ran).
    public static func changeStamp(url: URL = databaseURL) -> Date? {
        let manager = FileManager.default
        let dates = [url.path, url.path + "-wal"].compactMap { path in
            (try? manager.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        }
        return dates.max()
    }

    /// Newest first. `muted` holds bundle ids to hide.
    public static func recent(limit: Int = 30, muted: Set<String> = [], url: URL = databaseURL) -> Result<[MirroredNotification], Failure> {
        let direct = queryDatabase(at: url, limit: limit, muted: muted, immutable: false)
        if case .success = direct { return direct }
        let fda = hasFullDiskAccess()
        let storePresent = FileManager.default.fileExists(atPath: url.path)
        // FDA granted but the store file is gone (or not created yet on this Mac): empty history,
        // not a Full Disk Access wall. Without FDA, a missing path usually means TCC hid the file.
        if !storePresent {
            return fda ? .success([]) : .failure(.noAccess)
        }
        // WAL-mode stores in protected Group Containers can return SQLITE_CANTOPEN when SQLite tries
        // to create or mmap `-shm` in read-only mode even though Full Disk Access allows reading the files.
        guard canOpenReadOnly(url.path) else {
            return fda ? .failure(.unreadable) : .failure(.noAccess)
        }
        if let snap = queryCopiedSnapshot(from: url, limit: limit, muted: muted), case .success = snap {
            return snap
        }
        let immutable = queryDatabase(at: url, limit: limit, muted: muted, immutable: true)
        if case .success = immutable { return immutable }
        // File is openable under FDA but SQLite still failed: not a permissions prompt.
        if fda, case .failure(.noAccess) = immutable { return .failure(.unreadable) }
        if fda, case .failure(.noAccess) = direct { return .failure(.unreadable) }
        return immutable
    }

    private static func canOpenReadOnly(_ path: String) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        try? handle.close()
        return true
    }

    private static func sqliteURI(for url: URL, immutable: Bool) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "?#%")
        let encoded = url.path.addingPercentEncoding(withAllowedCharacters: allowed) ?? url.path
        return "file:\(encoded)?mode=ro&immutable=\(immutable ? 1 : 0)"
    }

    private static func queryCopiedSnapshot(from url: URL, limit: Int, muted: Set<String>) -> Result<[MirroredNotification], Failure>? {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("zeus-alerts-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tempDir) }
            let dst = tempDir.appendingPathComponent("db")
            try fm.copyItem(at: url, to: dst)
            for suffix in ["-wal", "-shm"] {
                let sidecar = URL(fileURLWithPath: url.path + suffix)
                if canOpenReadOnly(sidecar.path) {
                    try? fm.copyItem(at: sidecar, to: URL(fileURLWithPath: dst.path + suffix))
                }
            }
            let copied = queryDatabase(at: dst, limit: limit, muted: muted, immutable: false)
            if case .success = copied { return copied }
            return queryDatabase(at: dst, limit: limit, muted: muted, immutable: true)
        } catch {
            return nil
        }
    }

    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static func queryDatabase(at url: URL, limit: Int, muted: Set<String>, immutable: Bool) -> Result<[MirroredNotification], Failure> {
        var handle: OpaquePointer?
        let uri = sqliteURI(for: url, immutable: immutable)
        guard sqlite3_open_v2(uri, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, let db = handle else {
            sqlite3_close(handle)
            return .failure(.noAccess)
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 200)
        let mutedLower = Set(muted.map { $0.lowercased() }.filter { !$0.isEmpty })
        let sortedMuted = mutedLower.sorted()
        let whereClause: String
        if sortedMuted.isEmpty {
            whereClause = ""
        } else {
            let placeholders = Array(repeating: "?", count: sortedMuted.count).joined(separator: ", ")
            whereClause = " WHERE lower(app.identifier) NOT IN (\(placeholders))"
        }
        let sql = """
            SELECT record.rec_id, app.identifier, record.data, record.delivered_date
            FROM record JOIN app ON app.app_id = record.app_id\(whereClause)
            ORDER BY record.delivered_date DESC LIMIT ?
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let query = statement else {
            // A database we can open but not read is the Full Disk Access case.
            return .failure(sqlite3_errcode(db) == SQLITE_AUTH || sqlite3_errcode(db) == SQLITE_CANTOPEN ? .noAccess : .unreadable)
        }
        defer { sqlite3_finalize(query) }
        for (offset, bundleID) in sortedMuted.enumerated() {
            sqlite3_bind_text(query, Int32(offset + 1), bundleID, -1, Self.sqliteTransient)
        }
        sqlite3_bind_int(query, Int32(sortedMuted.count + 1), Int32(max(limit * 2, limit)))
        var out: [MirroredNotification] = []
        out.reserveCapacity(min(limit, 64))
        while sqlite3_step(query) == SQLITE_ROW, out.count < limit {
            let id = sqlite3_column_int64(query, 0)
            let app = sqlite3_column_text(query, 1).map { String(cString: $0) } ?? ""
            guard !mutedLower.contains(app.lowercased()) else { continue }
            let bytes = sqlite3_column_bytes(query, 2)
            guard bytes > 0, let blob = sqlite3_column_blob(query, 2) else { continue }
            let data = Data(bytes: blob, count: Int(bytes))
            let delivered = sqlite3_column_double(query, 3)
            if var note = parse(data, app: app) {
                guard !mutedLower.contains(note.app.lowercased()) else { continue }
                note.id = id
                note.date = Date(timeIntervalSinceReferenceDate: delivered)
                out.append(note)
            }
        }
        return .success(out)
    }

    /// The record's binary plist: `req` holds `titl`, `subt`, `body`.
    public static func parse(_ data: Data, app: String) -> MirroredNotification? {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let request = root["req"] as? [String: Any] else { return nil }
        let title = (request["titl"] as? String) ?? ""
        let body = (request["body"] as? String) ?? ""
        guard !title.isEmpty || !body.isEmpty else { return nil }
        return MirroredNotification(id: 0, app: (root["app"] as? String) ?? app, title: title,
                                    subtitle: request["subt"] as? String, body: body, date: Date(timeIntervalSince1970: 0))
    }

    /// "com.apple.MobileSMS" → "MobileSMS" when the app's name is not known.
    public static func shortName(_ bundleID: String) -> String {
        bundleID.split(separator: ".").last.map(String.init) ?? bundleID
    }
}

import Foundation
import SQLite3
import Testing
@testable import ZeusCore

@Suite struct NotificationMirrorTests {
    @Test func parsesRecordPlist() throws {
        let plist: [String: Any] = ["app": "com.apple.MobileSMS", "req": ["titl": "Ana", "body": "On my way", "subt": "iMessage"]]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        let note = NotificationMirror.parse(data, app: "x")
        #expect(note?.title == "Ana")
        #expect(note?.body == "On my way")
        #expect(note?.app == "com.apple.MobileSMS")
        #expect(NotificationMirror.shortName("com.apple.MobileSMS") == "MobileSMS")
    }

    @Test func mutedAppsFilteredInSQLWithoutStarvingLimit() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-notif-sql-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("db")

        var db: OpaquePointer?
        #expect(sqlite3_open(dbURL.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        #expect(sqlite3_exec(db, """
            CREATE TABLE app (app_id INTEGER PRIMARY KEY, identifier TEXT NOT NULL);
            CREATE TABLE record (rec_id INTEGER PRIMARY KEY, app_id INTEGER NOT NULL, data BLOB NOT NULL, delivered_date REAL NOT NULL);
            INSERT INTO app (app_id, identifier) VALUES (1, 'com.noisy.App'), (2, 'com.keep.Mail');
            """, nil, nil, nil) == SQLITE_OK)

        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        func insert(id: Int64, appID: Int32, appName: String, title: String, delivered: Double) throws {
            let plist: [String: Any] = ["app": appName, "req": ["titl": title, "body": "Body \(id)"]]
            let blob = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
            var stmt: OpaquePointer?
            #expect(sqlite3_prepare_v2(db, "INSERT INTO record (rec_id, app_id, data, delivered_date) VALUES (?, ?, ?, ?)", -1, &stmt, nil) == SQLITE_OK)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, id)
            sqlite3_bind_int(stmt, 2, appID)
            blob.withUnsafeBytes { raw in
                _ = sqlite3_bind_blob(stmt, 3, raw.baseAddress, Int32(raw.count), transient)
            }
            sqlite3_bind_double(stmt, 4, delivered)
            #expect(sqlite3_step(stmt) == SQLITE_DONE)
        }

        // Insert 3 older kept notifications, then 20 newer muted ones (far exceeding limit * 2).
        for i in 1...3 {
            try insert(id: Int64(i), appID: 2, appName: "com.keep.Mail", title: "Keep \(i)", delivered: Double(100 + i))
        }
        for i in 4...23 {
            try insert(id: Int64(i), appID: 1, appName: "com.noisy.App", title: "Noise \(i)", delivered: Double(200 + i))
        }

        let result = NotificationMirror.recent(limit: 3, muted: ["com.noisy.app"], url: dbURL)
        let notes = try result.get()
        #expect(notes.map(\.title) == ["Keep 3", "Keep 2", "Keep 1"])
    }

    @Test func missingDatabaseWithFullDiskAccessIsEmptyHistory() {
        // When FDA is granted (Safari Bookmarks openable) a missing store is empty, not a permissions wall.
        let result = NotificationMirror.recent(url: URL(fileURLWithPath: "/nonexistent/db"))
        if NotificationMirror.hasFullDiskAccess() {
            #expect(result == .success([]))
        } else {
            #expect(result == .failure(.noAccess))
        }
    }

    @Test func hasFullDiskAccessMatchesOpenableBookmarksOrStore() {
        // Bookmarks or the store must open with FileHandle; merely listing usernoted is not enough.
        let bookmarks = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Safari/Bookmarks.plist")
        let bookmarksHandle = FileHandle(forReadingAtPath: bookmarks.path)
        defer { try? bookmarksHandle?.close() }
        let storeHandle = FileHandle(forReadingAtPath: NotificationMirror.databaseURL.path)
        defer { try? storeHandle?.close() }
        #expect(NotificationMirror.hasFullDiskAccess() == (bookmarksHandle != nil || storeHandle != nil))
    }
}

import Foundation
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

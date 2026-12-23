import Foundation
import Testing
@testable import ZeusCore

/// DATA-1, DATA-2, DATA-12. Synthetic notes in a throwaway vault only.
@Suite("To-do sync merge")
struct TodoSyncMergeTests {
    private struct Vault {
        let root: URL, note: URL, store: URL
        func connection() -> BrainConnection {
            BrainConnection(source: BrainSource(kind: .markdown, name: "Vault", path: root.appendingPathComponent("vault").path),
                            access: .readWrite, todo: .note(BrainConnection.defaultTodoNote))
        }
        func write(_ text: String) throws {
            try text.write(to: note, atomically: true, encoding: .utf8)
            // A distinct stamp, without waiting for the clock.
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double.random(in: 1...1_000_000))], ofItemAtPath: note.path)
        }
        func read() throws -> String { try String(contentsOf: note, encoding: .utf8) }
    }

    private func makeVault() throws -> Vault {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-merge-\(UUID().uuidString)", isDirectory: true)
        let notes = root.appendingPathComponent("vault/ZEUS", isDirectory: true)
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
        return Vault(root: root, note: notes.appendingPathComponent("To-do.md"), store: root.appendingPathComponent("todos.json"))
    }

    private func localThenConnect(_ vault: Vault, note: String) throws -> TodoSync {
        var sync = TodoSync(storeFile: vault.store)
        sync.list.add("Local one")
        sync.list.add("Local two")
        try sync.commit()
        try vault.write(note)
        sync.connect(vault.connection())
        sync.pull()
        try sync.commit()
        return sync
    }

    @Test(arguments: ["", "  \n\n", "# Plans\nNothing here yet.\n"])
    func firstSyncNeverAdoptsAnEmptyNote(note: String) throws {
        let vault = try makeVault()
        defer { try? FileManager.default.removeItem(at: vault.root) }
        let sync = try localThenConnect(vault, note: note)
        #expect(sync.list.items.map(\.title) == ["Local one", "Local two"])
        let written = try vault.read()
        #expect(written.contains("- [ ] Local one"))
        #expect(written.contains("- [ ] Local two"))
    }

    @Test func firstSyncMergesBothSides() throws {
        let vault = try makeVault()
        defer { try? FileManager.default.removeItem(at: vault.root) }
        let sync = try localThenConnect(vault, note: "- [x] Local one\n- [ ] From the note\n")
        #expect(sync.list.items.map(\.title) == ["Local one", "Local two", "From the note"])
        #expect(sync.list.items[0].done)
        #expect(try vault.read() == "- [x] Local one\n- [ ] From the note\n- [ ] Local two\n")
    }

    @Test func aNoteReadEmptyLaterRemovesNothing() throws {
        let vault = try makeVault()
        defer { try? FileManager.default.removeItem(at: vault.root) }
        var sync = try localThenConnect(vault, note: "")
        try vault.write("")
        sync.pull()
        #expect(sync.list.items.count == 2)
    }

    @Test func emptyingTheTasksOnPurposeIsHonoured() throws {
        let vault = try makeVault()
        defer { try? FileManager.default.removeItem(at: vault.root) }
        var sync = try localThenConnect(vault, note: "")
        try vault.write("## To-do\n")
        sync.pull()
        #expect(sync.list.items.isEmpty)
    }

    private let grouped = "Intro.\n\n## Work\n- [ ] A\n  some detail\n\n## Home\n- [ ] B\n- [ ] C\n"

    @Test func deletingInZeusLeavesOtherGroupsAlone() throws {
        let vault = try makeVault()
        defer { try? FileManager.default.removeItem(at: vault.root) }
        try vault.write(grouped)
        var sync = TodoSync(storeFile: vault.store)
        sync.connect(vault.connection())
        sync.pull()
        sync.list.remove(sync.list.items[0].id)
        try sync.commit()
        #expect(try vault.read() == "Intro.\n\n## Work\n  some detail\n\n## Home\n- [ ] B\n- [ ] C\n")
    }

    @Test func movingAcrossGroupsNeverCarriesATaskUnderAnotherHeading() throws {
        let vault = try makeVault()
        defer { try? FileManager.default.removeItem(at: vault.root) }
        try vault.write(grouped)
        var sync = TodoSync(storeFile: vault.store)
        sync.connect(vault.connection())
        sync.pull()
        sync.list.move(sync.list.items[2].id, by: -2)
        try sync.commit()
        // C goes above B inside "Home"; it does not go up into "Work".
        #expect(try vault.read() == grouped.replacingOccurrences(of: "- [ ] B\n- [ ] C", with: "- [ ] C\n- [ ] B"))
        #expect(sync.list.items.map(\.title) == ["C", "A", "B"])
    }

    @Test func editsInTheNoteSinceTheLastPollSurviveACommit() throws {
        let vault = try makeVault()
        defer { try? FileManager.default.removeItem(at: vault.root) }
        try vault.write("- [ ] A\n- [ ] B\n")
        var sync = TodoSync(storeFile: vault.store)
        sync.connect(vault.connection())
        sync.pull()
        let a = sync.list.items[0].id, b = sync.list.items[1].id
        try vault.write("- [ ] A renamed\n- [ ] B\n- [ ] Typed in the editor\n")
        sync.list.toggle(b)
        try sync.commit()
        #expect(sync.list.items.map(\.title) == ["A renamed", "B", "Typed in the editor"])
        #expect(sync.list.items[0].id == a)
        #expect(sync.list.items[1].done)
        #expect(try vault.read() == "- [ ] A renamed\n- [x] B\n- [ ] Typed in the editor\n")
    }

    @Test func aRenameIsNotADeletePlusAnAdd() throws {
        let vault = try makeVault()
        defer { try? FileManager.default.removeItem(at: vault.root) }
        try vault.write("- [ ] A\n- [ ] B\n")
        var sync = TodoSync(storeFile: vault.store)
        sync.connect(vault.connection())
        sync.pull()
        let a = sync.list.items[0].id
        sync.list.toggle(a)
        try vault.write("- [ ] Alpha\n- [ ] B\n")
        try sync.commit()
        #expect(sync.list.items.map(\.title) == ["Alpha", "B"])
        #expect(sync.list.items[0].id == a && sync.list.items[0].done)
        // The snapshot survives a relaunch: a later delete in the note is a delete.
        var again = TodoSync(storeFile: vault.store, connection: vault.connection())
        try vault.write("- [ ] B\n")
        again.pull()
        #expect(again.list.items.map(\.title) == ["B"])
    }

    @Test func shortDayNamesNeedByOrOn() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for text in ["get a tan in the sun", "the dog sat", "ask about the wed"] {
            let parsed = TodoQuickAdd.parse(text, now: now)
            #expect(parsed.title == text)
            #expect(parsed.due == nil)
        }
        #expect(TodoQuickAdd.parse("pay rent by fri", now: now).due != nil)
        #expect(TodoQuickAdd.parse("call Anna on sun", now: now).due != nil)
        #expect(TodoQuickAdd.parse("ship it friday", now: now).due != nil)
    }

    // MARK: Daily notes: a new day is not a first connection.

    private struct Days {
        let vault: Vault
        let connection: BrainConnection
        let first = Date(timeIntervalSince1970: 1_800_014_400)
        var second: Date { first.addingTimeInterval(86_400) }
        func url(_ date: Date) throws -> URL { try #require(connection.todoURL(on: date)) }
        func write(_ text: String, _ date: Date) throws {
            let url = try url(date)
            try text.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double.random(in: 1...1_000_000))], ofItemAtPath: url.path)
        }
        func read(_ date: Date) throws -> String { try String(contentsOf: url(date), encoding: .utf8) }
    }

    /// A connected daily note whose first day has been synced.
    private func dailyVault(_ firstDay: String) throws -> (days: Days, sync: TodoSync) {
        let vault = try makeVault()
        let source = BrainSource(kind: .markdown, name: "Vault", path: vault.root.appendingPathComponent("vault").path)
        let days = Days(vault: vault, connection: BrainConnection(source: source, access: .readWrite, todo: .dailyNote))
        try days.write(firstDay, days.first)
        var sync = TodoSync(storeFile: vault.store)
        sync.connect(days.connection)
        sync.pull(now: days.first)
        return (days, sync)
    }

    @Test func aRecurringTaskFromTheTemplateStaysOpenTheNextDay() throws {
        var (days, sync) = try dailyVault("- [ ] Water plants\n")
        defer { try? FileManager.default.removeItem(at: days.vault.root) }
        sync.list.toggle(sync.list.items[0].id)
        try sync.commit(now: days.first)
        let template = "# Today\n- [ ] Water plants\n"
        try days.write(template, days.second)
        sync.pull(now: days.second)
        try sync.commit(now: days.second)
        #expect(sync.list.items.map(\.title) == ["Water plants"])
        #expect(sync.list.items.first?.done == false)
        #expect(try days.read(days.second) == template)
        #expect(try days.read(days.first) == "- [x] Water plants\n")
    }

    @Test func aNewDayCarriesUnfinishedTasksAndNotFinishedOnes() throws {
        var (days, sync) = try dailyVault("- [x] Done thing\n- [ ] Open thing\n")
        defer { try? FileManager.default.removeItem(at: days.vault.root) }
        try days.write("# Today\n- [ ] Stretch\n", days.second)
        sync.pull(now: days.second)
        #expect(sync.list.items.map(\.title) == ["Open thing", "Stretch"])
        #expect(try days.read(days.second) == "# Today\n- [ ] Stretch\n- [ ] Open thing\n")
        #expect(try days.read(days.first) == "- [x] Done thing\n- [ ] Open thing\n")
    }

    @Test func aNewDayBeforeItsNoteExistsKeepsEverythingOpen() throws {
        var (days, sync) = try dailyVault("- [x] Done thing\n- [ ] Open thing\n- [ ] Other\n")
        defer { try? FileManager.default.removeItem(at: days.vault.root) }
        sync.pull(now: days.second)
        #expect(sync.list.items.count == 3)
        #expect(!FileManager.default.fileExists(atPath: try days.url(days.second).path))
        // Ticked in ZEUS today: it is recorded in today's note. Yesterday's finished task is not.
        sync.list.toggle(sync.list.items[1].id)
        try sync.commit(now: days.second)
        #expect(sync.list.items.map(\.title) == ["Open thing", "Other"])
        let written = try days.read(days.second)
        #expect(written.contains("- [x] Open thing\n- [ ] Other\n"))
        #expect(!written.contains("Done thing"))
    }

    @Test func aTickMadeInZeusBeforeTodaysNoteWasReadIsKept() throws {
        var (days, sync) = try dailyVault("- [ ] Water plants\n")
        defer { try? FileManager.default.removeItem(at: days.vault.root) }
        try days.write("- [ ] Water plants\n", days.second)
        sync.list.toggle(sync.list.items[0].id)
        try sync.commit(now: days.second)
        #expect(sync.list.items.map(\.done) == [true])
        #expect(try days.read(days.second) == "- [x] Water plants\n")
    }

    @Test func theSameDayStillHonoursTicksAndDeletesFromTheDailyNote() throws {
        var (days, sync) = try dailyVault("- [ ] A\n- [ ] B\n")
        defer { try? FileManager.default.removeItem(at: days.vault.root) }
        try days.write("- [x] A\n", days.first)
        sync.pull(now: days.first)
        #expect(sync.list.items.map(\.title) == ["A"])
        #expect(sync.list.items.first?.done == true)
    }
}

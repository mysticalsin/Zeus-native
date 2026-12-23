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
}

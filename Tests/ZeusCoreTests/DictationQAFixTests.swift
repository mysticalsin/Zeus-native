import Foundation
import Testing
@testable import ZeusCore

@Suite("Dictation QA fixes: corrupt history metadata")
struct DictationCorruptHistoryTests {
    /// A fresh temp folder, resolved with realpath(3) so paths compare equal.
    private func makeRoot() throws -> URL {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("zeus-dictation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        guard let resolved = realpath(base.path, nil) else { return base }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    }

    private func record(_ id: String, daysAgo: Int = 0) -> DictationRecord {
        DictationRecord(id: id, datetime: Date().addingTimeInterval(-Double(daysAgo) * 86_400),
                        duration: 1000, processingTime: 100, modeKey: "voice", modeName: "Voice",
                        rawResult: "hello", result: "hello")
    }

    private func writeCorrupt(_ root: URL, id: String) throws -> URL {
        let folder = root.appendingPathComponent("history/\(id)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let meta = folder.appendingPathComponent("meta.json")
        try Data("{ not json".utf8).write(to: meta)
        return meta
    }

    @Test func corruptMetadataIsMovedAsideAndReported() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DictationStore(root: root)
        try store.save(record("good"))
        let meta = try writeCorrupt(root, id: "bad")

        let load = store.loadHistory()
        #expect(load.records.map(\.id) == ["good"])
        #expect(load.problems.count == 1)
        #expect(!FileManager.default.fileExists(atPath: meta.path))
        let backup = try #require(load.problems.first)
        #expect(backup.lastPathComponent.hasPrefix("meta.json."))
        #expect(backup.pathExtension == "corrupt")
        #expect(try Data(contentsOf: backup) == Data("{ not json".utf8))
        let permissions = try FileManager.default.attributesOfItem(atPath: backup.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)
    }

    @Test func cleanHistoryReportsNoProblem() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DictationStore(root: root)
        try store.save(record("one"))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("history/empty"), withIntermediateDirectories: true)
        let load = store.loadHistory()
        #expect(load.isClean)
        #expect(load.records.count == 1)
    }

    @Test func pruneNeverRunsFromAFailedLoad() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DictationStore(root: root)
        try store.save(record("old", daysAgo: 100))
        _ = try writeCorrupt(root, id: "bad")

        let removed = store.prune(olderThanDays: 30)
        let remaining = store.history().map(\.id)
        #expect(removed == 0)
        #expect(remaining == ["old"])
    }

    @Test func pruneWorksOnceTheHistoryIsClean() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DictationStore(root: root)
        try store.save(record("old", daysAgo: 100))
        try store.save(record("new"))
        let removed = store.prune(olderThanDays: 30)
        let remaining = store.history().map(\.id)
        #expect(removed == 1)
        #expect(remaining == ["new"])
    }

    @Test func secondBackupNeverOverwritesTheFirst() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DictationStore(root: root)
        let stamp = Date(timeIntervalSince1970: 1_800_000_000)
        let meta = try writeCorrupt(root, id: "bad")
        let first = store.loadHistory(now: stamp).problems
        try Data("{ second".utf8).write(to: meta)
        let second = store.loadHistory(now: stamp).problems
        #expect(first.count == 1 && second.count == 1)
        #expect(first[0] != second[0])
        #expect(try Data(contentsOf: first[0]) == Data("{ not json".utf8))
    }
}

@Suite("Dictate asset lifecycle and folder containment")
struct DictateAssetLifecycleTests {
    private func makeRoot() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("zeus-dictate-asset-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private func record(_ id: String, daysAgo: Int = 0) -> DictationRecord {
        DictationRecord(id: id, datetime: Date().addingTimeInterval(-Double(daysAgo) * 86_400),
                        duration: 1000, processingTime: 100, modeKey: "voice", modeName: "Voice",
                        rawResult: "hello", result: "hello", source: "microphone")
    }

    @Test func aParentOrSlashIdDoesNotLeaveHistory() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let marker = root.appendingPathComponent("marker")
        try Data("keep".utf8).write(to: marker)
        let store = DictationStore(root: root)
        for id in ["..", "../marker", "a/b", "a\\b", "", ".hidden", "foo/../../marker", "https://example.test/a.wav"] {
            #expect(throws: DictationAssetRefusal.identity) { try store.save(record(id)) }
            #expect(throws: DictationAssetRefusal.identity) { try store.retainAudio(Data("pcm".utf8), id: id) }
            store.delete(id)
            #expect(store.readAudio(id: id) == nil)
        }
        #expect(try Data(contentsOf: marker) == Data("keep".utf8))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("audio.wav").path))
    }

    @Test func aMismatchedIdDoesNotReleaseAnotherDictateAsset() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DictationStore(root: root)
        try store.save(record("keeper"))
        try store.retainAudio(Data("keeper-audio".utf8), id: "keeper")
        let liar = root.appendingPathComponent("history/liar", isDirectory: true)
        try FileManager.default.createDirectory(at: liar, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(record("keeper", daysAgo: 400)).write(to: liar.appendingPathComponent("meta.json"))
        #expect(store.prune(olderThanDays: 30) == 0)
        #expect(store.readAudio(id: "keeper") == Data("keeper-audio".utf8))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("history/keeper/meta.json").path))
        #expect(!FileManager.default.fileExists(atPath: liar.appendingPathComponent("meta.json").path))
    }

    @Test func aSymlinkOrHardLinkIsNeverFollowedOutsideHistory() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let keep = outside.appendingPathComponent("keep")
        try Data("outside".utf8).write(to: keep)
        let history = root.appendingPathComponent("history", isDirectory: true)
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: history.appendingPathComponent("linked"), withDestinationURL: outside)
        let store = DictationStore(root: root)
        #expect(throws: DictationAssetRefusal.identity) { try store.retainAudio(Data("nope".utf8), id: "linked") }
        #expect(throws: DictationAssetRefusal.identity) { try store.save(record("linked")) }
        store.delete("linked")
        #expect(try Data(contentsOf: keep) == Data("outside".utf8))
        #expect(!FileManager.default.fileExists(atPath: outside.appendingPathComponent("audio.wav").path))
        #expect(!FileManager.default.fileExists(atPath: outside.appendingPathComponent("meta.json").path))

        // Symlinked meta.json and audio.wav inside a real folder are refused without rewriting outside files.
        let real = "turn-9"
        try store.save(record(real))
        let folder = root.appendingPathComponent("history/\(real)", isDirectory: true)
        let meta = folder.appendingPathComponent("meta.json")
        try FileManager.default.removeItem(at: meta)
        try FileManager.default.createSymbolicLink(at: meta, withDestinationURL: keep)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("audio.wav"), withDestinationURL: keep)
        #expect(store.readAudio(id: real) == nil)
        #expect(throws: DictationAssetRefusal.identity) { try store.save(record(real)) }
        #expect(throws: DictationAssetRefusal.identity) { try store.retainAudio(Data("inside".utf8), id: real) }
        #expect(try Data(contentsOf: keep) == Data("outside".utf8))

        // Hard-linked meta.json is replaced via temp+rename without modifying the outside target.
        let hard = root.appendingPathComponent("history/hard", isDirectory: true)
        try FileManager.default.createDirectory(at: hard, withIntermediateDirectories: true)
        let linkedMeta = hard.appendingPathComponent("meta.json")
        try FileManager.default.linkItem(at: keep, to: linkedMeta)
        try store.save(record("hard"))
        #expect(try Data(contentsOf: keep) == Data("outside".utf8))
        #expect(try Data(contentsOf: linkedMeta) != Data("outside".utf8))
        #expect(store.history().map(\.id).contains("hard"))

        // Symlinked history directory is refused entirely.
        let elsewhere = root.appendingPathComponent("elsewhere", isDirectory: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try Data("stay".utf8).write(to: elsewhere.appendingPathComponent("keep"))
        let storeRoot = root.appendingPathComponent("store", isDirectory: true)
        try FileManager.default.createDirectory(at: storeRoot, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: storeRoot.appendingPathComponent("history"), withDestinationURL: elsewhere)
        let linkedStore = DictationStore(root: storeRoot)
        #expect(throws: DictationAssetRefusal.identity) { try linkedStore.retainAudio(Data("nope".utf8), id: "turn-1") }
        #expect(throws: DictationAssetRefusal.identity) { try linkedStore.save(record("turn-1")) }
        linkedStore.delete("turn-1")
        #expect(try Data(contentsOf: elsewhere.appendingPathComponent("keep")) == Data("stay".utf8))
        #expect(!FileManager.default.fileExists(atPath: elsewhere.appendingPathComponent("turn-1").path))
        #expect(!FileManager.default.fileExists(atPath: elsewhere.appendingPathComponent("audio.wav").path))
    }

    @Test func aModeKeyOrModesSymlinkDoesNotLeaveTheFolder() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let marker = root.appendingPathComponent("marker")
        try Data("keep".utf8).write(to: marker)
        let store = DictationStore(root: root)
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("modes"), withDestinationURL: outside)
        #expect(throws: DictationAssetRefusal.identity) {
            try store.save(DictationMode(key: "email", name: "Email"))
        }
        #expect(!FileManager.default.fileExists(atPath: outside.appendingPathComponent("email.json").path))
        try FileManager.default.removeItem(at: root.appendingPathComponent("modes"))
        for key in ["../marker", "..", "", "a/b", "https://example.test/mode"] {
            #expect(throws: DictationAssetRefusal.identity) {
                try store.save(DictationMode(key: key, name: "Nope"))
            }
            store.deleteMode(key: key)
        }
        try store.save(DictationMode(key: "standup", name: "Standup", prompt: "Summarise"))
        let saved = root.appendingPathComponent("modes/standup.json")
        #expect(FileManager.default.fileExists(atPath: saved.path))
        #expect(store.modes().contains { $0.key == "standup" && $0.name == "Standup" })
        store.deleteMode(key: "standup")
        #expect(!FileManager.default.fileExists(atPath: saved.path))
        #expect(try Data(contentsOf: marker) == Data("keep".utf8))
    }

    @Test func aVocabularySymlinkIsNotFollowed() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let keep = outside.appendingPathComponent("keep")
        try Data("secret words".utf8).write(to: keep)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("vocabulary.json"), withDestinationURL: keep)
        let store = DictationStore(root: root)
        #expect(store.vocabulary() == Vocabulary())
        #expect(throws: DictationAssetRefusal.identity) {
            try store.save(Vocabulary(words: ["Zeus"]))
        }
        #expect(try Data(contentsOf: keep) == Data("secret words".utf8))
        let link = root.appendingPathComponent("vocabulary.json")
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil)
    }

    @Test func releaseRemovesAudioAndASecondReadIsEmpty() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DictationStore(root: root)
        try store.save(record("turn-1"))
        try store.retainAudio(Data([9, 8, 7]), id: "turn-1")
        #expect(store.readAudio(id: "turn-1") == Data([9, 8, 7]))
        #expect(store.hasRetainedAudio(id: "turn-1"))
        store.delete("turn-1")
        #expect(store.readAudio(id: "turn-1") == nil)
        #expect(!store.hasRetainedAudio(id: "turn-1"))
        store.delete("turn-1")
        #expect(store.history().isEmpty)
    }

    @Test func anOlderCancelDoesNotClearTheCurrentDictateSamples() {
        #expect(DictateCaptureRelease.keptSamples(owner: 4, current: 4, samples: [0.2, 0.3]).isEmpty)
        #expect(DictateCaptureRelease.keptSamples(owner: 3, current: 4, samples: [0.2, 0.3]) == [0.2, 0.3])
        #expect(DictationAssetID.admits("turn-1"))
        #expect(!DictationAssetID.admits("../turn"))
        #expect(!DictationAssetID.admits("https://example.test/audio.wav"))
    }
}

@Suite("Dictation QA fixes: text transforms")
struct DictationQAFixTests {
    // MARK: Self-correction only on clear correction patterns

    @Test func ordinaryIMeanKeepsEveryWord() {
        #expect(TranscriptPolish.selfCorrect("It works, I mean, it's fine.") == "It works, I mean, it's fine.")
    }

    @Test func ordinarySorryKeepsEveryWord() {
        #expect(TranscriptPolish.selfCorrect("I'm sorry, I'm late.") == "I'm sorry, I'm late.")
        #expect(TranscriptPolish.prepareForInsert("I'm sorry, I'm late.") == "I'm sorry, I'm late.")
    }

    @Test func ordinaryActuallyKeepsEveryWord() {
        #expect(TranscriptPolish.selfCorrect("It was good, actually, and cheap") == "It was good, actually, and cheap")
    }

    @Test func restartedPhraseStillCorrects() {
        #expect(TranscriptPolish.selfCorrect("send it to Paul, sorry, to Marc") == "send it to Marc")
    }

    @Test func makeThatStillCorrects() {
        #expect(TranscriptPolish.selfCorrect("meet at 3pm, make that 4pm") == "meet at 4pm")
    }

    // MARK: Spoken punctuation only in command positions

    @Test func nounUsesOfPointAndPeriodSurvive() {
        #expect(SpokenDictationMarkup.apply("The main point is speed") == "The main point is speed")
        #expect(SpokenDictationMarkup.apply("a period of time") == "a period of time")
        #expect(SpokenDictationMarkup.apply("what is the point") == "what is the point")
        #expect(SpokenDictationMarkup.apply("at this point") == "at this point")
    }

    @Test func periodAtTheEndBecomesAStop() {
        #expect(SpokenDictationMarkup.apply("That is all period") == "That is all.")
        #expect(SpokenDictationMarkup.apply("Send it, period.") == "Send it.")
        #expect(SpokenDictationMarkup.apply("period") == ".")
    }

    @Test func literalKeepsTheWord() {
        #expect(SpokenDictationMarkup.apply("I said literal period") == "I said period")
    }

    @Test func unambiguousCommandsStillWork() {
        #expect(SpokenDictationMarkup.apply("Done full stop") == "Done.")
        #expect(SpokenDictationMarkup.apply("Really question mark") == "Really?")
    }
}

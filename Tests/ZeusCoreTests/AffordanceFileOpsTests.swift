import Foundation
import Testing
import ZeusCore

#if canImport(Darwin)
@Suite("Affordance file operations")
struct AffordanceFileOpsTests {
    private func syntheticFile(_ name: String = "zeus-affordance-\(UUID().uuidString).txt", contents: String = "synthetic") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func trashReturnsARestoreURLAndTheInverseRestoresTheFile() throws {
        let url = try syntheticFile(contents: "keep me")
        let receipt = try AffordanceFileOps.trash(url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let restoreURL = try #require(receipt.restoreURL)
        #expect(FileManager.default.fileExists(atPath: restoreURL.path))
        #expect(receipt.originalURL == url)
        #expect(receipt.hasInverse)

        try AffordanceFileOps.undo(receipt)
        #expect(try String(contentsOf: url, encoding: .utf8) == "keep me")
        try FileManager.default.removeItem(at: url)
    }

    @Test func undoRefusesWhenTheOriginalPlaceIsTakenInsteadOfOverwriting() throws {
        let url = try syntheticFile(contents: "first")
        let receipt = try AffordanceFileOps.trash(url)
        try "second".write(to: url, atomically: true, encoding: .utf8)
        #expect(throws: AffordanceFileOps.Failure.destinationExists) { try AffordanceFileOps.undo(receipt) }
        #expect(try String(contentsOf: url, encoding: .utf8) == "second")
        try FileManager.default.removeItem(at: url)
        if let restore = receipt.restoreURL { try FileManager.default.removeItem(at: restore) }
    }

    @Test func moveHasAnInverseThatMovesBack() throws {
        let source = try syntheticFile(contents: "m")
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-affordance-moved-\(UUID().uuidString).txt")
        let receipt = try AffordanceFileOps.move(from: source, to: destination)
        #expect(FileManager.default.fileExists(atPath: destination.path))
        #expect(!FileManager.default.fileExists(atPath: source.path))
        try AffordanceFileOps.undo(receipt)
        #expect(FileManager.default.fileExists(atPath: source.path))
        try FileManager.default.removeItem(at: source)
    }

    @Test func createFolderHasAnInverseThatTrashesIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-affordance-dir-\(UUID().uuidString)")
        let receipt = try AffordanceFileOps.createFolder(folder)
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) && isDirectory.boolValue)
        try AffordanceFileOps.undo(receipt)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        if let restore = receipt.restoreURL { try? FileManager.default.removeItem(at: restore) }
    }

    @Test func aMissingFileThrowsAndLeavesNoReceipt() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-affordance-missing-\(UUID().uuidString)")
        #expect(throws: (any Error).self) { _ = try AffordanceFileOps.trash(missing) }
    }

    @Test func aReceiptForRevealHasNoInverseBecauseNothingChanged() {
        #expect(AffordanceFileReceipt(originalURL: URL(fileURLWithPath: "/tmp/a"), restoreURL: nil, inverse: nil).hasInverse == false)
    }
}
#endif

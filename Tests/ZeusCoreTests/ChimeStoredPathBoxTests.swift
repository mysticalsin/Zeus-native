import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the path trim inside `ChimeSettingsImport.storedPath`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Chime stored path box")
struct ChimeStoredPathBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ChimeStoredPathBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ChimeStoredPathBox.blankScalars.count == 5)
        #expect(ChimeStoredPathBox.blankScalars.contains(" "))
        #expect(ChimeStoredPathBox.blankScalars.contains("\t"))
        #expect(ChimeStoredPathBox.blankScalars.contains("\n"))
        #expect(ChimeStoredPathBox.blankScalars.contains("\r"))
        #expect(ChimeStoredPathBox.blankScalars.contains("\u{00A0}"))
        #expect(!ChimeStoredPathBox.blankScalars.contains("\u{200B}"))
        #expect(!ChimeStoredPathBox.blankScalars.contains("\u{000B}"))
        #expect(!ChimeStoredPathBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedPath() {
        #expect(ChimeStoredPathBox.trimmedStoredPath("\u{200B}") == "\u{200B}")
        #expect(ChimeStoredPathBox.trimmedStoredPath(" \u{200B} ") == "\u{200B}")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\t\u{200B}\n") == "\u{200B}")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\u{200B}/tmp/a.wav") == "\u{200B}/tmp/a.wav")
        #expect(ChimeStoredPathBox.trimmedStoredPath("/tmp/a.wav\u{200B}") == "/tmp/a.wav\u{200B}")
        #expect(ChimeStoredPathBox.trimmedStoredPath("/tmp/a\u{200B}b.wav") == "/tmp/a\u{200B}b.wav")
        #expect(ChimeStoredPathBox.trimmedStoredPath(" \t\n\r\u{00A0}") == "")
        #expect(ChimeStoredPathBox.trimmedStoredPath("") == "")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\u{000B}/tmp/a.wav") == "\u{000B}/tmp/a.wav")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\u{3000}/tmp/a.wav") == "\u{3000}/tmp/a.wav")
        #expect(ChimeStoredPathBox.trimmedStoredPath(" \t/tmp/a.wav\r\n") == "/tmp/a.wav")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\u{00A0}/tmp/a.wav\u{00A0}") == "/tmp/a.wav")
        #expect(ChimeStoredPathBox.trimmedStoredPath("/tmp/a.wav") == "/tmp/a.wav")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\n") == "")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\r") == "")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\n\u{200B}\r") == "\u{200B}")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\n\u{200B}\n") == "\u{200B}")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\u{3000}") == "\u{3000}")
        #expect(ChimeStoredPathBox.trimmedStoredPath("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysInAStoredFilePath() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("zeus-chime-stored-path-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let plain = root.appendingPathComponent("plain.wav")
        let leading = root.appendingPathComponent("\u{200B}lead.wav")
        let trailing = root.appendingPathComponent("trail.wav\u{200B}")
        let inside = root.appendingPathComponent("in\u{200B}side.wav")
        try Data([1, 2, 3, 4]).write(to: plain)
        try Data([5, 6, 7, 8]).write(to: leading)
        try Data([9, 10, 11, 12]).write(to: trailing)
        try Data([13, 14, 15, 16]).write(to: inside)

        #expect(ChimeSettingsImport.storedPath(path: " \t\(leading.path)\r\n", readable: true, seconds: 0.4) == leading.path)
        #expect(ChimeSettingsImport.storedPath(path: "\u{00A0}\(trailing.path)\u{00A0}", readable: true, seconds: 0.4) == trailing.path)
        #expect(ChimeSettingsImport.storedPath(path: " \(inside.path) ", readable: true, seconds: 0.4) == inside.path)
        #expect(leading.path.contains("\u{200B}"))
        #expect(trailing.path.contains("\u{200B}"))
        #expect(inside.path.contains("\u{200B}"))
        #expect(ChimeSettingsImport.storedPath(path: " \t\(plain.path)\r\n", readable: true, seconds: 0.4) == plain.path)
        #expect(ChimeSettingsImport.storedPath(path: "\u{00A0}\(plain.path)\u{00A0}", readable: true, seconds: 0.4) == plain.path)
        #expect(ChimeSettingsImport.storedPath(path: "\u{200B}\(plain.path)", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "\(plain.path)\u{200B}", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "\u{3000}\(plain.path)", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "\u{000B}\(plain.path)", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "\u{200B}", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: " \u{200B} ", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "\t\u{200B}\n", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "\n\u{200B}\r", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: " \t\n\r\u{00A0}", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "   ", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "\n", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "\r", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "\u{00A0}", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "\u{3000}", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: "\u{000B}", readable: true, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: plain.path, readable: false, seconds: 0.4) == "")
        #expect(ChimeSettingsImport.storedPath(path: plain.path, readable: true, seconds: 0) == "")
        #expect(ChimeSettingsImport.storedPath(path: plain.path, readable: true, seconds: 5) == "")
        #expect(ChimeSettingsImport.storedPath(path: plain.path, readable: true) == "")
    }
}

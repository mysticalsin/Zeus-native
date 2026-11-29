import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the path trim inside `Found.clean`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Hub approval path box")
struct HubApprovalPathBoxTests {
    /// The file names `preview` records for one tool-input path. `file` calls `clean`.
    private func files(_ path: String) -> [String] {
        HubApprovalImpact.preview(
            tool: "Edit",
            command: nil,
            input: .object(["file_path": .string(path)])
        ).files
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(HubApprovalPathBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(HubApprovalPathBox.blankScalars.count == 5)
        #expect(HubApprovalPathBox.blankScalars.contains(" "))
        #expect(HubApprovalPathBox.blankScalars.contains("\t"))
        #expect(HubApprovalPathBox.blankScalars.contains("\n"))
        #expect(HubApprovalPathBox.blankScalars.contains("\r"))
        #expect(HubApprovalPathBox.blankScalars.contains("\u{00A0}"))
        #expect(!HubApprovalPathBox.blankScalars.contains("\u{200B}"))
        #expect(!HubApprovalPathBox.blankScalars.contains("\u{000B}"))
        #expect(!HubApprovalPathBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedPath() {
        #expect(HubApprovalPathBox.trimmedPath("\u{200B}") == "\u{200B}")
        #expect(HubApprovalPathBox.trimmedPath(" \u{200B} ") == "\u{200B}")
        #expect(HubApprovalPathBox.trimmedPath("\t\u{200B}\n") == "\u{200B}")
        #expect(HubApprovalPathBox.trimmedPath("\u{200B}notes.txt") == "\u{200B}notes.txt")
        #expect(HubApprovalPathBox.trimmedPath("notes.txt\u{200B}") == "notes.txt\u{200B}")
        #expect(HubApprovalPathBox.trimmedPath("k\u{200B}ey") == "k\u{200B}ey")
        #expect(HubApprovalPathBox.trimmedPath(" \t\n\r\u{00A0}") == "")
        #expect(HubApprovalPathBox.trimmedPath("") == "")
        #expect(HubApprovalPathBox.trimmedPath("\u{000B}notes.txt") == "\u{000B}notes.txt")
        #expect(HubApprovalPathBox.trimmedPath("\u{3000}notes.txt") == "\u{3000}notes.txt")
        #expect(HubApprovalPathBox.trimmedPath(" \tnotes.txt\r\n") == "notes.txt")
        #expect(HubApprovalPathBox.trimmedPath("\u{00A0}notes.txt\u{00A0}") == "notes.txt")
        #expect(HubApprovalPathBox.trimmedPath("notes.txt") == "notes.txt")
        #expect(HubApprovalPathBox.trimmedPath("\n") == "")
        #expect(HubApprovalPathBox.trimmedPath("\r") == "")
        #expect(HubApprovalPathBox.trimmedPath("\n\u{200B}\r") == "\u{200B}")
        #expect(HubApprovalPathBox.trimmedPath("\n\u{200B}\n") == "\u{200B}")
        #expect(HubApprovalPathBox.trimmedPath("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheApprovalPath() {
        #expect(files("\u{200B}") == ["\u{200B}"])
        #expect(files(" \u{200B} ") == ["\u{200B}"])
        #expect(files("\n\u{200B}\n") == ["\u{200B}"])
        #expect(files("\u{00A0}\u{200B}\u{00A0}") == ["\u{200B}"])
        #expect(files("\u{3000}") == ["\u{3000}"])
        #expect(files("\t\u{200B}\n") == ["\u{200B}"])
        #expect(files("\u{200B}notes.txt") == ["\u{200B}notes.txt"])
        #expect(files("notes.txt\u{200B}") == ["notes.txt\u{200B}"])
        #expect(files("k\u{200B}ey.txt") == ["k\u{200B}ey.txt"])
        #expect(files("\u{3000}notes.txt") == ["\u{3000}notes.txt"])
        #expect(files("\u{000B}notes.txt") == ["\u{000B}notes.txt"])
        #expect(files(" \tnotes.txt\r\n") == ["notes.txt"])
        #expect(files("\u{00A0}notes.txt\u{00A0}") == ["notes.txt"])
        #expect(files("notes.txt") == ["notes.txt"])
        #expect(files("\n").isEmpty)
        #expect(files("\r").isEmpty)
        #expect(files("\u{00A0}").isEmpty)
        #expect(files(" \t\n\r\u{00A0}").isEmpty)
        #expect(files("").isEmpty)
        #expect(files("   ").isEmpty)
        #expect(files("\t").isEmpty)
        #expect(files("\tnotes.txt\t") == ["notes.txt"])
        #expect(files(" /dev/null ").isEmpty)
        #expect(files("https://example.com").isEmpty)

        let secret = HubApprovalImpact.preview(
            tool: "Edit",
            command: nil,
            input: .object(["file_path": .string(" .env ")])
        )
        #expect(secret.files == [".env"])
        #expect(secret.secretPaths == [".env"])
    }
}

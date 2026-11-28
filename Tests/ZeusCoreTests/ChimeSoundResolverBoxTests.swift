import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the path trim inside `ChimeSoundResolver.resolve`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Chime sound resolver box")
struct ChimeSoundResolverBoxTests {
    private func resolved(_ path: String?, readable: Bool = true) -> ChimeResolution {
        ChimeSoundResolver.resolve(event: .open, path: path, readable: readable)
    }

    private func customPath(_ resolution: ChimeResolution) -> String? {
        if case .customFile(let path) = resolution.source { return path }
        return nil
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ChimeSoundResolverBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ChimeSoundResolverBox.blankScalars.count == 5)
        #expect(ChimeSoundResolverBox.blankScalars.contains(" "))
        #expect(ChimeSoundResolverBox.blankScalars.contains("\t"))
        #expect(ChimeSoundResolverBox.blankScalars.contains("\n"))
        #expect(ChimeSoundResolverBox.blankScalars.contains("\r"))
        #expect(ChimeSoundResolverBox.blankScalars.contains("\u{00A0}"))
        #expect(!ChimeSoundResolverBox.blankScalars.contains("\u{200B}"))
        #expect(!ChimeSoundResolverBox.blankScalars.contains("\u{000B}"))
        #expect(!ChimeSoundResolverBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedPath() {
        #expect(ChimeSoundResolverBox.trimmedPath("\u{200B}") == "\u{200B}")
        #expect(ChimeSoundResolverBox.trimmedPath(" \u{200B} ") == "\u{200B}")
        #expect(ChimeSoundResolverBox.trimmedPath("\t\u{200B}\n") == "\u{200B}")
        #expect(ChimeSoundResolverBox.trimmedPath("\u{200B}/tmp/a") == "\u{200B}/tmp/a")
        #expect(ChimeSoundResolverBox.trimmedPath("/tmp/a\u{200B}") == "/tmp/a\u{200B}")
        #expect(ChimeSoundResolverBox.trimmedPath("/tmp/\u{200B}a") == "/tmp/\u{200B}a")
        #expect(ChimeSoundResolverBox.trimmedPath(" \t\n\r\u{00A0}") == "")
        #expect(ChimeSoundResolverBox.trimmedPath("") == "")
        #expect(ChimeSoundResolverBox.trimmedPath("\u{000B}/tmp/a") == "\u{000B}/tmp/a")
        #expect(ChimeSoundResolverBox.trimmedPath("\u{3000}/tmp/a") == "\u{3000}/tmp/a")
        #expect(ChimeSoundResolverBox.trimmedPath(" \t/tmp/a\r\n") == "/tmp/a")
        #expect(ChimeSoundResolverBox.trimmedPath("\u{00A0}/tmp/a\u{00A0}") == "/tmp/a")
        #expect(ChimeSoundResolverBox.trimmedPath("/tmp/a") == "/tmp/a")
        #expect(ChimeSoundResolverBox.trimmedPath("\n") == "")
        #expect(ChimeSoundResolverBox.trimmedPath("\r") == "")
        #expect(ChimeSoundResolverBox.trimmedPath("\n\u{200B}\r") == "\u{200B}")
        #expect(ChimeSoundResolverBox.trimmedPath("\n\u{200B}\n") == "\u{200B}")
        #expect(ChimeSoundResolverBox.trimmedPath("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ChimeSoundResolverBox.trimmedPath("\u{3000}") == "\u{3000}")
        #expect(ChimeSoundResolverBox.trimmedPath("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceIsAChosenPath() {
        let kept = resolved("\u{200B}")
        #expect(customPath(kept) == "\u{200B}")
        #expect(kept.fellBack == false)
        #expect(kept.privateLog == nil)

        #expect(customPath(resolved(" \u{200B} ")) == "\u{200B}")
        #expect(customPath(resolved("\t\u{200B}\n")) == "\u{200B}")
        #expect(customPath(resolved("\u{200B}/tmp/a")) == "\u{200B}/tmp/a")
        #expect(customPath(resolved("/tmp/a\u{200B}")) == "/tmp/a\u{200B}")
        #expect(customPath(resolved("/tmp/\u{200B}a")) == "/tmp/\u{200B}a")
        #expect(customPath(resolved("\u{3000}/tmp/a")) == "\u{3000}/tmp/a")
        #expect(customPath(resolved("\u{000B}/tmp/a")) == "\u{000B}/tmp/a")
        #expect(customPath(resolved("\u{3000}")) == "\u{3000}")
        #expect(customPath(resolved("\u{000B}")) == "\u{000B}")
        #expect(customPath(resolved("\n\u{200B}\r")) == "\u{200B}")
        #expect(customPath(resolved("\n\u{200B}\n")) == "\u{200B}")
        #expect(customPath(resolved("\u{00A0}\u{200B}\u{00A0}")) == "\u{200B}")

        #expect(resolved(" \t/tmp/a\r\n").source == .customFile(path: "/tmp/a"))
        #expect(resolved("\u{00A0}/tmp/a\u{00A0}").source == .customFile(path: "/tmp/a"))
        #expect(resolved("/tmp/a").source == .customFile(path: "/tmp/a"))
        #expect(resolved(" /tmp/owned-open.wav ").source == .customFile(path: "/tmp/owned-open.wav"))

        let missing = ChimeSoundResolver.resolve(event: .close, path: "\u{200B}/tmp/missing", readable: false)
        #expect(missing.source == .synthesizedDefault)
        #expect(missing.fellBack == true)
        #expect(missing.privateLog?.contains("/tmp/missing") != true)

        #expect(resolved("\n").source == .synthesizedDefault)
        #expect(resolved("\n").fellBack == false)
        #expect(resolved("\r").source == .synthesizedDefault)
        #expect(resolved("\u{00A0}").source == .synthesizedDefault)
        #expect(resolved(" \t\n\r\u{00A0}").source == .synthesizedDefault)
        #expect(resolved("").source == .synthesizedDefault)
        #expect(resolved("   ").source == .synthesizedDefault)
        #expect(resolved(nil).source == .synthesizedDefault)
        #expect(resolved(nil).fellBack == false)
        #expect(resolved(nil).privateLog == nil)
    }
}

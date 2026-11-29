import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the sticky text inside `ZeusDeepLink.parse`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Sticky note text box")
struct StickyNoteTextBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(StickyNoteTextBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(StickyNoteTextBox.blankScalars.count == 5)
        #expect(StickyNoteTextBox.blankScalars.contains(" "))
        #expect(StickyNoteTextBox.blankScalars.contains("\t"))
        #expect(StickyNoteTextBox.blankScalars.contains("\n"))
        #expect(StickyNoteTextBox.blankScalars.contains("\r"))
        #expect(StickyNoteTextBox.blankScalars.contains("\u{00A0}"))
        #expect(!StickyNoteTextBox.blankScalars.contains("\u{200B}"))
        #expect(!StickyNoteTextBox.blankScalars.contains("\u{000B}"))
        #expect(!StickyNoteTextBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedText() {
        #expect(StickyNoteTextBox.trimmedText("\u{200B}") == "\u{200B}")
        #expect(StickyNoteTextBox.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(StickyNoteTextBox.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(StickyNoteTextBox.trimmedText("\u{200B}note") == "\u{200B}note")
        #expect(StickyNoteTextBox.trimmedText("note\u{200B}") == "note\u{200B}")
        #expect(StickyNoteTextBox.trimmedText("no\u{200B}te") == "no\u{200B}te")
        #expect(StickyNoteTextBox.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(StickyNoteTextBox.trimmedText("") == "")
        #expect(StickyNoteTextBox.trimmedText("\u{000B}note") == "\u{000B}note")
        #expect(StickyNoteTextBox.trimmedText("\u{3000}note") == "\u{3000}note")
        #expect(StickyNoteTextBox.trimmedText(" \tnote\r\n") == "note")
        #expect(StickyNoteTextBox.trimmedText("\u{00A0}note\u{00A0}") == "note")
        #expect(StickyNoteTextBox.trimmedText("note") == "note")
        #expect(StickyNoteTextBox.trimmedText("\n") == "")
        #expect(StickyNoteTextBox.trimmedText("\r") == "")
        #expect(StickyNoteTextBox.trimmedText("\n\u{200B}\r") == "\u{200B}")
        #expect(StickyNoteTextBox.trimmedText("\n\u{200B}\n") == "\u{200B}")
        #expect(StickyNoteTextBox.trimmedText("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(StickyNoteTextBox.trimmedText("\u{3000}") == "\u{3000}")
        #expect(StickyNoteTextBox.trimmedText("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysInTheStickyNote() {
        #expect(sticky("\u{200B}") == .stickyNew(text: "\u{200B}"))
        #expect(sticky(" \u{200B} ") == .stickyNew(text: "\u{200B}"))
        #expect(sticky("\n\u{200B}\n") == .stickyNew(text: "\u{200B}"))
        #expect(sticky("\u{00A0}\u{200B}\u{00A0}") == .stickyNew(text: "\u{200B}"))
        #expect(sticky("\t\u{200B}\n") == .stickyNew(text: "\u{200B}"))
        #expect(sticky("\u{200B}note") == .stickyNew(text: "\u{200B}note"))
        #expect(sticky("note\u{200B}") == .stickyNew(text: "note\u{200B}"))
        #expect(sticky("no\u{200B}te") == .stickyNew(text: "no\u{200B}te"))
        #expect(sticky("\u{3000}note") == .stickyNew(text: "\u{3000}note"))
        #expect(sticky("\u{000B}note") == .stickyNew(text: "\u{000B}note"))
        #expect(sticky("\u{3000}") == .stickyNew(text: "\u{3000}"))
        #expect(sticky("\u{000B}") == .stickyNew(text: "\u{000B}"))
        #expect(sticky("\n\u{200B}\r") == .stickyNew(text: "\u{200B}"))
        #expect(noteNew("\u{200B}") == .stickyNew(text: "\u{200B}"))
        #expect(sticky("note") == .stickyNew(text: "note"))
        #expect(sticky("Buy milk") == .stickyNew(text: "Buy milk"))
        #expect(sticky(" \tnote\r\n") == .stickyNew(text: "note"))
        #expect(sticky("\u{00A0}note\u{00A0}") == .stickyNew(text: "note"))
        #expect(sticky("\nnote\n") == .stickyNew(text: "note"))
        #expect(sticky("\rnote\r") == .stickyNew(text: "note"))
        #expect(sticky("\tnote\t") == .stickyNew(text: "note"))
        #expect(sticky("") == .stickyNew(text: nil))
        #expect(sticky("   ") == .stickyNew(text: nil))
        #expect(sticky("\t") == .stickyNew(text: nil))
        #expect(sticky("\n") == .stickyNew(text: nil))
        #expect(sticky("\r") == .stickyNew(text: nil))
        #expect(sticky("\u{00A0}") == .stickyNew(text: nil))
        #expect(sticky(" \t\n\r\u{00A0}") == .stickyNew(text: nil))
        #expect(link("zeus://sticky") == .stickyNew(text: nil))
        #expect(link("zeus://sticky/new") == .stickyNew(text: nil))
        #expect(link("zeus://note/new") == .stickyNew(text: nil))

        #expect(chat("\u{200B}") == .chatOpen(prefill: nil))
        #expect(chat(" \u{200B} ") == .chatOpen(prefill: nil))
        #expect(chat("\n\u{200B}\n") == .chatOpen(prefill: nil))
        #expect(chat("\u{00A0}\u{200B}\u{00A0}") == .chatOpen(prefill: nil))
        #expect(chat("\t\u{200B}\n") == .chatOpen(prefill: nil))
        #expect(chat("\u{3000}") == .chatOpen(prefill: nil))
        #expect(chat("\u{000B}") == .chatOpen(prefill: nil))
        #expect(chat("\u{200B}hello") == .chatOpen(prefill: "hello"))
        #expect(chat("hello\u{200B}") == .chatOpen(prefill: "hello"))
        #expect(chat(" \thello\r\n") == .chatOpen(prefill: "hello"))
        #expect(chat("Plan my day") == .chatOpen(prefill: "Plan my day"))
        #expect(link("zeus://chat") == .chatOpen(prefill: nil))
        #expect(link("zeus://chat/open?text=Plan%20my%20day") == .chatOpen(prefill: "Plan my day"))
    }

    private func sticky(_ text: String) -> ZeusDeepLink? {
        linked(host: "sticky", path: "/new", text: text)
    }

    private func noteNew(_ text: String) -> ZeusDeepLink? {
        linked(host: "note", path: "/new", text: text)
    }

    private func chat(_ text: String) -> ZeusDeepLink? {
        linked(host: "chat", path: "/open", text: text)
    }

    private func linked(host: String, path: String, text: String) -> ZeusDeepLink? {
        var parts = URLComponents()
        parts.scheme = "zeus"
        parts.host = host
        parts.path = path
        parts.queryItems = [URLQueryItem(name: "text", value: text)]
        guard let url = parts.url else { return nil }
        return ZeusDeepLink.parse(url)
    }

    private func link(_ string: String) -> ZeusDeepLink? {
        guard let url = URL(string: string) else { return nil }
        return ZeusDeepLink.parse(url)
    }
}

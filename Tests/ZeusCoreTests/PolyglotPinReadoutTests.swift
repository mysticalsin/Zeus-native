import Testing
@testable import ZeusCore

@Suite("Polyglot pin readout")
struct PolyglotPinReadoutTests {
    private func context(tab: Bool = true, pinned: Bool = false, autoHide: Bool = true) -> PolyglotPinContext {
        PolyglotPinContext(isPolyglotTabSelected: tab, isPinned: pinned, autoHideEnabled: autoHide)
    }

    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PolyglotPinReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PolyglotPinReadout.blankScalars.count == 5)
        #expect(PolyglotPinReadout.blankScalars.contains(" "))
        #expect(PolyglotPinReadout.blankScalars.contains("\t"))
        #expect(PolyglotPinReadout.blankScalars.contains("\n"))
        #expect(PolyglotPinReadout.blankScalars.contains("\r"))
        #expect(PolyglotPinReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PolyglotPinReadout.blankScalars.contains("\u{200B}"))
        #expect(!PolyglotPinReadout.blankScalars.contains("\u{000B}"))
        #expect(!PolyglotPinReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PolyglotPinReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PolyglotPinReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PolyglotPinReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PolyglotPinReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PolyglotPinReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PolyglotPinReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PolyglotPinReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PolyglotPinReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PolyglotPinReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PolyglotPinReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PolyglotPinReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PolyglotPinReadout.trimmedNote("") == "")
        #expect(PolyglotPinReadout.trimmedNote(" lid ") == "lid")
        #expect(PolyglotPinReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aBarThatStaysOpenStaysQuietAndThePageNameIsNotRead() {
        let pinned = context(pinned: true)
        #expect(PolyglotPinReadout.title(trigger: .pointerExited, context: pinned, note: "Secret Buds") == "")
        #expect(PolyglotPinReadout.title(trigger: .clickedOutside, context: pinned, note: "\u{200B}") == "")
        #expect(PolyglotPinReadout.title(trigger: .pointerExited, context: context(autoHide: false), note: "Secret Buds") == "")
        #expect(PolyglotPinPolicy.pinReadout(trigger: .pointerExited, context: pinned, note: "Secret Buds") == "")
        let dismissed = PolyglotPinReadout.title(trigger: .explicitDismiss, context: pinned, note: "")
        #expect(dismissed == "Dismissed")
        #expect(!dismissed.contains("Secret"))
    }

    @Test func anExplicitDismissSpeaksDismissed() {
        let pinned = context(pinned: true, autoHide: false)
        #expect(PolyglotPinReadout.title(trigger: .explicitDismiss, context: pinned, note: " \t\n\r\u{00A0}") == "Dismissed")
        #expect(PolyglotPinReadout.title(trigger: .explicitDismiss, context: pinned, note: " lid ") == "Dismissed lid")
        #expect(PolyglotPinReadout.title(trigger: .explicitDismiss, context: pinned, note: "\u{200B}") == "Dismissed \u{200B}")
        #expect(PolyglotPinReadout.title(trigger: .explicitDismiss, context: context(pinned: false), note: " \u{200B} ") == "Dismissed \u{200B}")
        #expect(PolyglotPinPolicy.pinReadout(trigger: .explicitDismiss, context: pinned, note: "\t\u{200B}\n") == "Dismissed \u{200B}")
    }

    @Test func aClickOutsideSpeaksOutside() {
        let open = context(pinned: false)
        #expect(PolyglotPinReadout.title(trigger: .clickedOutside, context: open, note: "") == "Outside")
        #expect(PolyglotPinReadout.title(trigger: .clickedOutside, context: open, note: "lid") == "Outside lid")
        #expect(PolyglotPinReadout.title(trigger: .clickedOutside, context: open, note: "\u{000B}") == "Outside \u{000B}")
        #expect(PolyglotPinReadout.title(trigger: .clickedOutside, context: context(tab: false, pinned: true), note: "\n\u{200B}\r") == "Outside \u{200B}")
        #expect(PolyglotPinPolicy.pinReadout(trigger: .clickedOutside, context: open, note: "\u{000B}lid") == "Outside \u{000B}lid")
    }

    @Test func aScheduledCloseSpeaksSoon() {
        let open = context(pinned: false)
        #expect(PolyglotPinReadout.title(trigger: .pointerExited, context: open, note: "") == "Soon")
        #expect(PolyglotPinReadout.title(trigger: .pointerExited, context: open, note: " \t\n\r\u{00A0}") == "Soon")
        #expect(PolyglotPinReadout.title(trigger: .pointerExited, context: open, note: "\u{3000}") == "Soon \u{3000}")
        #expect(PolyglotPinReadout.title(trigger: .pointerExited, context: context(tab: false, pinned: true), note: "\u{00A0}\u{3000}\u{00A0}") == "Soon \u{3000}")
        #expect(PolyglotPinPolicy.pinReadout(trigger: .pointerExited, context: open, note: "\u{3000}lid") == "Soon \u{3000}lid")
    }
}

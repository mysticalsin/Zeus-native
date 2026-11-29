import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the id trim inside `VoiceProviderSelectionMachine.reduce`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Provider selection id box")
struct ProviderSelectionIDBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ProviderSelectionIDBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ProviderSelectionIDBox.blankScalars.count == 5)
        #expect(ProviderSelectionIDBox.blankScalars.contains(" "))
        #expect(ProviderSelectionIDBox.blankScalars.contains("\t"))
        #expect(ProviderSelectionIDBox.blankScalars.contains("\n"))
        #expect(ProviderSelectionIDBox.blankScalars.contains("\r"))
        #expect(ProviderSelectionIDBox.blankScalars.contains("\u{00A0}"))
        #expect(!ProviderSelectionIDBox.blankScalars.contains("\u{200B}"))
        #expect(!ProviderSelectionIDBox.blankScalars.contains("\u{000B}"))
        #expect(!ProviderSelectionIDBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedID() {
        #expect(ProviderSelectionIDBox.trimmedID("\u{200B}") == "\u{200B}")
        #expect(ProviderSelectionIDBox.trimmedID(" \u{200B} ") == "\u{200B}")
        #expect(ProviderSelectionIDBox.trimmedID("\t\u{200B}\n") == "\u{200B}")
        #expect(ProviderSelectionIDBox.trimmedID("\u{200B}eleven") == "\u{200B}eleven")
        #expect(ProviderSelectionIDBox.trimmedID("eleven\u{200B}") == "eleven\u{200B}")
        #expect(ProviderSelectionIDBox.trimmedID("ele\u{200B}ven") == "ele\u{200B}ven")
        #expect(ProviderSelectionIDBox.trimmedID(" \t\n\r\u{00A0}") == "")
        #expect(ProviderSelectionIDBox.trimmedID("") == "")
        #expect(ProviderSelectionIDBox.trimmedID("\u{000B}eleven") == "\u{000B}eleven")
        #expect(ProviderSelectionIDBox.trimmedID("\u{3000}eleven") == "\u{3000}eleven")
        #expect(ProviderSelectionIDBox.trimmedID(" \televen\r\n") == "eleven")
        #expect(ProviderSelectionIDBox.trimmedID("\u{00A0}eleven\u{00A0}") == "eleven")
        #expect(ProviderSelectionIDBox.trimmedID("eleven") == "eleven")
        #expect(ProviderSelectionIDBox.trimmedID("\n") == "")
        #expect(ProviderSelectionIDBox.trimmedID("\r") == "")
        #expect(ProviderSelectionIDBox.trimmedID("\n\u{200B}\r") == "\u{200B}")
        #expect(ProviderSelectionIDBox.trimmedID("\n\u{200B}\n") == "\u{200B}")
        #expect(ProviderSelectionIDBox.trimmedID("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ProviderSelectionIDBox.trimmedID("\u{200B}local") == "\u{200B}local")
        #expect(ProviderSelectionIDBox.trimmedID("local\u{200B}") == "local\u{200B}")
        #expect(ProviderSelectionIDBox.trimmedID("\u{3000}") == "\u{3000}")
        #expect(ProviderSelectionIDBox.trimmedID("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysInTheSelectedID() {
        #expect(selected("\u{200B}") == .provider("\u{200B}"))
        #expect(selected(" \u{200B} ") == .provider("\u{200B}"))
        #expect(selected("\n\u{200B}\n") == .provider("\u{200B}"))
        #expect(selected("\u{00A0}\u{200B}\u{00A0}") == .provider("\u{200B}"))
        #expect(selected("\t\u{200B}\n") == .provider("\u{200B}"))
        #expect(selected("\u{200B}eleven") == .provider("\u{200B}eleven"))
        #expect(selected("eleven\u{200B}") == .provider("eleven\u{200B}"))
        #expect(selected("ele\u{200B}ven") == .provider("ele\u{200B}ven"))
        #expect(selected("\u{3000}eleven") == .provider("\u{3000}eleven"))
        #expect(selected("\u{000B}eleven") == .provider("\u{000B}eleven"))
        #expect(selected("\u{200B}local") == .provider("\u{200B}local"))
        #expect(selected("local\u{200B}") == .provider("local\u{200B}"))
        #expect(selected("\u{3000}") == .provider("\u{3000}"))
        #expect(selected("\u{000B}") == .provider("\u{000B}"))
        #expect(selected("eleven") == .provider("eleven"))
        #expect(selected(" \televen\r\n") == .provider("eleven"))
        #expect(selected("\u{00A0}eleven\u{00A0}") == .provider("eleven"))
        #expect(selected("\neleven\n") == .provider("eleven"))
        #expect(selected("\releven\r") == .provider("eleven"))
        #expect(selected("\televen\t") == .provider("eleven"))
        #expect(selected("local") == .local)
        #expect(selected(" local ") == .local)
        #expect(selected(" \tlocal\r\n") == .local)
        #expect(selected("\u{00A0}local\u{00A0}") == .local)
        #expect(selected("") == .local)
        #expect(selected("   ") == .local)
        #expect(selected("\t") == .local)
        #expect(selected("\n") == .local)
        #expect(selected("\r") == .local)
        #expect(selected("\u{00A0}") == .local)
        #expect(selected(" \t\n\r\u{00A0}") == .local)
        #expect(selected("\n\u{200B}\r") == .provider("\u{200B}"))
    }

    private func selected(_ id: String) -> VoiceProviderChoice {
        var machine = VoiceProviderSelectionMachine()
        machine.reduce(.select(id))
        return machine.choice
    }
}

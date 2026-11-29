import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the flag trim inside `VoiceProviderE2E.isEnabled`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Provider e2e flag box")
struct VoiceProviderE2EFlagBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(VoiceProviderE2EFlagBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(VoiceProviderE2EFlagBox.blankScalars.count == 5)
        #expect(VoiceProviderE2EFlagBox.blankScalars.contains(" "))
        #expect(VoiceProviderE2EFlagBox.blankScalars.contains("\t"))
        #expect(VoiceProviderE2EFlagBox.blankScalars.contains("\n"))
        #expect(VoiceProviderE2EFlagBox.blankScalars.contains("\r"))
        #expect(VoiceProviderE2EFlagBox.blankScalars.contains("\u{00A0}"))
        #expect(!VoiceProviderE2EFlagBox.blankScalars.contains("\u{200B}"))
        #expect(!VoiceProviderE2EFlagBox.blankScalars.contains("\u{000B}"))
        #expect(!VoiceProviderE2EFlagBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedFlag() {
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\u{200B}") == "\u{200B}")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag(" \u{200B} ") == "\u{200B}")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\t\u{200B}\n") == "\u{200B}")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\u{200B}1") == "\u{200B}1")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("1\u{200B}") == "1\u{200B}")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("f\u{200B}ail") == "f\u{200B}ail")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag(" \t\n\r\u{00A0}") == "")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("") == "")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\u{000B}1") == "\u{000B}1")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\u{3000}1") == "\u{3000}1")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag(" \t1\r\n") == "1")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\u{00A0}1\u{00A0}") == "1")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("1") == "1")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("fail") == "fail")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag(" \tfail\r\n") == "fail")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\n") == "")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\r") == "")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\n\u{200B}\r") == "\u{200B}")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\n\u{200B}\n") == "\u{200B}")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\u{200B}fail") == "\u{200B}fail")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("fail\u{200B}") == "fail\u{200B}")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\u{3000}") == "\u{3000}")
        #expect(VoiceProviderE2EFlagBox.trimmedFlag("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheEnabledFlag() {
        #expect(enabled("\u{200B}1") == false)
        #expect(enabled("1\u{200B}") == false)
        #expect(enabled("\u{200B}fail") == false)
        #expect(enabled("fail\u{200B}") == false)
        #expect(enabled("\u{3000}1") == false)
        #expect(enabled("\u{000B}1") == false)
        #expect(enabled("\u{3000}fail") == false)
        #expect(enabled("\u{000B}fail") == false)
        #expect(enabled("\n\u{200B}1\r") == false)
        #expect(enabled(" \u{200B}fail ") == false)
        #expect(enabled("\u{200B}") == false)
        #expect(enabled(" \u{200B} ") == false)
        #expect(enabled("\n\u{200B}\n") == false)
        #expect(enabled("\u{00A0}\u{200B}\u{00A0}") == false)
        #expect(enabled("\t\u{200B}\n") == false)
        #expect(enabled("\u{3000}") == false)
        #expect(enabled("\u{000B}") == false)
        #expect(enabled("\n\u{200B}\r") == false)
        #expect(enabled("f\u{200B}ail") == false)
        #expect(enabled("1") == true)
        #expect(enabled("fail") == true)
        #expect(enabled(" \t1\r\n") == true)
        #expect(enabled("\u{00A0}1\u{00A0}") == true)
        #expect(enabled("\n1\n") == true)
        #expect(enabled("\r1\r") == true)
        #expect(enabled("\t1\t") == true)
        #expect(enabled(" \tfail\r\n") == true)
        #expect(enabled("\u{00A0}fail\u{00A0}") == true)
        #expect(enabled("\nfail\n") == true)
        #expect(enabled("\rfail\r") == true)
        #expect(enabled("\tfail\t") == true)
        #expect(enabled("") == false)
        #expect(enabled("   ") == false)
        #expect(enabled("\t") == false)
        #expect(enabled("\n") == false)
        #expect(enabled("\r") == false)
        #expect(enabled("\u{00A0}") == false)
        #expect(enabled(" \t\n\r\u{00A0}") == false)
        #expect(enabled("0") == false)
        #expect(enabled("FAIL") == false)
        #expect(VoiceProviderE2E.isEnabled([:]) == false)
        #expect(VoiceProviderE2E.isEnabled(["OTHER": "1"]) == false)
        #expect(fails("fail") == true)
        #expect(fails(" fail ") == true)
        #expect(fails("\u{200B}fail") == true)
        #expect(fails("\u{3000}fail") == true)
        #expect(fails("\u{000B}fail") == true)
        #expect(fails("1") == false)
        #expect(fails("\u{200B}") == false)
        #expect(fails("") == false)
    }

    private func enabled(_ raw: String) -> Bool {
        VoiceProviderE2E.isEnabled([VoiceProviderE2E.environmentName: raw])
    }

    private func fails(_ raw: String) -> Bool {
        VoiceProviderE2E.failsSynthesis([VoiceProviderE2E.environmentName: raw])
    }
}

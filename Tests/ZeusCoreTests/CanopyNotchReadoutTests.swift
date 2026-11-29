import Foundation
import Testing
@testable import ZeusCore

/// A Canopy notch decision stays quiet when the slot refuses it.
/// A levels charge keeps U+200B. Linux `CharacterSet.whitespacesAndNewlines` treats that scalar as blank.
@Suite("Canopy notch readout")
struct CanopyNotchReadoutTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(CanopyNotchReadout.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(CanopyNotchReadout.blankScalars.count == 5)
        #expect(CanopyNotchReadout.blankScalars.contains(" "))
        #expect(CanopyNotchReadout.blankScalars.contains("\t"))
        #expect(CanopyNotchReadout.blankScalars.contains("\n"))
        #expect(CanopyNotchReadout.blankScalars.contains("\r"))
        #expect(CanopyNotchReadout.blankScalars.contains("\u{00A0}"))
        #expect(!CanopyNotchReadout.blankScalars.contains("\u{200B}"))
        #expect(!CanopyNotchReadout.blankScalars.contains("\u{000B}"))
        #expect(!CanopyNotchReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedCharge() {
        #expect(CanopyNotchReadout.trimmedCharge("\u{200B}") == "\u{200B}")
        #expect(CanopyNotchReadout.trimmedCharge(" \u{200B} ") == "\u{200B}")
        #expect(CanopyNotchReadout.trimmedCharge("\t\u{200B}\n") == "\u{200B}")
        #expect(CanopyNotchReadout.trimmedCharge("\u{200B}80%") == "\u{200B}80%")
        #expect(CanopyNotchReadout.trimmedCharge("80%\u{200B}") == "80%\u{200B}")
        #expect(CanopyNotchReadout.trimmedCharge("8\u{200B}0%") == "8\u{200B}0%")
        #expect(CanopyNotchReadout.trimmedCharge(" \t\n\r\u{00A0}") == "")
        #expect(CanopyNotchReadout.trimmedCharge("") == "")
        #expect(CanopyNotchReadout.trimmedCharge("\u{000B}80%") == "\u{000B}80%")
        #expect(CanopyNotchReadout.trimmedCharge("\u{3000}80%") == "\u{3000}80%")
        #expect(CanopyNotchReadout.trimmedCharge(" \t80%\r\n") == "80%")
        #expect(CanopyNotchReadout.trimmedCharge("\u{00A0}80%\u{00A0}") == "80%")
        #expect(CanopyNotchReadout.trimmedCharge("80%") == "80%")
        #expect(CanopyNotchReadout.trimmedCharge("\n") == "")
        #expect(CanopyNotchReadout.trimmedCharge("\r") == "")
        #expect(CanopyNotchReadout.trimmedCharge("\n\u{200B}\r") == "\u{200B}")
        #expect(CanopyNotchReadout.trimmedCharge("\n\u{200B}\n") == "\u{200B}")
        #expect(CanopyNotchReadout.trimmedCharge("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CanopyNotchReadout.trimmedCharge("\u{3000}") == "\u{3000}")
        #expect(CanopyNotchReadout.trimmedCharge("\u{000B}") == "\u{000B}")
        #expect(CanopyNotchReadout.trimmedCharge("8\n0") == "8\n0")
    }

    @Test func aRefusalStaysQuietAndAShownCueNamesTheKind() {
        #expect(CanopyNotchReadout.title(shown: false, kind: .connected) == nil)
        #expect(CanopyNotchReadout.title(shown: false, kind: .disconnected, charge: "80%") == nil)
        #expect(CanopyNotchReadout.title(shown: false, kind: .levels, charge: "\u{200B}") == nil)
        #expect(CanopyNotchReadout.title(shown: true, kind: .connected) == "Connected")
        #expect(CanopyNotchReadout.title(shown: true, kind: .connected, charge: "80%") == "Connected")
        #expect(CanopyNotchReadout.title(shown: true, kind: .disconnected) == "Disconnected")
        #expect(CanopyNotchReadout.title(shown: true, kind: .disconnected, charge: "\u{200B}") == "Disconnected")
        #expect(CanopyNotchReadout.title(shown: true, kind: .levels) == "Levels")
        #expect(CanopyNotchReadout.title(shown: true, kind: .levels, charge: " \t\n\r\u{00A0}") == "Levels")
        #expect(CanopyNotchReadout.title(shown: true, kind: .levels, charge: " 80% ") == "Levels 80%")
        #expect(CanopyNotchReadout.title(shown: true, kind: .levels, charge: "\u{200B}") == "Levels \u{200B}")
        #expect(CanopyNotchReadout.title(shown: true, kind: .levels, charge: " \u{200B} ") == "Levels \u{200B}")
        #expect(CanopyNotchReadout.title(shown: true, kind: .levels, charge: "\u{000B}") == "Levels \u{000B}")
        #expect(CanopyNotchReadout.title(shown: true, kind: .levels, charge: "\u{3000}") == "Levels \u{3000}")
        #expect(CanopyNotchReadout.title(shown: true, kind: .levels, charge: "\u{00A0}80%\u{00A0}") == "Levels 80%")
        #expect(EarbudsNotchCue.canopyReadout(shown: false, kind: .levels, charge: "80%") == nil)
        #expect(EarbudsNotchCue.canopyReadout(shown: true, kind: .connected) == "Connected")
        #expect(EarbudsNotchCue.canopyReadout(shown: true, kind: .levels, charge: "\u{200B}80%") == "Levels \u{200B}80%")
    }
}

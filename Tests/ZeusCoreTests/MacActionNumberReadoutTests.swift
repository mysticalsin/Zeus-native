import Testing
@testable import ZeusCore

@Suite("Mac action number readout")
struct MacActionNumberReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(MacActionNumberReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(MacActionNumberReadout.blankScalars.count == 5)
        #expect(MacActionNumberReadout.blankScalars.contains(" "))
        #expect(MacActionNumberReadout.blankScalars.contains("\t"))
        #expect(MacActionNumberReadout.blankScalars.contains("\n"))
        #expect(MacActionNumberReadout.blankScalars.contains("\r"))
        #expect(MacActionNumberReadout.blankScalars.contains("\u{00A0}"))
        #expect(!MacActionNumberReadout.blankScalars.contains("\u{200B}"))
        #expect(!MacActionNumberReadout.blankScalars.contains("\u{000B}"))
        #expect(!MacActionNumberReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(MacActionNumberReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(MacActionNumberReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(MacActionNumberReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(MacActionNumberReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(MacActionNumberReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(MacActionNumberReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(MacActionNumberReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(MacActionNumberReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(MacActionNumberReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(MacActionNumberReadout.trimmedNote("a\nb") == "a\nb")
        #expect(MacActionNumberReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(MacActionNumberReadout.trimmedNote("") == "")
        #expect(MacActionNumberReadout.trimmedNote(" lid ") == "lid")
        #expect(MacActionNumberReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aUsableNumberStaysQuietAndThePayloadIsNotRead() {
        #expect(MacActionNumberReadout.title(field: .integer, value: .number(-1920), note: "Secret Buds") == "")
        #expect(MacActionNumberReadout.title(field: .integer, value: .string("1080"), note: "\u{200B}") == "")
        #expect(MacActionNumberReadout.title(field: .screen, value: .number(2), note: "Secret Buds") == "")
        #expect(MacActionNumberReadout.title(field: .screen, value: .string("1"), note: "Secret Buds") == "")
        #expect(MacActionNumberReadout.title(field: .scroll, value: .number(0), note: "Secret Buds") == "")
        #expect(MacActionNumberReadout.title(field: .scroll, value: .number(Double(Int32.min)), note: "Secret Buds") == "")
        #expect(MacActionNumberReadout.title(field: .scroll, value: .number(Double(Int32.max)), note: "Secret Buds") == "")
        #expect(MacActionNumbers.actionNumberReadout(field: .integer, value: .number(1), note: "Secret Buds") == "")
        let quiet = MacActionNumberReadout.title(field: .screen, value: .number(1), note: "")
        #expect(quiet == "")
        #expect(!quiet.contains("Secret"))
        #expect(!quiet.contains("0"))
    }

    @Test func aNonNumberSpeaksAndANoteKeepsTheThreeScalars() {
        #expect(MacActionNumberReadout.title(field: .integer, value: .null, note: " \t\n\r\u{00A0}") == "Not a number")
        #expect(MacActionNumberReadout.title(field: .integer, value: .bool(true), note: " lid ") == "Not a number lid")
        #expect(MacActionNumberReadout.title(field: .screen, value: .string("not a number"), note: "\u{200B}") == "Not a number \u{200B}")
        #expect(MacActionNumberReadout.title(field: .scroll, value: .number(.nan), note: " \u{200B} ") == "Not a number \u{200B}")
        #expect(MacActionNumberReadout.title(field: .integer, value: .number(.infinity), note: "\t\u{200B}\n") == "Not a number \u{200B}")
        #expect(MacActionNumbers.actionNumberReadout(field: .screen, value: .array([]), note: "\n\u{200B}\r") == "Not a number \u{200B}")
        #expect(MacActionNumberReadout.title(field: .scroll, value: .object([:]), note: "") == "Not a number")
        let spoken = MacActionNumberReadout.title(field: .integer, value: .null, note: "")
        #expect(spoken == "Not a number")
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("0"))
    }

    @Test func aFractionalNumberSpeaksNotWhole() {
        #expect(MacActionNumberReadout.title(field: .integer, value: .number(10.5), note: "") == "Not whole")
        #expect(MacActionNumberReadout.title(field: .screen, value: .number(1.5), note: "lid") == "Not whole lid")
        #expect(MacActionNumberReadout.title(field: .scroll, value: .number(0.5), note: "\u{000B}") == "Not whole \u{000B}")
        #expect(MacActionNumberReadout.title(field: .integer, value: .number(1e300), note: "\n\u{200B}\r") == "Not whole \u{200B}")
        #expect(MacActionNumbers.actionNumberReadout(field: .screen, value: .string("10.5"), note: "\u{000B}lid") == "Not whole \u{000B}lid")
        let spoken = MacActionNumberReadout.title(field: .integer, value: .number(10.5), note: "")
        #expect(!spoken.contains("10"))
        #expect(!spoken.contains("0"))
    }

    @Test func aNonPositiveScreenSpeaksNotAScreen() {
        #expect(MacActionNumberReadout.title(field: .screen, value: .number(0), note: "") == "Not a screen")
        #expect(MacActionNumberReadout.title(field: .screen, value: .number(-1), note: " \t\n\r\u{00A0}") == "Not a screen")
        #expect(MacActionNumberReadout.title(field: .screen, value: .string("0"), note: "lid") == "Not a screen lid")
        #expect(MacActionNumberReadout.title(field: .screen, value: .number(0), note: "\u{3000}") == "Not a screen \u{3000}")
        #expect(MacActionNumberReadout.title(field: .screen, value: .number(-1920), note: "\u{00A0}\u{3000}\u{00A0}") == "Not a screen \u{3000}")
        #expect(MacActionNumbers.actionNumberReadout(field: .screen, value: .number(0), note: "\u{3000}lid") == "Not a screen \u{3000}lid")
        let spoken = MacActionNumberReadout.title(field: .screen, value: .number(0), note: "")
        #expect(!spoken.contains("0"))
        #expect(!spoken.contains("Secret"))
    }

    @Test func aScrollOutsideInt32SpeaksTooWide() {
        let above = Double(Int32.max) + 1
        let below = Double(Int32.min) - 1
        #expect(MacActionNumberReadout.title(field: .scroll, value: .number(above), note: "") == "Too wide")
        #expect(MacActionNumberReadout.title(field: .scroll, value: .number(below), note: " \t\n\r\u{00A0}") == "Too wide")
        #expect(MacActionNumberReadout.title(field: .scroll, value: .number(above), note: "lid") == "Too wide lid")
        #expect(MacActionNumberReadout.title(field: .scroll, value: .number(below), note: "\u{3000}") == "Too wide \u{3000}")
        #expect(MacActionNumbers.actionNumberReadout(field: .scroll, value: .number(above), note: "\u{00A0}\u{200B}\u{00A0}") == "Too wide \u{200B}")
        let spoken = MacActionNumberReadout.title(field: .scroll, value: .number(above), note: "")
        #expect(!spoken.contains("2147"))
        #expect(!spoken.contains("0"))
    }
}

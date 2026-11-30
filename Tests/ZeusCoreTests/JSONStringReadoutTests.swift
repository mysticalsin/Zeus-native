import Testing
@testable import ZeusCore

private let helloField = JSONValue.object(["title": .string("Hello")])

@Suite("JSON string readout")
struct JSONStringReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(JSONStringReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(JSONStringReadout.blankScalars.count == 5)
        #expect(JSONStringReadout.blankScalars.contains(" "))
        #expect(JSONStringReadout.blankScalars.contains("\t"))
        #expect(JSONStringReadout.blankScalars.contains("\n"))
        #expect(JSONStringReadout.blankScalars.contains("\r"))
        #expect(JSONStringReadout.blankScalars.contains("\u{00A0}"))
        #expect(!JSONStringReadout.blankScalars.contains("\u{200B}"))
        #expect(!JSONStringReadout.blankScalars.contains("\u{000B}"))
        #expect(!JSONStringReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(JSONStringReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(JSONStringReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(JSONStringReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(JSONStringReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(JSONStringReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(JSONStringReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(JSONStringReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(JSONStringReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(JSONStringReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(JSONStringReadout.trimmedNote("a\nb") == "a\nb")
        #expect(JSONStringReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(JSONStringReadout.trimmedNote("") == "")
        #expect(JSONStringReadout.trimmedNote(" lid ") == "lid")
        #expect(JSONStringReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aPresentStringStaysQuietAndTheTextIsNotRead() {
        #expect(helloField["title"]?.stringValue == "Hello")
        let quiet = JSONStringReadout.title(value: helloField, key: "title", note: "Secret Buds")
        #expect(quiet == "")
        #expect(!quiet.contains("Hello"))
        #expect(!quiet.contains("Secret"))
        #expect(JSONStringReadout.title(value: helloField, key: " title ", note: "\u{200B}") == "")
        #expect(JSONStringReadout.title(value: helloField, key: "\u{00A0}title\u{00A0}", note: "lid") == "")
        #expect(JSONStringReadout.title(value: helloField, key: "\ntitle\r", note: "Secret Buds") == "")
        #expect(JSONValue.stringReadout(helloField, key: "title", note: "Secret Buds") == "")
    }

    @Test func aBlankKeySpeaksNoKeyAndKeepsTheThreeScalars() {
        #expect(JSONStringReadout.title(value: helloField, key: "", note: "") == "No key")
        #expect(JSONStringReadout.title(value: helloField, key: " \t\n\r\u{00A0}", note: " \t\n\r\u{00A0}") == "No key")
        #expect(JSONStringReadout.title(value: helloField, key: " ", note: "\u{200B}") == "No key \u{200B}")
        #expect(JSONStringReadout.title(value: helloField, key: "\t", note: " \u{200B} ") == "No key \u{200B}")
        #expect(JSONStringReadout.title(value: helloField, key: "\n", note: "\t\u{200B}\n") == "No key \u{200B}")
        #expect(JSONValue.stringReadout(helloField, key: "\u{00A0}", note: "\n\u{200B}\r") == "No key \u{200B}")
        #expect(JSONStringReadout.title(value: helloField, key: "\r", note: "\u{000B}") == "No key \u{000B}")
        #expect(JSONStringReadout.title(value: helloField, key: " \n ", note: "\n\u{200B}\n") == "No key \u{200B}")
        #expect(JSONStringReadout.title(value: helloField, key: "\u{00A0}", note: "\u{00A0}\u{200B}\u{00A0}") == "No key \u{200B}")
    }

    @Test func aMissingFieldSpeaksMissing() {
        let missing = JSONStringReadout.title(value: helloField, key: "absent", note: "")
        #expect(missing == "Missing")
        #expect(!missing.contains("absent"))
        #expect(JSONStringReadout.title(value: helloField, key: "absent", note: " lid ") == "Missing lid")
        #expect(JSONStringReadout.title(value: .object(["title": .null]), key: "title", note: "") == "Missing")
        #expect(JSONStringReadout.title(value: .object(["title": .number(42)]), key: "title", note: "") == "Missing")
        #expect(!JSONStringReadout.title(value: .object(["title": .number(42)]), key: "title", note: "").contains("42"))
        #expect(JSONStringReadout.title(value: helloField, key: "\u{200B}", note: "") == "Missing")
        #expect(JSONStringReadout.title(value: helloField, key: " \u{200B} ", note: "") == "Missing")
        #expect(JSONStringReadout.title(value: helloField, key: "\t\u{200B}\n", note: "") == "Missing")
        #expect(JSONStringReadout.title(value: helloField, key: "\u{200B}title", note: "") == "Missing")
        #expect(!JSONStringReadout.title(value: helloField, key: "\u{200B}title", note: "").contains("title"))
        #expect(JSONValue.stringReadout(helloField, key: "absent", note: "\t\u{200B}\n") == "Missing \u{200B}")
    }

    @Test func aKeptScalarIsNotABlankString() {
        #expect(JSONStringReadout.title(value: .object(["title": .string("")]), key: "title", note: "") == "Empty")
        #expect(JSONStringReadout.title(value: .object(["title": .string(" \t\n\r\u{00A0}")]), key: "title", note: "") == "Empty")
        #expect(JSONStringReadout.title(value: .object(["title": .string("")]), key: "title", note: " lid ") == "Empty lid")
        #expect(JSONStringReadout.title(value: .object(["title": .string("\u{200B}")]), key: "title", note: "") == "")
        #expect(JSONStringReadout.title(value: .object(["title": .string("\u{000B}")]), key: "title", note: "") == "")
        #expect(JSONStringReadout.title(value: .object(["title": .string("\u{3000}")]), key: "title", note: "") == "")
        #expect(JSONStringReadout.title(value: helloField, key: "absent", note: "\u{000B}") == "Missing \u{000B}")
        #expect(JSONStringReadout.title(value: helloField, key: "absent", note: "\n\u{200B}\r") == "Missing \u{200B}")
        #expect(JSONStringReadout.title(value: helloField, key: "absent", note: "\u{3000}") == "Missing \u{3000}")
        #expect(JSONStringReadout.title(value: helloField, key: "absent", note: "\u{00A0}\u{3000}\u{00A0}") == "Missing \u{3000}")
        #expect(JSONValue.stringReadout(helloField, key: "\u{3000}", note: "lid") == "Missing lid")
        #expect(JSONValue.stringReadout(helloField, key: "\u{000B}", note: "\u{3000}lid") == "Missing \u{3000}lid")
    }
}

import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the secret trim inside `ProviderLog.record`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Provider log secret box")
struct ProviderLogSecretBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ProviderLogSecretBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ProviderLogSecretBox.blankScalars.count == 5)
        #expect(ProviderLogSecretBox.blankScalars.contains(" "))
        #expect(ProviderLogSecretBox.blankScalars.contains("\t"))
        #expect(ProviderLogSecretBox.blankScalars.contains("\n"))
        #expect(ProviderLogSecretBox.blankScalars.contains("\r"))
        #expect(ProviderLogSecretBox.blankScalars.contains("\u{00A0}"))
        #expect(!ProviderLogSecretBox.blankScalars.contains("\u{200B}"))
        #expect(!ProviderLogSecretBox.blankScalars.contains("\u{000B}"))
        #expect(!ProviderLogSecretBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedSecret() {
        #expect(ProviderLogSecretBox.trimmedSecret("\u{200B}") == "\u{200B}")
        #expect(ProviderLogSecretBox.trimmedSecret(" \u{200B} ") == "\u{200B}")
        #expect(ProviderLogSecretBox.trimmedSecret("\t\u{200B}\n") == "\u{200B}")
        #expect(ProviderLogSecretBox.trimmedSecret("\u{200B}abcd") == "\u{200B}abcd")
        #expect(ProviderLogSecretBox.trimmedSecret("abcd\u{200B}") == "abcd\u{200B}")
        #expect(ProviderLogSecretBox.trimmedSecret("ab\u{200B}cd") == "ab\u{200B}cd")
        #expect(ProviderLogSecretBox.trimmedSecret(" \t\n\r\u{00A0}") == "")
        #expect(ProviderLogSecretBox.trimmedSecret("") == "")
        #expect(ProviderLogSecretBox.trimmedSecret("\u{000B}abcd") == "\u{000B}abcd")
        #expect(ProviderLogSecretBox.trimmedSecret("\u{3000}abcd") == "\u{3000}abcd")
        #expect(ProviderLogSecretBox.trimmedSecret(" \tabcd\r\n") == "abcd")
        #expect(ProviderLogSecretBox.trimmedSecret("\u{00A0}abcd\u{00A0}") == "abcd")
        #expect(ProviderLogSecretBox.trimmedSecret("abcd") == "abcd")
        #expect(ProviderLogSecretBox.trimmedSecret("\n") == "")
        #expect(ProviderLogSecretBox.trimmedSecret("\r") == "")
        #expect(ProviderLogSecretBox.trimmedSecret("\n\u{200B}\r") == "\u{200B}")
        #expect(ProviderLogSecretBox.trimmedSecret("\n\u{200B}\n") == "\u{200B}")
        #expect(ProviderLogSecretBox.trimmedSecret("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysInTheLoggedSecret() {
        #expect(logged("seen=abcd", secrets: ["\u{200B}abcd"]) == "seen=abcd")
        #expect(logged("seen=abcd", secrets: ["abcd\u{200B}"]) == "seen=abcd")
        #expect(logged("seen=\u{200B}abcd", secrets: ["\u{200B}abcd"]) == "seen=\(mask)")
        #expect(logged("seen=abcd\u{200B}", secrets: ["abcd\u{200B}"]) == "seen=\(mask)")
        #expect(logged("seen=abcd", secrets: ["\u{3000}abcd"]) == "seen=abcd")
        #expect(logged("seen=abcd", secrets: ["\u{000B}abcd"]) == "seen=abcd")
        #expect(logged("seen=\u{3000}abcd", secrets: ["\u{3000}abcd"]) == "seen=\(mask)")
        #expect(logged("seen=\u{000B}abcd", secrets: ["\u{000B}abcd"]) == "seen=\(mask)")
        #expect(logged("seen=\u{200B}abc", secrets: ["\u{200B}abc"]) == "seen=\(mask)")
        #expect(logged("seen=ab%20cd", secrets: ["\u{200B}ab cd"]) == "seen=ab%20cd")
        #expect(logged("seen=%E2%80%8Babcd", secrets: ["\u{200B}abcd"]) == "seen=\(mask)")
        #expect(logged("seen=\u{200B}", secrets: ["\u{200B}"]) == "seen=\u{200B}")
        #expect(logged("seen=\u{200B}", secrets: [" \u{200B} "]) == "seen=\u{200B}")
        #expect(logged("seen=\u{200B}", secrets: ["\n\u{200B}\n"]) == "seen=\u{200B}")
        #expect(logged("seen=\u{200B}", secrets: ["\u{00A0}\u{200B}\u{00A0}"]) == "seen=\u{200B}")
        #expect(logged("seen=\u{200B}", secrets: ["\t\u{200B}\n"]) == "seen=\u{200B}")
        #expect(logged("seen=abcd", secrets: ["abcd"]) == "seen=\(mask)")
        #expect(logged("seen=abcd", secrets: [" \tabcd\r\n"]) == "seen=\(mask)")
        #expect(logged("seen=abcd", secrets: ["\u{00A0}abcd\u{00A0}"]) == "seen=\(mask)")
        #expect(logged("seen=abcd", secrets: ["\nabcd\n"]) == "seen=\(mask)")
        #expect(logged("seen=abcd", secrets: ["\rabcd\r"]) == "seen=\(mask)")
        #expect(logged("seen=abcd", secrets: ["\tabcd\t"]) == "seen=\(mask)")
        #expect(logged("seen=abc", secrets: ["abc"]) == "seen=abc")
        #expect(logged("seen=abc", secrets: [" \tabc\r\n"]) == "seen=abc")
        #expect(logged("seen=abcd", secrets: [""]) == "seen=abcd")
        #expect(logged("seen=abcd", secrets: ["   "]) == "seen=abcd")
        #expect(logged("seen=abcd", secrets: ["\t"]) == "seen=abcd")
        #expect(logged("seen=abcd", secrets: ["\n"]) == "seen=abcd")
        #expect(logged("seen=abcd", secrets: ["\r"]) == "seen=abcd")
        #expect(logged("seen=abcd", secrets: ["\u{00A0}"]) == "seen=abcd")
        #expect(logged("seen=abcd", secrets: [" \t\n\r\u{00A0}"]) == "seen=abcd")
        #expect(logged("a\nb", secrets: []) == "a b")
        #expect(logged("seen=ab\u{200B}cd", secrets: ["ab\u{200B}cd"]) == "seen=\(mask)")
        #expect(logged("seen=ab%20cd", secrets: ["ab cd"]) == "seen=\(mask)")
        #expect(logged("seen=ab cd", secrets: ["ab cd"]) == "seen=\(mask)")
        #expect(logged("key=secret\nnext", secrets: ["secret"]) == "key=\(mask) next")
        #expect(logged("token=ab%20cd", secrets: [" \tab cd\r\n"]) == "token=\(mask)")
        #expect(logged("seen=\u{200B}", secrets: ["abcd"]) == "seen=\u{200B}")
        #expect(logged("seen=abc", secrets: ["\u{200B}abc"]) == "seen=abc")
    }

    private var mask: String { String(repeating: "\u{2022}", count: 4) }

    private func logged(_ line: String, secrets: [String]) -> String {
        let box = LineBox()
        ProviderLog { box.text = $0 }.record(line, secrets: secrets)
        return box.text
    }
}

private final class LineBox: @unchecked Sendable {
    var text = ""
}

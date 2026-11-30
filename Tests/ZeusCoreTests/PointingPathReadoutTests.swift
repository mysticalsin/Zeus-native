import Testing
@testable import ZeusCore

@Suite("Pointing path readout")
struct PointingPathReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PointingPathReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PointingPathReadout.blankScalars.count == 5)
        #expect(PointingPathReadout.blankScalars.contains(" "))
        #expect(PointingPathReadout.blankScalars.contains("\t"))
        #expect(PointingPathReadout.blankScalars.contains("\n"))
        #expect(PointingPathReadout.blankScalars.contains("\r"))
        #expect(PointingPathReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PointingPathReadout.blankScalars.contains("\u{200B}"))
        #expect(!PointingPathReadout.blankScalars.contains("\u{000B}"))
        #expect(!PointingPathReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PointingPathReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PointingPathReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PointingPathReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PointingPathReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PointingPathReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PointingPathReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PointingPathReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PointingPathReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PointingPathReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PointingPathReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PointingPathReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PointingPathReadout.trimmedNote("") == "")
        #expect(PointingPathReadout.trimmedNote(" lane ") == "lane")
        #expect(PointingPathReadout.trimmedNote("\u{00A0}lane\u{00A0}") == "lane")
    }

    @Test func aNonFiniteClockStaysQuietAndTheSecondsAreNotRead() {
        let book = measuredBook()
        #expect(PointingPathReadout.title(path: .anthropicElevenLabs, now: .nan, note: "Secret Key") == "")
        #expect(PointingPathReadout.title(path: .openAI, now: .infinity, note: "\u{200B}") == "")
        #expect(PointingPathReadout.title(path: .zeusSetup, now: -.infinity, note: "Secret Key") == "")
        #expect(PointingProviderSelector.pathReadout(choice: .anthropicElevenLabs, credentials: [.anthropicElevenLabs], latency: book, now: .nan, note: "Secret Key") == "")
        let quiet = PointingProviderSelector.pathReadout(choice: .anthropicElevenLabs, credentials: [.anthropicElevenLabs], latency: book, now: .infinity, note: "Secret Key")
        #expect(quiet.isEmpty)
        #expect(!quiet.contains("0.42"))
        #expect(!quiet.contains("0.15"))
        #expect(!quiet.contains("Secret"))
        #expect(!quiet.contains("Key"))
        #expect(!quiet.contains("nan"))
    }

    @Test func anthropicSpeaksAnthropicAndDropsTheSeconds() {
        let book = measuredBook()
        #expect(PointingPathReadout.title(path: .anthropicElevenLabs, now: 0, note: " \t\n\r\u{00A0}") == "Anthropic")
        #expect(PointingPathReadout.title(path: .anthropicElevenLabs, now: 1, note: " lane ") == "Anthropic lane")
        #expect(PointingPathReadout.title(path: .anthropicElevenLabs, now: 1, note: "\u{200B}") == "Anthropic \u{200B}")
        #expect(PointingPathReadout.title(path: .anthropicElevenLabs, now: 1, note: " \u{200B} ") == "Anthropic \u{200B}")
        #expect(PointingProviderSelector.pathReadout(choice: .anthropicElevenLabs, credentials: [.anthropicElevenLabs], latency: book, now: 1, note: "\t\u{200B}\n") == "Anthropic \u{200B}")
        let spoken = PointingProviderSelector.pathReadout(choice: .anthropicElevenLabs, credentials: [.anthropicElevenLabs], latency: book, now: 2, note: "")
        #expect(spoken == "Anthropic")
        #expect(!spoken.contains("0.42"))
        #expect(!spoken.contains("0.57"))
        #expect(PointingProviderSelector.pathReadout(choice: .anthropicElevenLabs, credentials: [.anthropicElevenLabs], latency: book, now: 1, note: "") == "Anthropic")
        let named = PointingProviderSelector.pathReadout(choice: .auto, credentials: [.anthropicElevenLabs, .openAI, .zeusSetup], latency: book, now: 1, note: "")
        #expect(named == "Anthropic")
        #expect(!named.contains("0.15"))
    }

    @Test func openAIAndZeusSpeakTheirPaths() {
        #expect(PointingPathReadout.title(path: .openAI, now: 0, note: "") == "OpenAI")
        #expect(PointingPathReadout.title(path: .openAI, now: 1, note: "\u{000B}") == "OpenAI \u{000B}")
        #expect(PointingPathReadout.title(path: .zeusSetup, now: 1, note: "\n\u{200B}\r") == "Zeus \u{200B}")
        #expect(PointingProviderSelector.pathReadout(choice: .openAI, credentials: [.openAI], now: 1, note: "\u{000B}lane") == "OpenAI \u{000B}lane")
        #expect(PointingPathReadout.title(path: .zeusSetup, now: 1, note: "\u{3000}") == "Zeus \u{3000}")
        #expect(PointingPathReadout.title(path: .zeusSetup, now: 1, note: "\u{00A0}\u{3000}\u{00A0}") == "Zeus \u{3000}")
        #expect(PointingProviderSelector.pathReadout(choice: .auto, credentials: [], now: 1, note: "Secret Key") == "")
    }
}

private func measuredBook() -> PointingLatencyBook {
    var book = PointingLatencyBook()
    book.record(.anthropicElevenLabs, firstToken: 0.42, firstAudio: 0.15)
    return book
}

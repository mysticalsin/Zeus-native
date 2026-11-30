import Testing
@testable import ZeusCore

@Suite("Engine status readout")
struct EngineStatusReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(EngineStatusReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(EngineStatusReadout.blankScalars.count == 5)
        #expect(EngineStatusReadout.blankScalars.contains(" "))
        #expect(EngineStatusReadout.blankScalars.contains("\t"))
        #expect(EngineStatusReadout.blankScalars.contains("\n"))
        #expect(EngineStatusReadout.blankScalars.contains("\r"))
        #expect(EngineStatusReadout.blankScalars.contains("\u{00A0}"))
        #expect(!EngineStatusReadout.blankScalars.contains("\u{200B}"))
        #expect(!EngineStatusReadout.blankScalars.contains("\u{000B}"))
        #expect(!EngineStatusReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(EngineStatusReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(EngineStatusReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(EngineStatusReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(EngineStatusReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(EngineStatusReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(EngineStatusReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(EngineStatusReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(EngineStatusReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(EngineStatusReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(EngineStatusReadout.trimmedNote("a\nb") == "a\nb")
        #expect(EngineStatusReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(EngineStatusReadout.trimmedNote("") == "")
        #expect(EngineStatusReadout.trimmedNote(" lid ") == "lid")
        #expect(EngineStatusReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aMissingKeyStaysQuietAndTheAccountIsNotRead() {
        let eleven = TranscriptionEngineKind.elevenLabs.keyAccount ?? ""
        let open = TranscriptionEngineKind.openAI.keyAccount ?? ""
        #expect(eleven == "elevenlabs.api-key")
        #expect(open == "assistant.key.openAI")
        #expect(EngineStatusReadout.title(kind: .elevenLabs, availability: .needsKey, selected: false, note: eleven) == "")
        #expect(EngineStatusReadout.title(kind: .elevenLabs, availability: .needsKey, selected: true, note: "\u{200B}") == "")
        #expect(EngineStatusReadout.title(kind: .openAI, availability: .needsKey, selected: false, note: open) == "")
        #expect(EngineStatusReadout.title(kind: .apple, availability: .needsKey, selected: false, note: "Secret") == "")
        #expect(EngineStatusMapping.statusReadout(for: .elevenLabs, availability: .needsKey, selected: false, note: eleven) == "")
        let quiet = EngineStatusReadout.title(kind: .openAI, availability: .needsKey, selected: true, note: open)
        #expect(quiet.isEmpty)
        #expect(!quiet.contains("assistant"))
        #expect(!quiet.contains("openAI"))
        #expect(!quiet.contains("key"))
        #expect(!quiet.contains(eleven))
    }

    @Test func aReadyRowSaysReadyOrInUseAndKeepsTheThreeScalars() {
        #expect(EngineStatusReadout.title(kind: .apple, availability: .ready, selected: false, note: "") == "Ready")
        #expect(EngineStatusReadout.title(kind: .parakeet, availability: .ready, selected: true, note: " lid ") == "In use lid")
        #expect(EngineStatusReadout.title(kind: .whisper, availability: .ready, selected: true, note: " \t\n\r\u{00A0}") == "In use")
        let waiting = EngineStatusReadout.title(kind: .elevenLabs, availability: .ready, selected: false, note: "")
        #expect(waiting == "Ready")
        #expect(!waiting.contains("ElevenLabs"))
        #expect(!waiting.contains("elevenlabs"))
        #expect(!waiting.contains("api-key"))
        #expect(EngineStatusReadout.title(kind: .apple, availability: .ready, selected: false, note: "\u{200B}") == "Ready \u{200B}")
        #expect(EngineStatusReadout.title(kind: .parakeet, availability: .ready, selected: false, note: " \u{200B} ") == "Ready \u{200B}")
        #expect(EngineStatusMapping.statusReadout(for: .whisperKit, availability: .ready, selected: false, note: "\t\u{200B}\n") == "Ready \u{200B}")
        #expect(EngineStatusReadout.title(kind: .whisper, availability: .ready, selected: true, note: "\u{000B}") == "In use \u{000B}")
        #expect(EngineStatusReadout.title(kind: .apple, availability: .ready, selected: true, note: "\n\u{200B}\r") == "In use \u{200B}")
        #expect(EngineStatusMapping.statusReadout(for: .elevenLabs, availability: .ready, selected: true, note: "\u{3000}") == "In use \u{3000}")
        #expect(EngineStatusReadout.title(kind: .openAI, availability: .ready, selected: true, note: "\u{00A0}\u{3000}\u{00A0}") == "In use \u{3000}")
        #expect(EngineStatusReadout.title(kind: .fasterWhisper, availability: .ready, selected: true, note: "\n\u{200B}\n") == "In use \u{200B}")
        #expect(EngineStatusMapping.statusReadout(for: .apple, availability: .ready, selected: false, note: "\u{00A0}\u{200B}\u{00A0}") == "Ready \u{200B}")
    }

    @Test func aDownloadOrBlockStaysFreeOfTheSizeAndKeepsTheThreeScalars() {
        let missing = EngineStatusReadout.title(kind: .parakeet, availability: .notDownloaded, selected: true, note: "")
        #expect(missing == "Not here yet")
        #expect(!missing.contains("480"))
        #expect(!missing.contains("MB"))
        #expect(!missing.contains("In use"))
        let moving = EngineStatusReadout.title(kind: .whisperKit, availability: .downloading(0.5), selected: false, note: "")
        #expect(moving == "Downloading")
        #expect(!moving.contains("50"))
        #expect(!moving.contains("%"))
        #expect(EngineStatusReadout.title(kind: .appleAnalyzer, availability: .needsNewerMacOS, selected: false, note: "") == "Needs a newer Mac")
        let blocked = EngineStatusReadout.title(kind: .whisper, availability: .unavailable("Secret path"), selected: false, note: "")
        #expect(blocked == "Not available")
        #expect(!blocked.contains("Secret"))
        #expect(EngineStatusMapping.statusReadout(for: .parakeet, availability: .notDownloaded, selected: false, note: "") == "Not here yet")
        #expect(EngineStatusReadout.title(kind: .parakeet, availability: .notDownloaded, selected: false, note: "\u{200B}") == "Not here yet \u{200B}")
        #expect(EngineStatusReadout.title(kind: .whisperKit, availability: .downloading(0.42), selected: false, note: "\u{000B}") == "Downloading \u{000B}")
        #expect(EngineStatusReadout.title(kind: .appleAnalyzer, availability: .needsNewerMacOS, selected: false, note: "\n\u{200B}\r") == "Needs a newer Mac \u{200B}")
        #expect(EngineStatusReadout.title(kind: .whisper, availability: .unavailable("Secret path /tmp/key"), selected: true, note: "\u{3000}") == "Not available \u{3000}")
        #expect(EngineStatusMapping.statusReadout(for: .parakeetUltra, availability: .notDownloaded, selected: true, note: "\t\u{200B}\n") == "Not here yet \u{200B}")
        #expect(EngineStatusReadout.title(kind: .fasterWhisper, availability: .downloading(1), selected: false, note: "\u{00A0}\u{3000}\u{00A0}") == "Downloading \u{3000}")
        #expect(EngineStatusMapping.statusReadout(for: .whisper, availability: .unavailable("Secret path"), selected: false, note: "\u{00A0}\u{200B}\u{00A0}") == "Not available \u{200B}")
        #expect(EngineStatusReadout.title(kind: .appleAnalyzer, availability: .needsNewerMacOS, selected: true, note: " \u{200B} ") == "Needs a newer Mac \u{200B}")
        #expect(EngineStatusReadout.title(kind: .parakeet, availability: .notDownloaded, selected: false, note: "\n\u{200B}\n") == "Not here yet \u{200B}")
    }
}

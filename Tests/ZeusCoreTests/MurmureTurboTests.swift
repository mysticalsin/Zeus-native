import Foundation
import Testing
@testable import ZeusCore

@Suite("Murmure turbo polish, hallucination filter, and modes")
struct MurmureTurboTests {
    @Test func whisperHallucinationFilterDropsSilenceArtifactsAndKeepsRealSpeech() {
        #expect(WhisperHallucinationFilter.clean("[BLANK_AUDIO]") == "")
        #expect(WhisperHallucinationFilter.clean("  (music)  ") == "")
        #expect(WhisperHallucinationFilter.clean("Thank you for watching.") == "")
        #expect(WhisperHallucinationFilter.clean("Thanks for watching!") == "")
        #expect(WhisperHallucinationFilter.clean("[applause] Hello team") == "Hello team")
        #expect(WhisperHallucinationFilter.clean("Thank you for watching the demo today.") == "Thank you for watching the demo today.")
        #expect(WhisperHallucinationFilter.clean("You?") == "You?")
    }

    @Test func midSentenceFillerRemovalKeepsMultilingualWordsIntact() {
        #expect(TranscriptPolish.removeMidSentenceFillers("I think, um, we should ship today") == "I think we should ship today")
        #expect(TranscriptPolish.removeMidSentenceFillers("Let us uh check the logs") == "Let us check the logs")
        #expect(TranscriptPolish.removeMidSentenceFillers("It works well actually") == "It works well actually")
        // Portuguese and German use "um" as a frequent real word and must stay untouched.
        #expect(TranscriptPolish.removeMidSentenceFillers("Eu quero um café") == "Eu quero um café")
        #expect(TranscriptPolish.removeMidSentenceFillers("Ich komme um acht Uhr") == "Ich komme um acht Uhr")
    }

    @Test func stutterDeduplicationCollapsesRepeatsButPreservesValidDoubles() {
        #expect(TranscriptPolish.deduplicateStutters("I I think the the report is ready") == "I think the report is ready")
        #expect(TranscriptPolish.deduplicateStutters("we, we should ship") == "we should ship")
        #expect(TranscriptPolish.deduplicateStutters("she had had enough") == "she had had enough")
        #expect(TranscriptPolish.deduplicateStutters("it is very very fast") == "it is very very fast")
    }

    @Test func sentenceAutoCapitalizationPreservesURLsFilenamesAndBareParagraphs() {
        #expect(TranscriptPolish.capitalizeSentences("hello world. how are you? great! next") == "hello world. How are you? Great! Next")
        #expect(TranscriptPolish.capitalizeSentences("Open example.com and edit main.swift for user@zeus.app") == "Open example.com and edit main.swift for user@zeus.app")
        #expect(TranscriptPolish.capitalizeSentences("Note\n\nnext") == "Note\n\nnext")
        #expect(TranscriptPolish.capitalizeSentences("Ship it!\ncheck the logs") == "Ship it!\nCheck the logs")
    }

    @Test func prepareForInsertRunsFullLocalCleanupPipeline() {
        let spoken = "um, I I think, uh, we should ship exclamation mark new line check the logs"
        #expect(TranscriptPolish.prepareForInsert(spoken) == "I think we should ship!\nCheck the logs")
        #expect(TranscriptPolish.prepareForInsert("note new paragraph next") == "Note\n\nnext")
        #expect(TranscriptPolish.prepareForInsert("check example.com and main.swift") == "Check example.com and main.swift")
    }

    @Test func spokenDictationMarkupHandlesExclamationSemicolonAndBullets() {
        #expect(SpokenDictationMarkup.apply("great job exclamation mark next step") == "great job! next step")
        #expect(SpokenDictationMarkup.apply("first part semicolon second part") == "first part; second part")
        #expect(SpokenDictationMarkup.apply("items bullet point alpha bullet point beta") == "items\n- alpha\n- beta")
    }

    @Test func builtInModesIncludeEditSelectionAndCodeWithoutShiftingExistingOrder() {
        #expect(DictationMode.builtIns[0].key == "voice")
        #expect(DictationMode.builtIns[1].key == "message")
        #expect(DictationMode.builtIns[2].key == "email")
        #expect(DictationMode.builtIns[3].key == "note")
        #expect(DictationMode.builtIns[4].key == "prompt")
        let edit = DictationMode.builtIns.first { $0.key == "edit" }
        #expect(edit?.useSelectedText == true)
        #expect(edit?.usesAI == true)
        let code = DictationMode.builtIns.first { $0.key == "code" }
        #expect(code?.activationApps.contains("com.microsoft.VSCode") == true)
        #expect(code?.usesAI == true)
        #expect(DictationModeAsk.known(mode: "Edit selection", apps: "On"))
        #expect(DictationModeAsk.known(mode: "Code", apps: "Off"))
    }

    @Test func buildPromptIncludesWindowTitleAndBrowserURLWhenProvided() {
        let mode = DictationMode.builtIns.first { $0.key == "edit" }!
        let prompt = mode.buildPrompt(
            transcript: "make it shorter",
            selectedText: "This is a very long sentence.",
            clipboard: nil,
            appName: "Google Chrome",
            windowTitle: "Pull Request #1245",
            browserURL: "https://github.com/mysticalsin/Zeus-native"
        )
        #expect(prompt.contains("# Active app\nGoogle Chrome"))
        #expect(prompt.contains("# Active window\nPull Request #1245"))
        #expect(prompt.contains("# Active page\nhttps://github.com/mysticalsin/Zeus-native"))
        #expect(prompt.contains("# Selected text\nThis is a very long sentence."))
    }
}

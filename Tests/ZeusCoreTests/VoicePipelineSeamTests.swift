import Foundation
import Testing
@testable import ZeusCore

@Suite("ASR to model to speech seams")
struct VoicePipelineSeamTests {
    @Test func aFinalTranscriptReachesTheModelOnlyWhileItsTurnIsCurrent() {
        let sent = VoicePipelineSeam.admitToModel(
            transcript: "  open notes  ",
            speechGeneration: 4,
            currentSpeechGeneration: 4,
            run: 7,
            currentRun: 7,
            cancelled: false,
            captureFailed: false
        )
        #expect(sent == .send("open notes"))

        #expect(VoicePipelineSeam.admitToModel(
            transcript: "   ",
            speechGeneration: 4,
            currentSpeechGeneration: 4,
            run: 7,
            currentRun: 7,
            cancelled: false,
            captureFailed: false
        ) == .nothingHeard)

        #expect(VoicePipelineSeam.admitToModel(
            transcript: "open notes",
            speechGeneration: 4,
            currentSpeechGeneration: 5,
            run: 7,
            currentRun: 7,
            cancelled: false,
            captureFailed: false
        ) == .drop)

        #expect(VoicePipelineSeam.admitToModel(
            transcript: "open notes",
            speechGeneration: 4,
            currentSpeechGeneration: 4,
            run: 7,
            currentRun: 8,
            cancelled: false,
            captureFailed: false
        ) == .drop)

        #expect(VoicePipelineSeam.admitToModel(
            transcript: "open notes",
            speechGeneration: 4,
            currentSpeechGeneration: 4,
            run: 7,
            currentRun: 7,
            cancelled: true,
            captureFailed: false
        ) == .drop)

        #expect(VoicePipelineSeam.admitToModel(
            transcript: "partial words",
            speechGeneration: 4,
            currentSpeechGeneration: 4,
            run: 7,
            currentRun: 7,
            cancelled: false,
            captureFailed: true
        ) == .drop)
    }

    @Test func aSupersededOrEmptyModelReplyStaysSilent() {
        let turn = UUID()
        #expect(VoicePipelineSeam.admitToSpeech(
            text: "  The capital is Lisbon.  ",
            turn: turn,
            currentTurn: turn,
            cancelled: false
        ) == .speak("The capital is Lisbon."))

        #expect(VoicePipelineSeam.admitToSpeech(
            text: "   ",
            turn: turn,
            currentTurn: turn,
            cancelled: false
        ) == .silent)

        #expect(VoicePipelineSeam.admitToSpeech(
            text: "Still talking.",
            turn: turn,
            currentTurn: UUID(),
            cancelled: false
        ) == .silent)

        #expect(VoicePipelineSeam.admitToSpeech(
            text: "Still talking.",
            turn: turn,
            currentTurn: turn,
            cancelled: true
        ) == .silent)

        #expect(VoicePipelineSeam.admitToSpeech(
            text: "Still talking.",
            turn: turn,
            currentTurn: nil,
            cancelled: false
        ) == .silent)
    }

    @Test func openAIFinalsReplaceAndGeminiChunksDoNotStickToTheNextTurn() {
        var openAI = LiveTranscriptAssembly()
        openAI.applyOpenAI(text: "hey ", isFinal: false)
        openAI.applyOpenAI(text: "hey zeus", isFinal: true)
        #expect(openAI.text == "hey zeus")
        #expect(openAI.complete)
        openAI.applyOpenAI(text: "Next", isFinal: false)
        #expect(openAI.text == "Next")
        #expect(!openAI.complete)

        var gemini = LiveTranscriptAssembly()
        gemini.applyGeminiChunk("hold ", finishes: false)
        gemini.applyGeminiChunk("on", finishes: true)
        #expect(gemini.text == "hold on")
        #expect(gemini.complete)
        gemini.applyGeminiChunk("next", finishes: false)
        #expect(gemini.text == "next")
        #expect(!gemini.complete)

        var spoken = LiveTranscriptAssembly()
        spoken.applyOpenAI(text: "Systems are ", isFinal: false)
        spoken.applyOpenAI(text: "nominal.", isFinal: false)
        spoken.closeUtterance()
        spoken.beginUtterance()
        spoken.applyOpenAI(text: "Fresh.", isFinal: false)
        #expect(spoken.text == "Fresh.")
        #expect(!spoken.complete)
    }

    @Test func oneLiveBackendDisplacesTheOtherAndAnOldTokenCannotReleaseTheNewClaim() {
        var path = LiveVoiceBackendPath()
        let first = path.claim(.openAI)
        #expect(first.displaced == nil)
        #expect(path.holds(.openAI))
        #expect(!path.holds(.gemini))

        let second = path.claim(.gemini)
        #expect(second.displaced == .openAI)
        #expect(path.holds(.gemini))
        path.release(.openAI, token: first.token)
        #expect(path.holds(.gemini))
        path.release(.gemini, token: first.token)
        #expect(path.holds(.gemini))
        path.release(.gemini, token: second.token)
        #expect(path.holder == nil)

        let again = path.claim(.openAI)
        let renewed = path.claim(.openAI)
        #expect(renewed.displaced == nil)
        #expect(path.holds(.openAI))
        path.release(.openAI, token: again.token)
        #expect(path.holds(.openAI))
        path.release(.openAI, token: renewed.token)
        #expect(path.holder == nil)
    }
}

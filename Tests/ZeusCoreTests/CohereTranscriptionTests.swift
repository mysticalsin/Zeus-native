import Foundation
import Testing
@testable import ZeusCore

@Suite("Cohere Transcribe 2 wire contract and engine catalog")
struct CohereTranscriptionTests {

    @Test func multipartRequestIncludesModelAudioAndNormalizedLanguage() throws {
        let wav = PCM16.wav([0.0, 0.25, -0.25, 0.5])
        let request = CohereTranscription.request(
            wav: wav,
            apiKey: "co-test-key",
            model: CohereTranscription.model2,
            language: "en-US",
            transcriptMode: .clean,
            boundary: "ZeusTestBoundary"
        )
        #expect(request.url == CohereTranscription.endpoint)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer co-test-key")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "multipart/form-data; boundary=ZeusTestBoundary")

        let body = try #require(request.httpBody)
        let text = String(decoding: body, as: UTF8.self)
        #expect(text.contains("--ZeusTestBoundary\r\n"))
        #expect(text.contains("name=\"model\"\r\n\r\ncohere-transcribe-2.0\r\n"))
        #expect(text.contains("name=\"language\"\r\n\r\nen\r\n"))
        #expect(text.contains("name=\"transcript_mode\"\r\n\r\nclean\r\n"))
        #expect(text.contains("name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n"))
        #expect(text.hasSuffix("--ZeusTestBoundary--\r\n"))
    }

    @Test func resolvedLanguageMapsSupportedCodesAndFallsBackToAuto() throws {
        #expect(CohereTranscription.resolvedLanguage(nil) == "auto")
        #expect(CohereTranscription.resolvedLanguage("auto") == "auto")
        #expect(CohereTranscription.resolvedLanguage("") == "auto")
        #expect(CohereTranscription.resolvedLanguage("fr-CA") == "fr")
        #expect(CohereTranscription.resolvedLanguage("zh-Hans") == "zh")
        #expect(CohereTranscription.resolvedLanguage("sv-SE") == "auto")

        let request = CohereTranscription.request(
            wav: Data([1, 2, 3, 4]),
            apiKey: "k",
            model: CohereTranscription.model2Nano,
            language: "auto",
            transcriptMode: .verbatim,
            boundary: "B"
        )
        let body = try #require(request.httpBody)
        let text = String(decoding: body, as: UTF8.self)
        #expect(text.contains("name=\"model\"\r\n\r\ncohere-transcribe-2.0-nano\r\n"))
        #expect(text.contains("name=\"language\"\r\n\r\nauto\r\n"))
        #expect(text.contains("name=\"transcript_mode\"\r\n\r\nverbatim\r\n"))
    }

    @Test func parseExtractsTextAndMapsErrorsSafely() throws {
        let okData = Data(#"{"text":"  How does a turbofan work?  "}"#.utf8)
        #expect(try CohereTranscription.parse(data: okData, status: 200) == "How does a turbofan work?")

        #expect(throws: CloudTranscriptionError.self) {
            _ = try CohereTranscription.parse(data: Data("not json".utf8), status: 200)
        }

        do {
            _ = try CohereTranscription.parse(data: Data(#"{"message":"secret-detail"}"#.utf8), status: 401)
            Issue.record("Expected 401 to throw")
        } catch let error as CloudTranscriptionError {
            #expect(error == .rejectedKey(CohereTranscription.provider))
        }

        do {
            _ = try CohereTranscription.parse(data: Data(), status: 429)
            Issue.record("Expected 429 to throw")
        } catch let error as CloudTranscriptionError {
            #expect(error == .quota(CohereTranscription.provider))
        }

        do {
            _ = try CohereTranscription.parse(data: Data(#"{"message":"audio too long"}"#.utf8), status: 400)
            Issue.record("Expected 400 to throw")
        } catch let error as CloudTranscriptionError {
            #expect(error == .server(CohereTranscription.provider, "audio too long"))
        }
    }

    @Test func engineCatalogRegistersAllThreeCohereEnginesAndNeverFallsBackToCloud() {
        #expect(!TranscriptionEngineKind.cohereTranscribe2Nano.isCloud)
        #expect(TranscriptionEngineKind.cohereTranscribe2Nano.keyAccount == nil)
        #expect(!TranscriptionEngineKind.cohereTranscribe2.isCloud)
        #expect(TranscriptionEngineKind.cohereTranscribe2.keyAccount == nil)
        #expect(TranscriptionEngineKind.cohereCloud.isCloud)
        #expect(TranscriptionEngineKind.cohereCloud.keyAccount == "cohere.api-key")
        #expect(TranscriptionEngineKind.cohereCloud.detail.contains("leaves this Mac"))

        // Privacy contract: automatic fallback order must stay strictly local.
        #expect(EngineSelection.fallbackOrder.contains(.cohereTranscribe2Nano))
        #expect(EngineSelection.fallbackOrder.contains(.cohereTranscribe2))
        #expect(!EngineSelection.fallbackOrder.contains(.cohereCloud))
        #expect(EngineSelection.fallbackOrder.allSatisfy { !$0.isCloud })
    }
}

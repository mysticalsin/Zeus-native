import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import ZeusCore

@Suite("Gemini 3.8 Audio: Voice Factors, Streaming, Voices API, Transcribe, and Live")
struct Gemini38AudioTests {
    private func json(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: Voice Factors & Model Selection

    @Test func modelResolutionSelectsFlashOrFlashLite() {
        #expect(GeminiTTSModel.resolve(stored: nil) == .flashLite)
        #expect(GeminiTTSModel.resolve(stored: "gemini-3.8-flash-tts") == .flash)
        #expect(GeminiTTSModel.resolve(stored: "gemini-3.8-flash-lite-tts") == .flashLite)
        #expect(GeminiTTSModel.resolve(stored: "unknown-model") == .flashLite)
    }

    @Test func voiceFactorsComposeStyleMetadataWithoutPollutingLiteralTranscript() throws {
        let factors = GeminiVoiceFactors(
            tone: .warm,
            pace: .measured,
            accent: "British",
            customStyle: "close mic, subtle smile",
            allowInlineVocalTags: false
        )
        let style = try #require(factors.composedStyle(personalityIsWry: true, situation: .guiding))
        #expect(style.contains("warm and conversational"))
        #expect(style.contains("even, measured cadence"))
        #expect(style.contains("British accent"))
        #expect(style.contains("patient and clear"))
        #expect(style.contains("close mic, subtle smile"))

        // Known vocal tags are stripped when allowInlineVocalTags is false, preserved when true.
        #expect(factors.preparedTranscript("Wait <short pause> look here <sigh>") == "Wait look here")
        var tagged = factors
        tagged.allowInlineVocalTags = true
        #expect(tagged.preparedTranscript("Wait <short pause> look here") == "Wait <short pause> look here")

        let cfg = GeminiTTSRequest.Config(
            model: GeminiTTSModel.flash.rawValue,
            voice: "voice_custom1234",
            apiKey: "AIza-secret-test",
            style: style,
            stream: true
        )
        let request = try #require(GeminiTTSRequest.makeRequest(text: "Click Share now.", config: cfg))
        #expect(request.value(forHTTPHeaderField: "Accept") == "text/event-stream")
        let body = try json(request)
        #expect(body["model"] as? String == "gemini-3.8-flash-tts")
        #expect(body["stream"] as? Bool == true)
        let input = try #require(body["input"] as? [[String: Any]])
        let content = try #require(input.first?["content"] as? [[String: Any]])
        #expect(content.first?["text"] as? String == "Click Share now.")
        let annotations = try #require(content.first?["annotations"] as? [[String: Any]])
        #expect(annotations.first?["type"] as? String == "speech_metadata")
        #expect(annotations.first?["style"] as? String == style)
        #expect(!GeminiTTSRequest.logSummary(config: cfg).contains("AIza-secret-test"))
    }

    @Test func customVoiceIDsSurviveCatalogResolutionWhileBogusNamesFallback() {
        #expect(GeminiVoiceCatalog.isCustomVoiceID("voice_abc12345"))
        #expect(GeminiVoiceCatalog.isCustomVoiceID("voicekey_xyz98765"))
        #expect(!GeminiVoiceCatalog.isCustomVoiceID("voice_../bad"))
        #expect(!GeminiVoiceCatalog.isCustomVoiceID("not-a-voice"))
        #expect(GeminiVoiceCatalog.resolve(stored: "voice_abc12345") == "voice_abc12345")
        #expect(GeminiVoiceCatalog.resolve(stored: "not-a-voice") == GeminiVoiceCatalog.defaultVoice)
    }

    @Test func multiSpeakerBodyMapsTurnsAndVoicesCleanly() throws {
        let turns = [
            GeminiTTSRequest.SpeakerTurn(speaker: "Host", text: "Welcome back.", style: "warm and bright"),
            GeminiTTSRequest.SpeakerTurn(speaker: "Zeus", text: "Good to be here.", style: "calm and wry"),
        ]
        let body = GeminiTTSRequest.multiSpeakerBody(
            turns: turns,
            speakerVoices: [("Host", "Zephyr"), ("Zeus", "voice_zeus1234")],
            stream: false
        )
        let input = try #require(body["input"] as? [[String: Any]])
        let content = try #require(input.first?["content"] as? [[String: Any]])
        #expect(content.count == 2)
        let gen = try #require(body["generation_config"] as? [String: Any])
        let speech = try #require(gen["speech_config"] as? [[String: Any]])
        #expect(speech.count == 2)
        #expect(speech[1]["voice"] as? String == "voice_zeus1234")
    }

    // MARK: SSE Streaming Parser

    @Test func sseParserDecodesStepDeltaAudioAndStripsInitialWAVHeaderOnlyOnce() throws {
        var parser = GeminiTTSStreamParser()
        let firstSamples = Data([1, 2, 3, 4, 5, 6])
        let secondSamples = Data([7, 8, 9, 10])
        let wavWrapped = GeminiTTSRequest.wav(fromPCM: firstSamples).base64EncodedString()
        let rawChunk = secondSamples.base64EncodedString()

        let l1 = parser.feedLine("event: step.delta")
        #expect(l1 == nil)
        let l2 = parser.feedLine(#"data: {"index":0,"event_type":"step.delta","delta":{"type":"audio","data":"\#(wavWrapped)"}}"#)
        #expect(l2 == nil)
        let rawEv1 = parser.feedLine("")
        let ev1 = try #require(rawEv1)
        #expect(ev1 == .audio(firstSamples))

        let l3 = parser.feedLine("event: step.delta")
        #expect(l3 == nil)
        let l4 = parser.feedLine(#"data: {"index":0,"event_type":"step.delta","delta":{"type":"audio","data":"\#(rawChunk)"}}"#)
        #expect(l4 == nil)
        let rawEv2 = parser.feedLine("")
        let ev2 = try #require(rawEv2)
        #expect(ev2 == .audio(secondSamples))

        let l5 = parser.feedLine(#"data: {"event_type":"interaction.completed"}"#)
        #expect(l5 == nil)
        let ev3 = parser.feedLine("")
        #expect(ev3 == .completed)
    }

    @Test func sseParserSurfacesAPIError() throws {
        var parser = GeminiTTSStreamParser()
        let l1 = parser.feedLine(#"data: {"error":{"code":429,"message":"quota exceeded"}}"#)
        #expect(l1 == nil)
        let rawEv = parser.feedLine("")
        let ev = try #require(rawEv)
        #expect(ev == .error("quota exceeded"))
    }

    // MARK: Voices API (Extended Library, Voice Design, Voice Remixing, Delete)

    @Test func voicesAPIListDesignRemixAndDeleteBuildValidRequestsAndParseSampleAudio() throws {
        let listReq = try #require(GeminiVoicesAPI.listRequest(
            apiKey: "AIza-test",
            filter: .init(search: "warm", languageCode: "en-US", gender: "male", pitch: "low", types: [.prebuilt], pageSize: 25)
        ))
        let query = try #require(listReq.url?.query)
        #expect(listReq.httpMethod == "GET")
        #expect(listReq.value(forHTTPHeaderField: "x-goog-api-key") == "AIza-test")
        #expect(query.contains("search=warm") && query.contains("gender=male") && query.contains("pitch=low") && query.contains("type=prebuilt"))

        let designReq = try #require(GeminiVoicesAPI.designRequest(
            apiKey: "AIza-test",
            prompt: "Calm British narrator in his 30s",
            displayName: "Zeus Narrator"
        ))
        let designBody = try json(designReq)
        #expect(designBody["store"] as? Bool == true)
        let designVoice = try #require(designBody["voice"] as? [String: Any])
        #expect(designVoice["type"] as? String == "prompted")
        #expect(designVoice["display_name"] as? String == "Zeus Narrator")
        let prompted = try #require(designVoice["prompted"] as? [String: Any])
        #expect(prompted["input"] as? String == "Calm British narrator in his 30s")

        let remixReq = try #require(GeminiVoicesAPI.remixRequest(
            apiKey: "AIza-test",
            baseVoice: "Kore",
            instruction: "Lower pitch and slower cadence"
        ))
        let remixVoice = try #require((try json(remixReq))["voice"] as? [String: Any])
        let remixPrompted = try #require(remixVoice["prompted"] as? [String: Any])
        #expect(remixPrompted["base_voice"] as? String == "Kore")
        #expect(remixPrompted["input"] as? String == "Lower pitch and slower cadence")

        // Empty instructions or traversal IDs must be rejected before hitting the API.
        #expect(GeminiVoicesAPI.remixRequest(apiKey: "AIza-test", baseVoice: "Kore", instruction: "   ") == nil)
        #expect(GeminiVoicesAPI.deleteRequest(apiKey: "AIza-test", voiceID: "../etc/passwd") == nil)
        #expect(GeminiVoicesAPI.deleteRequest(apiKey: "AIza-test", voiceID: "voicekey_stateless1") == nil)
        let delReq = try #require(GeminiVoicesAPI.deleteRequest(apiKey: "AIza-test", voiceID: "voice_abc12345"))
        #expect(delReq.httpMethod == "DELETE")
        #expect(delReq.url?.lastPathComponent == "voice_abc12345")

        let sample = Data("RIFFtest".utf8).base64EncodedString()
        let respJSON = """
        {"id":"voice_abc12345","display_name":"Zeus Remix","type":"prompted","prompted":{"base_voice":"Kore","input":"warmer"},"sample_audio":{"mime_type":"audio/wav","data":"\(sample)"}}
        """
        let parsed = try #require(GeminiVoicesAPI.parseVoice(data: Data(respJSON.utf8)))
        #expect(parsed.id == "voice_abc12345")
        #expect(parsed.displayName == "Zeus Remix")
        #expect(parsed.baseVoice == "Kore")
        #expect(parsed.sampleAudioWAV == Data("RIFFtest".utf8))
    }

    // MARK: Gemini 3.5 Transcribe

    @Test func transcribeEnforcesSmartModeAndDiarizationExclusivityRules() throws {
        let wav = PCM16.wav([0.1, -0.1, 0.2])
        let smartReq = try #require(GeminiTranscription.makeRequest(
            wav: wav,
            apiKey: "AIza-test",
            language: "en-US",
            vocabulary: ["Zeus", "Canopy"],
            mode: .smart(sourceText: "Draft note.")
        ))
        let smartBody = try json(smartReq)
        #expect(smartBody["model"] as? String == "gemini-3.5-transcribe")
        let smartGen = try #require(smartBody["generation_config"] as? [String: Any])
        let smartCfg = try #require(smartGen["transcription_config"] as? [String: Any])
        let modeObj = try #require(smartCfg["mode"] as? [String: Any])
        #expect(modeObj["type"] as? String == "smart")
        #expect(modeObj["source_text"] as? String == "Draft note.")
        #expect((smartCfg["custom_vocabulary"] as? [String]) == ["Zeus", "Canopy"])

        // Verbatim + diarize must emit word timestamps and drop custom_vocabulary per API constraints.
        let diarizeReq = try #require(GeminiTranscription.makeRequest(
            wav: wav,
            apiKey: "AIza-test",
            vocabulary: ["Zeus"],
            mode: .verbatim(diarize: true, wordTimestamps: false)
        ))
        let dCfg = try #require(((try json(diarizeReq))["generation_config"] as? [String: Any])?["transcription_config"] as? [String: Any])
        let dMode = try #require(dCfg["mode"] as? [String: Any])
        #expect(dMode["diarization_mode"] as? String == "speaker")
        #expect((dMode["timestamp_granularities"] as? [String]) == ["word"])
        #expect(dCfg["custom_vocabulary"] == nil)

        let resp = #"{"steps":[{"type":"model_output","content":[{"type":"text","text":"Hello Zeus.","annotations":[{"word":"Hello","speaker":"spk_1"},{"word":"Zeus","speaker":"spk_1"},{"word":".","speaker":"spk_1"},{"word":"Hi","speaker":"spk_2"}]}]}]}"#
        #expect(try GeminiTranscription.parseText(data: Data(resp.utf8), status: 200) == "Hello Zeus.")
        let segments = GeminiTranscription.parseDiarizedSegments(data: Data(resp.utf8))
        #expect(segments == [
            .init(speaker: "spk_1", text: "Hello Zeus."),
            .init(speaker: "spk_2", text: "Hi"),
        ])
    }

    // MARK: Gemini 3.8 Live WebSocket Protocol

    @Test func liveProtocolBuildsHeaderAuthenticatedSetupAndParsesBargeInAndAudio() throws {
        let req = try #require(GeminiLiveProtocol.webSocketRequest(apiKey: "AIza-live-key"))
        #expect(req.value(forHTTPHeaderField: "x-goog-api-key") == "AIza-live-key")
        #expect(req.url?.query == nil)

        let setup = GeminiLiveProtocol.setupJSON(
            model: .liveExtendedThinking,
            voiceName: "Kore",
            systemInstruction: "You are Zeus."
        )
        #expect(setup.contains("models/gemini-3.8-live-extended-thinking"))
        #expect(setup.contains("Kore"))
        #expect(setup.contains("You are Zeus."))

        let pcm = Data([11, 22, 33, 44]).base64EncodedString()
        let msg = """
        {"serverContent":{"interrupted":true,"inputTranscription":{"text":"hold on"},"modelTurn":{"parts":[{"inlineData":{"mimeType":"audio/pcm;rate=24000","data":"\(pcm)"}}]},"turnComplete":true}}
        """
        let events = GeminiLiveProtocol.parseServerEvents(msg)
        #expect(events.contains(.interrupted))
        #expect(events.contains(.inputTranscript(text: "hold on", isFinal: false)))
        #expect(events.contains(.audioPCM24k(Data([11, 22, 33, 44]))))
        #expect(events.contains(.turnComplete))
    }

    @Test func liveTranscriptFinishedClosesTheChunkAndTextPartsRemainWithoutAnAudioTranscript() {
        let finished = """
        {"serverContent":{"inputTranscription":{"text":"on","finished":true},"outputTranscription":{"text":"Ready.","finished":true}}}
        """
        let events = GeminiLiveProtocol.parseServerEvents(finished)
        #expect(events == [
            .inputTranscript(text: "on", isFinal: true),
            .outputTranscript(text: "Ready.", isFinal: true),
        ])

        let textOnly = """
        {"serverContent":{"modelTurn":{"parts":[{"text":"Standing by."}]}}}
        """
        #expect(GeminiLiveProtocol.parseServerEvents(textOnly) == [
            .outputTranscript(text: "Standing by.", isFinal: false),
        ])

        let withAudioTranscript = """
        {"serverContent":{"outputTranscription":{"text":"Heard."},"modelTurn":{"parts":[{"text":"Heard."}]}}}
        """
        let parsed = GeminiLiveProtocol.parseServerEvents(withAudioTranscript)
        #expect(parsed == [.outputTranscript(text: "Heard.", isFinal: false)])
    }

    @Test func gemini4LiveSetupToolsInlineImageAndToolResponseEncodeCleanly() throws {
        let setup = GeminiLiveProtocol.setupJSON(
            model: .live4,
            voiceName: "Kore",
            systemInstruction: "Desktop mode",
            transcribeAudio: true,
            tools: [["functionDeclarations": [["name": "desktop", "behavior": "NON_BLOCKING"]]]],
            silenceDurationMs: 260,
            resumptionHandle: "resume-123",
            slidingWindowCompression: true
        )
        #expect(setup.contains("models/gemini-4-live"))
        #expect(setup.contains("NON_BLOCKING"))
        #expect(setup.contains("260"))
        #expect(setup.contains("slidingWindow"))
        #expect(setup.contains("resume-123"))

        let jpeg = Data([0xFF, 0xD8, 0x01, 0x02])
        let turnWithImg = GeminiLiveProtocol.clientTextWithImageJSON("Click Save", jpeg: jpeg)
        #expect(turnWithImg.contains("Click Save"))
        #expect(turnWithImg.contains(jpeg.base64EncodedString()))

        let toolResp = GeminiLiveProtocol.toolResponseJSON(id: "call-1", name: "desktop", output: "Done.", inlineJPEG: jpeg)
        #expect(toolResp.contains("functionResponses"))
        #expect(toolResp.contains("call-1"))
        #expect(toolResp.contains(jpeg.base64EncodedString()))

        let silentResp = GeminiLiveProtocol.toolResponseJSON(id: "call-2", name: "desktop", output: "Ignored", silent: true)
        #expect(silentResp.contains("SILENT"))
    }
}

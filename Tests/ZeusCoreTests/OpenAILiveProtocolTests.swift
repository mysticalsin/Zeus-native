import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import ZeusCore

/// Portable Core proofs for OpenAI GA Realtime API protocol, drift-free 16 kHz -> 24 kHz PCM resampling,
/// Kokoro-first default TTS routing, and Whisper-first local STT fallback ordering.
/// No network, Keychain, or audio hardware.
@Suite("OpenAI Live protocol, PCM resampler, Kokoro & Whisper routing")
struct OpenAILiveProtocolTests {
    @Test func webSocketRequestUsesBearerHeaderNeverURLQueryAndSupportsCustomBaseURL() throws {
        let req = try #require(OpenAILiveProtocol.webSocketRequest(apiKey: "sk-synthetic-live-01", model: .realtime21))
        let url = try #require(req.url)
        #expect(url.scheme == "wss")
        #expect(url.host == "api.openai.com")
        #expect(url.path == "/v1/realtime")
        #expect(url.query == "model=gpt-realtime-2.1")
        #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer sk-synthetic-live-01")
        #expect(req.value(forHTTPHeaderField: "OpenAI-Beta") == nil)
        #expect(!url.absoluteString.contains("sk-synthetic"))

        let mini = try #require(OpenAILiveProtocol.webSocketRequest(
            apiKey: "sk-synthetic-live-02",
            model: .realtime21Mini,
            baseURL: "https://gateway.example.test/v1/"
        ))
        #expect(mini.url?.scheme == "wss")
        #expect(mini.url?.host == "gateway.example.test")
        #expect(mini.url?.path == "/v1/realtime")
        #expect(mini.url?.query == "model=gpt-realtime-2.1-mini")

        // Trailing slash after /realtime must not double to /realtime/realtime.
        let trailingRealtime = try #require(OpenAILiveProtocol.webSocketRequest(
            apiKey: "sk-synthetic-live-03",
            model: .realtime21,
            baseURL: "https://gateway.example.test/v1/realtime///"
        ))
        #expect(trailingRealtime.url?.path == "/v1/realtime")

        // Plaintext http/ws is permitted only for loopback hosts, never remote servers.
        let loopback = try #require(OpenAILiveProtocol.webSocketRequest(
            apiKey: "sk-synthetic-live-04",
            model: .realtime21,
            baseURL: "http://127.0.0.1:8080/v1"
        ))
        #expect(loopback.url?.scheme == "ws")
        #expect(OpenAILiveProtocol.webSocketRequest(apiKey: "sk-test", baseURL: "http://remote.example.test/v1") == nil)
        #expect(OpenAILiveProtocol.webSocketRequest(apiKey: "sk-test", baseURL: "ws://remote.example.test/v1/realtime") == nil)

        #expect(OpenAILiveProtocol.webSocketRequest(apiKey: "   ") == nil)
        #expect(OpenAILiveProtocol.webSocketRequest(apiKey: "sk-test", baseURL: "ftp://bad.example") == nil)
    }

    @Test func sessionUpdateBuildsGANativeAudioAndKokoroTextOnlyPayloads() throws {
        let audioJSON = OpenAILiveProtocol.sessionUpdateJSON(
            voice: "cedar",
            instructions: "Be concise.",
            outputMode: .nativeAudio,
            turnDetection: .semanticVAD
        )
        let audioRoot = try #require(JSONSerialization.jsonObject(with: Data(audioJSON.utf8)) as? [String: Any])
        #expect(audioRoot["type"] as? String == "session.update")
        let audioSession = try #require(audioRoot["session"] as? [String: Any])
        #expect(audioSession["type"] as? String == "realtime")
        #expect(audioSession["output_modalities"] as? [String] == ["audio"])
        #expect(audioSession["instructions"] as? String == "Be concise.")
        let audioCfg = try #require(audioSession["audio"] as? [String: Any])
        let inputCfg = try #require(audioCfg["input"] as? [String: Any])
        let inputFormat = try #require(inputCfg["format"] as? [String: Any])
        #expect(inputFormat["type"] as? String == "audio/pcm")
        #expect(inputFormat["rate"] as? Int == 24_000)
        let vad = try #require(inputCfg["turn_detection"] as? [String: Any])
        #expect(vad["type"] as? String == "semantic_vad")
        let outputCfg = try #require(audioCfg["output"] as? [String: Any])
        #expect(outputCfg["voice"] as? String == "cedar")

        // Kokoro mode requests text-only output and omits OpenAI audio output config.
        let kokoroJSON = OpenAILiveProtocol.sessionUpdateJSON(
            voice: "onyx",
            instructions: "Be concise.",
            outputMode: .kokoro,
            turnDetection: .serverVAD
        )
        let kokoroRoot = try #require(JSONSerialization.jsonObject(with: Data(kokoroJSON.utf8)) as? [String: Any])
        let kokoroSession = try #require(kokoroRoot["session"] as? [String: Any])
        #expect(kokoroSession["output_modalities"] as? [String] == ["text"])
        let kokoroAudio = try #require(kokoroSession["audio"] as? [String: Any])
        #expect(kokoroAudio["output"] == nil)
    }

    @Test func sanitizedVoiceAcceptsOfficialRealtimeVoicesAndRejectsTTSOnlyNames() {
        #expect(OpenAILiveProtocol.voices.count == 10)
        for option in OpenAILiveProtocol.voices {
            #expect(OpenAILiveProtocol.sanitizedVoice(option.id) == option.id)
            #expect(OpenAILiveProtocol.sanitizedVoice("  \(option.id.uppercased()) ") == option.id)
        }
        // TTS-only voices are invalid on OpenAI Realtime and fall back cleanly to Marin.
        for rejected in ["onyx", "nova", "fable", "", "unknown-voice"] {
            #expect(OpenAILiveProtocol.sanitizedVoice(rejected) == OpenAILiveProtocol.defaultVoice)
        }
    }

    @Test func clientEventsEncodeAudioTextBargeInAndToolOutputs() throws {
        let pcm = Data([0x01, 0x02, 0x03, 0x04])
        let append = OpenAILiveProtocol.audioAppendJSON(pcm24k: pcm)
        let appendObj = try #require(JSONSerialization.jsonObject(with: Data(append.utf8)) as? [String: Any])
        #expect(appendObj["type"] as? String == "input_audio_buffer.append")
        #expect(appendObj["audio"] as? String == pcm.base64EncodedString())

        let turnEvents = OpenAILiveProtocol.clientTextTurnEvents("Check the calendar.")
        #expect(turnEvents.count == 2)
        #expect(turnEvents[0].contains("conversation.item.create"))
        #expect(turnEvents[0].contains("Check the calendar."))
        #expect(turnEvents[1].contains("response.create"))

        #expect(OpenAILiveProtocol.cancelResponseJSON().contains("response.cancel"))

        let toolEvents = OpenAILiveProtocol.toolOutputEvents(callID: "call_42", output: #"{"ok":true}"#)
        #expect(toolEvents.count == 2)
        #expect(toolEvents[0].contains("function_call_output"))
        #expect(toolEvents[0].contains("call_42"))
        #expect(toolEvents[1].contains("response.create"))
    }

    @Test func serverEventParserHandlesGAAndLegacyEventsAndFailedResponses() {
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"session.created"}"#) == [.ready])
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"session.updated"}"#) == [.ready])
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"response.created"}"#) == [.responseStarted])

        let pcm = Data([0x10, 0x00, 0x20, 0x00])
        let b64 = pcm.base64EncodedString()
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"response.output_audio.delta","delta":"\#(b64)"}"#) == [.audioPCM24k(pcm)])
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"response.audio.delta","delta":"\#(b64)"}"#) == [.audioPCM24k(pcm)])

        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"response.output_audio_transcript.delta","delta":"Hello "}"#) == [.outputTranscript("Hello ")])
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"response.output_text.delta","delta":"Ready."}"#) == [.outputText("Ready.")])
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"response.text.delta","delta":"Done."}"#) == [.outputText("Done.")])

        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"conversation.item.input_audio_transcription.delta","delta":"hey "}"#)
                == [.inputTranscript(text: "hey ", isFinal: false)])
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"conversation.item.input_audio_transcription.completed","transcript":"hey zeus"}"#)
                == [.inputTranscript(text: "hey zeus", isFinal: true)])

        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"input_audio_buffer.speech_started"}"#) == [.interrupted])
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"response.done","response":{"status":"completed"}}"#) == [.turnComplete])
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"response.done","response":{"status":"failed","status_details":{"error":{"message":"Quota hit"}}}}"#)
                == [.error("Quota hit"), .turnComplete])

        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"response.function_call_arguments.done","call_id":"c1","name":"open_app","arguments":"{\"name\":\"Notes\"}"}"#)
                == [.toolCall(id: "c1", name: "open_app", argsJSON: #"{"name":"Notes"}"#)])
        // Benign race when server VAD already cancelled a response must not tear down the live session.
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"error","error":{"code":"response_cancel_not_active","message":"Cancellation failed: no active response found"}}"#) == [])
        #expect(OpenAILiveProtocol.parseServerEvents(#"{"type":"error","error":{"message":"Invalid key"}}"#) == [.error("Invalid key")])
        #expect(OpenAILiveProtocol.parseServerEvents("not-json") == [.unknown])
    }

    @Test func pcm24kResamplerIsDriftFreeAndBitIdenticalAcrossArbitraryChunkSplits() {
        // Generate a smooth 440 Hz tone at 16 kHz (320 samples = 20 ms).
        let total = 320
        let input: [Float] = (0..<total).map { i in
            sin(2.0 * Float.pi * 440.0 * Float(i) / 16_000.0) * 0.8
        }

        var whole = PCM24kResampler()
        let expected = whole.resample16kTo24k(input)
        // Exact 3:2 ratio for 320 samples -> 479 samples (indices 0 ..< 319 in steps of 2/3).
        #expect(expected.count == 479)

        // Streaming in arbitrary uneven chunk sizes must match single-shot output bit-for-bit.
        for chunkSizes in [[10], [1, 2, 3, 7, 13, 29, 64], [1], [160]] {
            var streamed = PCM24kResampler()
            var actual: [Float] = []
            var offset = 0
            var sizeIndex = 0
            while offset < input.count {
                let n = min(chunkSizes[sizeIndex % chunkSizes.count], input.count - offset)
                actual.append(contentsOf: streamed.resample16kTo24k(Array(input[offset..<(offset + n)])))
                offset += n
                sizeIndex += 1
            }
            #expect(actual == expected, "chunkSizes=\(chunkSizes)")
        }

        // DC preservation, NaN/Inf sanitization to 0, and clamping.
        var dc = PCM24kResampler()
        let dcOut = dc.resample16kTo24k([Float](repeating: 0.5, count: 100))
        #expect(dcOut.allSatisfy { abs($0 - 0.5) < 1e-6 })

        var nonFinite = PCM24kResampler()
        let sanitized = nonFinite.resample16kTo24k([.nan, .infinity, -.infinity, .nan])
        #expect(sanitized.allSatisfy { $0 == 0 })

        var clamp = PCM24kResampler()
        let pcmBytes = clamp.encodePCM16From16k([2.5, -2.5, 0.0, 0.25])
        #expect(pcmBytes.count == 5 * 2)
    }

    @Test func kokoroAndWhisperLeadDefaultRoutingWithCleanFailover() {
        #expect(UltronEngineRouter.autoOrder == [.kokoro, .elevenLabs, .gemini, .googleCloud, .system])
        let allVoice = UltronEngineAvailability(elevenLabsConfigured: true, geminiConfigured: true, googleCloudConfigured: true, kokoroReady: true)
        #expect(UltronEngineRouter.chain(choice: .auto, availability: allVoice).first?.engine == .kokoro)

        #expect(EngineSelection.fallbackOrder.prefix(4) == [.cohereTranscribe2Nano, .cohereTranscribe2, .whisperKit, .whisper])
        #expect(EngineSelection.fallbackOrder.last == .apple)
        #expect(!EngineSelection.fallbackOrder.contains { $0.isCloud })
        #expect(EngineSelection.resolve(preferred: .whisperKit, availability: [.whisperKit: .notDownloaded, .whisper: .ready, .apple: .ready]) == .whisper)
        #expect(EngineSelection.resolve(preferred: .whisperKit, availability: [.whisperKit: .notDownloaded, .whisper: .notDownloaded, .apple: .ready]) == .apple)
    }

    @Test func openAILiveImageFrameJSONEncodesBase64JPEGAndOptionalLabel() throws {
        let jpeg = Data([0xFF, 0xD8, 0x11, 0x22])
        let wire = OpenAILiveProtocol.imageFrameJSON(jpeg: jpeg, label: "screen 1 of 1", itemID: "screen_frame_1")
        let data = try #require(wire.data(using: .utf8))
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(root["type"] as? String == "conversation.item.create")
        let item = try #require(root["item"] as? [String: Any])
        #expect(item["id"] as? String == "screen_frame_1")
        #expect(item["type"] as? String == "message")
        #expect(item["role"] as? String == "user")
        let content = try #require(item["content"] as? [[String: Any]])
        #expect(content.count == 2)
        #expect(content[0]["type"] as? String == "input_text")
        #expect(content[0]["text"] as? String == "Current screen: screen 1 of 1")
        #expect(content[1]["type"] as? String == "input_image")
        #expect(content[1]["image_url"] as? String == "data:image/jpeg;base64,\(jpeg.base64EncodedString())")

        let deleteWire = OpenAILiveProtocol.deleteItemJSON(itemID: "screen_frame_1")
        let deleteData = try #require(deleteWire.data(using: .utf8))
        let deleteRoot = try #require(try JSONSerialization.jsonObject(with: deleteData) as? [String: Any])
        #expect(deleteRoot["type"] as? String == "conversation.item.delete")
        #expect(deleteRoot["item_id"] as? String == "screen_frame_1")

        let noLabelWire = OpenAILiveProtocol.imageFrameJSON(jpeg: jpeg)
        let noLabelData = try #require(noLabelWire.data(using: .utf8))
        let noLabelRoot = try #require(try JSONSerialization.jsonObject(with: noLabelData) as? [String: Any])
        let noLabelItem = try #require(noLabelRoot["item"] as? [String: Any])
        #expect(noLabelItem["id"] == nil)
        let noLabelContent = try #require(noLabelItem["content"] as? [[String: Any]])
        #expect(noLabelContent.count == 1)
        #expect(noLabelContent[0]["type"] as? String == "input_image")
    }

    @Test func openAILiveSessionToolsReasoningAndToolOutputWithImageEncodeCleanly() throws {
        let update = OpenAILiveProtocol.sessionUpdateJSON(
            voice: "marin",
            instructions: "Act carefully.",
            outputMode: .nativeAudio,
            turnDetection: .serverVAD,
            tools: [["type": "function", "name": "desktop"]],
            reasoningEffort: "low",
            silenceDurationMs: 260
        )
        #expect(update.contains("\"desktop\""))
        #expect(update.contains("\"effort\":\"low\""))
        #expect(update.contains("\"silence_duration_ms\":260"))

        let jpeg = Data([0xFF, 0xD8, 0x09, 0x0A])
        let events = OpenAILiveProtocol.toolOutputWithImageEvents(
            callID: "call_42",
            output: "The screen changed.",
            jpeg: jpeg,
            label: "updated screen",
            itemID: "frame_99"
        )
        #expect(events.count == 3)
        #expect(events[0].contains("function_call_output"))
        #expect(events[0].contains("call_42"))
        #expect(events[1].contains("frame_99"))
        #expect(events[1].contains(jpeg.base64EncodedString()))
        #expect(events[2].contains("response.create"))
    }
}

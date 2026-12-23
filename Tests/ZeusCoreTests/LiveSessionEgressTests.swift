import Foundation
import Testing
@testable import ZeusCore

/// What a Gemini Live or OpenAI Realtime session writes to its socket. Both sessions build every payload through
/// these protocol builders, so a key in a tool result, the instructions, a typed turn or a screen label must not
/// survive them. Secrets are assembled at run time.
@Suite("Live session egress")
struct LiveSessionEgressTests {
    private let key = "sk-ant-" + String(repeating: "l", count: 30)
    private let card = "4111 1111 " + "1111 1111"

    private func parsed(_ json: String) -> Any? { try? JSONSerialization.jsonObject(with: Data(json.utf8)) }

    @Test func geminiToolResponsesHideSecretsAndStayValidJSON() throws {
        let output = "{\"password\":\"hunter2\",\"key\":\"\(key)\",\"note\":\"card \(card)\"}"
        let json = GeminiLiveProtocol.toolResponseJSON(id: "1", name: "read_screen", output: output)
        #expect(!json.contains(key) && !json.contains("hunter2") && !json.contains("4111"))
        #expect(parsed(json) != nil)
        let withImage = GeminiLiveProtocol.toolResponseJSON(id: "1", name: "n", output: "otp: 90817265", inlineJPEG: Data([1, 2, 3]))
        #expect(!withImage.contains("90817265"))
    }

    @Test func geminiSystemInstructionAndTextTurnsAreScrubbed() {
        let setup = GeminiLiveProtocol.setupJSON(systemInstruction: "Remembered: api key = \"\(key)\" and the weather is fine.")
        #expect(!setup.contains(key) && setup.contains("the weather is fine"))
        #expect(!GeminiLiveProtocol.clientTextJSON("my pin: 4821 and \(key)").contains(key))
        #expect(!GeminiLiveProtocol.clientTextJSON("my pin: 4821").contains("4821"))
        #expect(!GeminiLiveProtocol.clientTextWithImageJSON("card \(card)", jpeg: Data([1])).contains("4111"))
    }

    @Test func openAIToolOutputsHideSecretsAndStayValidJSON() throws {
        for events in [OpenAILiveProtocol.toolOutputEvents(callID: "c1", output: "password: hunter2 and \(key)"),
                       OpenAILiveProtocol.toolOutputWithImageEvents(callID: "c1", output: "password: hunter2 and \(key)", jpeg: Data([1, 2]), label: "Mail \(key)")] {
            for event in events {
                #expect(!event.contains(key) && !event.contains("hunter2"))
                #expect(parsed(event) != nil)
            }
        }
        let quoted = OpenAILiveProtocol.toolOutputEvents(callID: "c1", output: "{\"password\":\"hunter2\"}")
        #expect(!quoted.joined().contains("hunter2"))
    }

    @Test func openAIInstructionsTextTurnsAndScreenLabelsAreScrubbed() {
        let update = OpenAILiveProtocol.sessionUpdateJSON(instructions: "Remember: secret: \"correct horse\" and \(key). The weather is fine.")
        #expect(!update.contains(key) && !update.contains("correct horse") && update.contains("The weather is fine."))
        #expect(!OpenAILiveProtocol.clientTextTurnEvents("code \(card)").joined().contains("4111"))
        #expect(!OpenAILiveProtocol.imageFrameJSON(jpeg: Data([1]), label: "Tab \(key)").contains(key))
    }

    @Test func ordinaryTextPassesThroughUnchanged() {
        let events = OpenAILiveProtocol.toolOutputEvents(callID: "c1", output: "Clicked Save on 2026-12-17.")
        #expect(events.joined().contains("Clicked Save on 2026-12-17."))
        #expect(GeminiLiveProtocol.toolResponseJSON(id: "1", name: "n", output: "done").contains("done"))
    }
}

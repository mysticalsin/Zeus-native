import Foundation
import Testing
@testable import ZeusCore

@Suite("Voice and text understanding fixes")
struct VoiceUnderstandingFixTests {
    // MARK: Split UTF-8 (CORE-8)

    @Test func aCharacterSplitAcrossTwoReadsIsKeptWhole() {
        for text in ["é", "café 👍🏽 fin", "日本語"] {
            let bytes = Array(text.utf8)
            for cut in 0...bytes.count {
                let chunks = UTF8Chunks()
                let joined = chunks.feed(Data(bytes[..<cut])) + chunks.feed(Data(bytes[cut...])) + chunks.flush()
                #expect(joined == text, "\(text) cut at \(cut)")
            }
        }
        let broken = UTF8Chunks()
        #expect(broken.feed(Data([0x61, 0xC3])) == "a")
        #expect(broken.flush() == "\u{FFFD}")
    }

    // MARK: End of an OpenAI-compatible stream (CORE-13)

    @Test func onlyTheDoneMarkerOrAFinishReasonEndsAnAnswer() {
        #expect(OpenAICompat.marksEnd("data: [DONE]"))
        #expect(OpenAICompat.marksEnd(#"data: {"choices":[{"delta":{},"finish_reason":"stop"}]}"#))
        #expect(!OpenAICompat.marksEnd(#"data: {"choices":[{"delta":{"content":"Hi"},"finish_reason":null}]}"#))
        #expect(!OpenAICompat.marksEnd(""))
        #expect(!OpenAICompat.marksEnd(": keep-alive"))
    }

    // MARK: Fallback field write (VOICE-2)

    private struct Field: Equatable {
        var name: String
        var inTarget = true
        var secure = false
    }

    private func destination(captured: Field?, live: Field?) -> Field? {
        FocusedFieldWrite.destination(captured: captured, live: live,
                                      isSecure: { $0.secure }, belongsToTarget: { $0.inTarget })
    }

    @Test func aFallbackWriteNeverFollowsFocusThatMoved() {
        let started = Field(name: "started"), other = Field(name: "other")
        let spotlight = Field(name: "spotlight", inTarget: false)
        #expect(destination(captured: started, live: other) == started)
        #expect(destination(captured: started, live: spotlight) == started)
        #expect(destination(captured: nil, live: other) == other)
        #expect(destination(captured: nil, live: spotlight) == nil)
        #expect(destination(captured: nil, live: Field(name: "password", secure: true)) == nil)
        #expect(destination(captured: Field(name: "password", secure: true), live: other) == nil)
    }
}

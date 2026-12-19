import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Explanation and pointing requests go to a cloud model with the scene, the history and the app-built context.
/// Request construction only; no network, key or screen is touched.
@MainActor @Suite("Egress coverage in the app")
struct EgressCoverageAppTests {
    private let key = "sk-ant-" + String(repeating: "x", count: 30)

    private func input(prompt: String) -> ExplanationModelRequest {
        .init(turnID: UUID(), scene: .init(sessionID: UUID(), sceneID: UUID()), history: [], prompt: prompt)
    }

    @Test func theExplanationRequestTextLosesItsSecrets() throws {
        let config = AnyLLMConfig(baseURL: "https://model.example.invalid/v1/", model: "gpt-4o-mini")
        let request = try ExplanationHTTPProvider.request(input(prompt: "Explain why password: hunter2 and \(key) matter"), config: config, key: nil)
        let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
        #expect(!body.contains(key) && !body.contains("hunter2"))
        #expect(body.contains("Explain why"))
    }

    @Test func theSharedPromptBuilderBehindExplanationAndPointingScrubs() throws {
        let (_, reference) = try ExplanationHTTPProvider.prompt(for: input(prompt: "token=abc123def456 and \(key)"))
        #expect(!reference.contains(key) && !reference.contains("abc123def456"))
    }

    @Test func aDictationPromptWithASecretIsNotRewritten() {
        #expect(ClaudeRewriter.withholds("Rewrite this: my password: hunter2 for the portal"))
        #expect(ClaudeRewriter.withholds("Rewrite this: the key is \(key)"))
        #expect(!ClaudeRewriter.withholds("Rewrite this: see you at noon tomorrow"))
    }
}

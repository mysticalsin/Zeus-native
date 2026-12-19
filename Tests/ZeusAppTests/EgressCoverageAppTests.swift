import Foundation
import Network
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

    private final class ResumeFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false
        func claim() -> Bool { lock.withLock { defer { used = true }; return !used } }
    }

    /// A loopback server that answers every request with a redirect (or a plain 200) and counts its connections.
    private final class LoopbackServer: @unchecked Sendable {
        private let listener: NWListener
        private let lock = NSLock()
        private var hits = 0
        private let location: String?
        var count: Int { lock.withLock { hits } }

        init(redirectTo location: String?) throws {
            let parameters = NWParameters.tcp
            parameters.requiredInterfaceType = .loopback
            listener = try NWListener(using: parameters, on: .any)
            self.location = location
            listener.newConnectionHandler = { [weak self] connection in
                connection.start(queue: .global())
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { _, _, _, _ in
                    guard let self else { connection.cancel(); return }
                    self.lock.withLock { self.hits += 1 }
                    let head = self.location.map { "HTTP/1.1 307 Temporary Redirect\r\nLocation: \($0)\r\n" } ?? "HTTP/1.1 200 OK\r\n"
                    connection.send(content: Data((head + "Content-Length: 0\r\nConnection: close\r\n\r\n").utf8),
                                    completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }

        func start() async throws -> UInt16 {
            try await withCheckedThrowingContinuation { continuation in
                let flag = ResumeFlag()
                listener.stateUpdateHandler = { [listener] state in
                    switch state {
                    case .ready: if flag.claim() { continuation.resume(returning: listener.port?.rawValue ?? 0) }
                    case .failed(let error): if flag.claim() { continuation.resume(throwing: error) }
                    default: break
                    }
                }
                listener.start(queue: .global())
            }
        }

        func stop() { listener.cancel() }
    }

    @Test func aLoopbackGatewayRedirectIsRefusedNotFollowed() async throws {
        let target = try LoopbackServer(redirectTo: nil)
        let targetPort = try await target.start()
        let first = try LoopbackServer(redirectTo: "http://127.0.0.1:\(targetPort)/elsewhere")
        let port = try await first.start()
        defer { target.stop(); first.stop() }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/v1/chat/completions")!, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.httpBody = Data("{\"messages\":[]}".utf8)
        let (_, response) = try await DesktopCopilotAgent.liveTransport(request)
        #expect((response as? HTTPURLResponse)?.statusCode == 307)
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(target.count == 0, "the redirect target must never receive the body")
    }
}

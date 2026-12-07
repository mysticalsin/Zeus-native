import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import ZeusCore

private func kevSample(_ utterance: String = "open safari") -> SystemOneRequest {
    SystemOneRequest(
        model: "jev-latest",
        state: ["utterance": utterance],
        questions: [
            "intent": .choice("What does the user want?", ["app.open": "Open an app", "chat.answer": "Answer a question"]),
            "risk": .score("How risky?", ["read only", "reversible"]),
        ]
    )
}

private func httpResponse(url: URL, status: Int) -> HTTPURLResponse {
    HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
}

@Suite("Kev decision client, endpoint policy, and sidecar planner")
struct KevDecisionTests {
    @Test func endpointPolicyPermitsLoopbackAndHTTPSAndNormalizesSuffixes() {
        #expect(KevEndpointPolicy.normalizeBaseURL("") == KevEndpointPolicy.defaultBaseURL)
        #expect(KevEndpointPolicy.normalizeBaseURL("   ") == KevEndpointPolicy.defaultBaseURL)
        #expect(KevEndpointPolicy.normalizeBaseURL("http://127.0.0.1:8009/")?.absoluteString == "http://127.0.0.1:8009")
        #expect(KevEndpointPolicy.normalizeBaseURL("http://localhost:8008/v1/systemone")?.absoluteString == "http://localhost:8008")
        #expect(KevEndpointPolicy.normalizeBaseURL("http://[::1]:8009/v1/models/")?.absoluteString == "http://[::1]:8009")
        #expect(KevEndpointPolicy.normalizeBaseURL("https://my-kev.modal.run/v1/systemone")?.absoluteString == "https://my-kev.modal.run")
        #expect(KevEndpointPolicy.normalizeBaseURL("https://Kev.Example.com/api/v1/models")?.absoluteString == "https://kev.example.com/api")

        let local = KevEndpointPolicy.normalizeBaseURL("http://127.0.0.1:8009")!
        #expect(KevEndpointPolicy.isLoopback(local))
        #expect(KevEndpointPolicy.sidecarPort(for: local) == 8009)
        #expect(KevEndpointPolicy.systemOneURL(base: local).absoluteString == "http://127.0.0.1:8009/v1/systemone")
        #expect(KevEndpointPolicy.modelsURL(base: local).absoluteString == "http://127.0.0.1:8009/v1/models")

        let remote = KevEndpointPolicy.normalizeBaseURL("https://my-kev.modal.run")!
        #expect(!KevEndpointPolicy.isLoopback(remote))
        #expect(KevEndpointPolicy.sidecarPort(for: remote) == nil)
    }

    @Test func endpointPolicyRejectsCleartextRemoteCredentialsAndUnsafeSchemes() {
        let rejected = [
            "http://my-kev.modal.run",
            "http://192.168.1.50:8009",
            "http://10.0.0.2:8009",
            "https://user:secret@my-kev.modal.run",
            "http://user@127.0.0.1:8009",
            "http://127.0.0.1:8009?token=abc",
            "http://127.0.0.1:8009#frag",
            "file:///etc/passwd",
            "ftp://127.0.0.1:8009",
            "javascript:alert(1)",
            "not a url at all",
        ]
        for raw in rejected {
            #expect(KevEndpointPolicy.normalizeBaseURL(raw) == nil, "expected rejection for \(raw)")
        }

        // Privileged, missing, IPv6, subpath, or HTTPS ports cannot launch the 127.0.0.1 sidecar.
        #expect(KevEndpointPolicy.sidecarPort(for: URL(string: "http://127.0.0.1:80")!) == nil)
        #expect(KevEndpointPolicy.sidecarPort(for: URL(string: "http://127.0.0.1:1023")!) == nil)
        #expect(KevEndpointPolicy.sidecarPort(for: URL(string: "http://127.0.0.1")!) == nil)
        #expect(KevEndpointPolicy.sidecarPort(for: URL(string: "https://127.0.0.1:8009")!) == nil)
        #expect(KevEndpointPolicy.sidecarPort(for: URL(string: "http://[::1]:8009")!) == nil)
        #expect(KevEndpointPolicy.sidecarPort(for: URL(string: "http://127.0.0.1:8009/prefix")!) == nil)
        #expect(KevEndpointPolicy.sidecarPort(for: URL(string: "http://127.0.0.1:1024")!) == 1024)
        #expect(KevEndpointPolicy.sidecarPort(for: URL(string: "http://localhost:65535")!) == 65535)
    }

    @Test func kevDecisionDecodesCalibratedSystemOneResponseAtZeroCost() async throws {
        let body = #"{"model":"kev-latest","answers":{"intent":{"type":"choice","choice":"app.open","confidence":0.94,"probabilities":{"app.open":0.94,"chat.answer":0.06}},"risk":{"type":"score","score":0.12,"confidence":0.88,"probabilities":{"0":0.88,"1":0.12}}},"usage":{"input_tokens":64,"output_tokens":4},"latency_ms":19.4}"#
        let base = URL(string: "http://127.0.0.1:8009")!
        let provider = try #require(KevDecision(baseURL: base, key: "  ", timeout: 1) { request in
            #expect(request.url?.absoluteString == "http://127.0.0.1:8009/v1/systemone")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let sent = try JSONDecoder().decode(SystemOneRequest.self, from: request.httpBody ?? Data())
            #expect(sent.model == "kev-latest")
            return (Data(body.utf8), httpResponse(url: request.url!, status: 200))
        })

        let decision = try await provider.decide(kevSample())
        #expect(decision.source == .kev)
        #expect(decision.cost == 0)
        #expect(decision.inputTokens == 64)
        #expect(decision.answers["intent"]?.choice == "app.open")
        #expect(decision.answers["intent"]?.confidence == 0.94)
        #expect(decision.confidence == 0.88)
    }

    @Test func kevDecisionMapsHTTPBadJSONNegativeUsageAndTransportErrors() async throws {
        let base = URL(string: "http://127.0.0.1:8009")!

        let httpErr = try #require(KevDecision(baseURL: base) { request in
            (Data(), httpResponse(url: request.url!, status: 422))
        })
        await #expect(throws: DecisionError.http(422)) { _ = try await httpErr.decide(kevSample()) }

        let badJSON = try #require(KevDecision(baseURL: base) { request in
            (Data("not json".utf8), httpResponse(url: request.url!, status: 200))
        })
        await #expect(throws: DecisionError.badResponse) { _ = try await badJSON.decide(kevSample()) }

        let negativeUsage = try #require(KevDecision(baseURL: base) { request in
            let body = #"{"model":"kev-latest","answers":{},"usage":{"input_tokens":-1,"output_tokens":0}}"#
            return (Data(body.utf8), httpResponse(url: request.url!, status: 200))
        })
        await #expect(throws: DecisionError.badResponse) { _ = try await negativeUsage.decide(kevSample()) }

        let transportErr = try #require(KevDecision(baseURL: base) { _ in
            throw URLError(.cannotConnectToHost)
        })
        await #expect(throws: DecisionError.unavailable("kev")) { _ = try await transportErr.decide(kevSample()) }
    }

    @Test func kevDecisionSendsBearerAuthWhenConfiguredAndRejectsCleartextRemoteURL() async throws {
        #expect(KevDecision(baseURL: URL(string: "http://remote.example.com:8009")!) == nil)
        #expect(KevDecision(baseURL: URL(string: "https://user:pass@remote.example.com")!) == nil)

        let body = #"{"model":"kev-latest","answers":{"intent":{"type":"choice","choice":"app.open","confidence":0.91}},"usage":{"input_tokens":50,"output_tokens":2}}"#
        let remote = URL(string: "https://my-kev.modal.run")!
        let provider = try #require(KevDecision(baseURL: remote, key: "kev-secret-token", timeout: 1) { request in
            #expect(request.url?.absoluteString == "https://my-kev.modal.run/v1/systemone")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer kev-secret-token")
            return (Data(body.utf8), httpResponse(url: request.url!, status: 200))
        })

        let decision = try await provider.decide(kevSample())
        #expect(decision.source == .kev)
        #expect(decision.cost == 0)
    }

    @Test func kevProbeParsesModelsCardPrioritySanitizesSummaryAndMapsErrors() async {
        // Prefers kev-latest even when jev-latest appears first.
        let payload = #"{"models":[{"name":"jev-latest","run":"jaredpalmer/kev-0.8b@v1.0"},{"name":"kev-latest","description":"Kev pointer head","run":"jaredpalmer/kev-0.8b@v1.0","base":"Qwen/Qwen3.5-0.8B-Base","device":"mps","backend":"mlx","dtype":"bfloat16","temperature":1.02}]}"#
        let base = URL(string: "http://127.0.0.1:8009")!

        let ok = await KevDecision.probe(baseURL: base, key: "tok") { request in
            #expect(request.url?.absoluteString == "http://127.0.0.1:8009/v1/models")
            #expect(request.httpMethod == "GET")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
            return (Data(payload.utf8), httpResponse(url: request.url!, status: 200))
        }
        guard case .success(let info) = ok else {
            Issue.record("expected probe success")
            return
        }
        #expect(info.name == "kev-latest")
        #expect(info.backend == "mlx")
        #expect(info.compactSummary == "kev-0.8b on mlx")

        // Rejects blank model names.
        #expect(KevServerInfo.parse(from: Data(#"{"models":[{"name":"   "}]}"#.utf8)) == nil)

        // Untrusted remote summary strips newlines/control chars and bounds length.
        let untrusted = KevServerInfo(name: "kev-latest", run: "evil\nline\u{0007}two", backend: String(repeating: "x", count: 80))
        #expect(!untrusted.compactSummary.contains("\n"))
        #expect(!untrusted.compactSummary.contains("\u{0007}"))
        #expect(untrusted.compactSummary.count <= 80)

        let unauth = await KevDecision.probe(baseURL: base) { request in
            (Data(), httpResponse(url: request.url!, status: 401))
        }
        #expect(unauth == .failure(.unauthorized))

        let badJSON = await KevDecision.probe(baseURL: base) { request in
            (Data("{}".utf8), httpResponse(url: request.url!, status: 200))
        }
        #expect(badJSON == .failure(.badResponse))

        let serverErr = await KevDecision.probe(baseURL: base) { request in
            (Data(), httpResponse(url: request.url!, status: 503))
        }
        #expect(serverErr == .failure(.http(503)))

        let unsafe = await KevDecision.probe(baseURL: URL(string: "http://remote.example.com:8009")!)
        #expect(unsafe == .failure(.invalidEndpoint))
    }

    @Test func kevConfigDefaultsToDisabledAndRoundTripsInTempSuite() {
        let suite = NSTemporaryDirectory() + "zeus.test.kev.config.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        let initial = KevConfig.load(from: defaults)
        #expect(!initial.enabled)
        #expect(initial.endpoint == "http://127.0.0.1:8009")
        #expect(initial.model == .kev0_8B)
        #expect(initial.isLocalEndpoint)

        let updated = KevConfig(enabled: true, endpoint: "https://my-kev.modal.run", model: .kev4B)
        updated.save(to: defaults)
        let loaded = KevConfig.load(from: defaults)
        #expect(loaded == updated)
        #expect(!loaded.isLocalEndpoint)

        // Unknown stored model string falls back safely to .kev0_8B.
        defaults.set("jaredpalmer/kev-unknown@v9", forKey: KevConfig.Keys.model)
        #expect(KevConfig.load(from: defaults).model == .kev0_8B)
    }

    @Test func kevKeyPrefersKeychainOverEnv() {
        let suite = NSTemporaryDirectory() + "zeus.test.kev.key.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }

        let empty = KeychainStore(backend: MemoryKeychain(), defaults: defaults)
        #expect(KevKey.load(from: empty, env: [:]) == nil)
        #expect(KevKey.load(from: empty, env: ["KEV_API_KEY": "  env-secret  "]) == "env-secret")

        let stored = KeychainStore(backend: MemoryKeychain(["com.zeus.app|kev-api-key": "kc-secret"]), defaults: defaults)
        #expect(KevKey.load(from: stored, env: ["KEV_API_KEY": "env-secret"]) == "kc-secret")
    }

    @Test func sidecarPlanPinsCommitNeverUsesPipAndAlwaysBindsLoopback() {
        let support = URL(fileURLWithPath: "/tmp/zeus-kev-test", isDirectory: true)
        let repo = KevSidecarPlan.repoDirectory(supportDirectory: support)
        #expect(KevSidecarPlan.pinnedCommit.count == 40)
        #expect(KevSidecarPlan.pinnedCommit.allSatisfy { $0.isHexDigit })

        let fetch = KevSidecarPlan.fetchArguments(repoDirectory: repo)
        #expect(fetch.contains(KevSidecarPlan.repositoryURL))
        #expect(fetch.contains(KevSidecarPlan.pinnedCommit))

        let sync = KevSidecarPlan.syncArguments(repoDirectory: repo)
        #expect(sync == ["sync", "--directory", repo.path, "--extra", "serve", "--no-dev"])
        #expect(!sync.contains("pip"))

        let serve = KevSidecarPlan.pythonServeArguments(model: .kev4B, port: 8009)
        #expect(serve == ["-m", "kev.serve", "--run", "jaredpalmer/kev-4b@v1.0", "--host", "127.0.0.1", "--port", "8009"])
        #expect(serve?.contains("0.0.0.0") == false)
        #expect(KevSidecarPlan.pythonServeArguments(model: .kev0_8B, port: 80) == nil)
        #expect(KevSidecarPlan.pythonServeArguments(model: .kev0_8B, port: 70000) == nil)

        let pyproject = repo.appendingPathComponent("pyproject.toml").path
        let venvPy = KevSidecarPlan.venvPythonPath(supportDirectory: support).path
        #expect(!KevSidecarPlan.isInstalled(supportDirectory: support, fileExists: { $0 == pyproject }))
        #expect(!KevSidecarPlan.isInstalled(supportDirectory: support, fileExists: { $0 == venvPy }))
        #expect(KevSidecarPlan.isInstalled(supportDirectory: support, fileExists: { $0 == pyproject || $0 == venvPy }))
    }

    @Test func diagnosticSanitizerRedactsSecretsAndBoundsLength() {
        let bearer = KevSidecarPlan.sanitizeDiagnosticLine("first line\nAuth failed for Bearer super-secret-key-123\n")
        #expect(!bearer.contains("super-secret-key-123"))
        #expect(bearer.contains("[redacted]"))

        let envLeak = KevSidecarPlan.sanitizeDiagnosticLine("env KEV_API_KEY=top-secret-456")
        #expect(!envLeak.contains("top-secret-456"))
        #expect(envLeak.contains("[redacted]"))

        let headerLeak = KevSidecarPlan.sanitizeDiagnosticLine("Header Authorization: Basic dXNlcjpwYXNz")
        #expect(!headerLeak.contains("dXNlcjpwYXNz"))
        #expect(headerLeak.contains("[redacted]"))

        let huge = String(repeating: "a", count: 400)
        #expect(KevSidecarPlan.sanitizeDiagnosticLine(huge, maxLength: 100).count == 100)
        #expect(KevSidecarPlan.sanitizeDiagnosticLine(huge, maxLength: 0) == "")
        #expect(KevSidecarPlan.sanitizeDiagnosticLine(huge, maxLength: -5) == "")
    }

    @Test func readinessStateMachineCoversEveryStateCleanly() {
        let info = KevServerInfo(name: "kev-latest", run: "jaredpalmer/kev-0.8b@v1.0", backend: "mlx")
        let states: [KevReadiness] = [
            .disabled, .invalidEndpoint, .notInstalled, .installing,
            .stopped, .starting, .ready(info), .unreachable("Could not reach Kev."),
        ]
        for state in states {
            #expect(!state.statusPillText.isEmpty)
            #expect(!state.statusText.isEmpty)
            #expect(!state.statusText.contains("\u{2014}"))
        }
        #expect(KevReadiness.ready(info).isReady)
        #expect(!KevReadiness.stopped.isReady)
        #expect(KevReadiness.installing.isBusy)
        #expect(KevReadiness.starting.isBusy)
        #expect(!KevReadiness.ready(info).isBusy)

        for choice in KevModelChoice.allCases {
            #expect(KevModelChoice.fromDisplayName(choice.displayName) == choice)
            #expect(KevModelChoice.fromDisplayName(choice.shortName) == choice)
            #expect(KevModelChoice.fromDisplayName(choice.rawValue) == choice)
        }
    }

    @Test func endpointPolicyNormalizerIsIdempotentAndSidecarAlwaysBindsLoopback() {
        let validInputs = [
            "",
            "  ",
            "http://127.0.0.1:8009",
            "http://127.0.0.1:8009/",
            "http://127.0.0.1:8009/v1/systemone",
            "http://127.0.0.1:8009/v1/models/",
            "http://localhost:9000/v1/models",
            "http://[::1]:8009",
            "https://kev.example.com",
            "https://KEV.Example.COM/prefix/v1/systemone/",
            "https://kev.example.com:8443/v1/models",
        ]
        for raw in validInputs {
            guard let normalized = KevEndpointPolicy.normalizeBaseURL(raw) else {
                Issue.record("expected valid normalization for \(raw)")
                continue
            }
            #expect(KevEndpointPolicy.normalizeBaseURL(normalized.absoluteString) == normalized)
            #expect(KevEndpointPolicy.normalizeBaseURL(KevEndpointPolicy.systemOneURL(base: normalized).absoluteString) == normalized)
            #expect(KevEndpointPolicy.normalizeBaseURL(KevEndpointPolicy.modelsURL(base: normalized).absoluteString) == normalized)
            #expect(AnyLLMEndpointPolicy.permits(normalized))
            if let port = KevEndpointPolicy.sidecarPort(for: normalized) {
                #expect(KevEndpointPolicy.isLoopback(normalized))
                #expect(normalized.scheme == "http")
                #expect((1024...65535).contains(port))
                for model in KevModelChoice.allCases {
                    let args = KevSidecarPlan.pythonServeArguments(model: model, port: port)
                    #expect(args == ["-m", "kev.serve", "--run", model.rawValue, "--host", "127.0.0.1", "--port", String(port)])
                }
            }
        }
    }
}

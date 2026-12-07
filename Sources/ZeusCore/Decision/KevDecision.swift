import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Pinned Kev 1.0 checkpoints published under Apache-2.0 (`https://github.com/jaredpalmer/kev`).
/// Each Hugging Face repo carries a `v1.0` tag so weights resolve deterministically.
public enum KevModelChoice: String, CaseIterable, Codable, Equatable, Sendable {
    case kev0_8B = "jaredpalmer/kev-0.8b@v1.0"
    case kev4B = "jaredpalmer/kev-4b@v1.0"
    case kev9B = "jaredpalmer/kev-9b@v1.0"
    case kev27B = "jaredpalmer/kev-27b@v1.0"

    public var shortName: String {
        switch self {
        case .kev0_8B: "Kev-0.8B"
        case .kev4B: "Kev-4B"
        case .kev9B: "Kev-9B"
        case .kev27B: "Kev-27B"
        }
    }

    public var displayName: String {
        switch self {
        case .kev0_8B: "Kev-0.8B (~2 GB)"
        case .kev4B: "Kev-4B (~8 GB)"
        case .kev9B: "Kev-9B (~18 GB)"
        case .kev27B: "Kev-27B (~54 GB)"
        }
    }

    public var memoryHint: String {
        switch self {
        case .kev0_8B: "Fast on any Apple Silicon Mac via MLX on 127.0.0.1."
        case .kev4B: "Balanced local accuracy; recommended for 16 GB+ Macs."
        case .kev9B: "Strong local calibration; needs 24 GB+ unified memory."
        case .kev27B: "Maximum calibration; needs 64 GB+ unified memory."
        }
    }

    public static let allDisplayNames: [String] = allCases.map(\.displayName)

    public static func fromDisplayName(_ title: String) -> KevModelChoice? {
        allCases.first { $0.displayName == title || $0.shortName == title || $0.rawValue == title }
    }
}

/// Endpoint validation and URL derivation for local and self-hosted Kev servers.
/// Loopback HTTP (`127.0.0.1`, `localhost`, `::1`) and remote HTTPS are permitted; cleartext
/// non-loopback HTTP and embedded URL credentials are always rejected.
public enum KevEndpointPolicy {
    public static let defaultPort = 8009
    public static let defaultBaseURLString = "http://127.0.0.1:8009"
    public static let defaultBaseURL = URL(string: defaultBaseURLString)!

    public static func normalizeBaseURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return defaultBaseURL }
        guard var components = URLComponents(string: trimmed) else { return nil }
        guard components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else { return nil }
        guard let rawScheme = components.scheme, !rawScheme.isEmpty,
              let rawHost = components.host, !rawHost.isEmpty else { return nil }
        let scheme = rawScheme.lowercased()
        let host = rawHost.lowercased()
        if let port = components.port, !(1...65535).contains(port) { return nil }
        switch scheme {
        case "https":
            break
        case "http":
            guard AnyLLMEndpointPolicy.isLoopback(host) else { return nil }
        default:
            return nil
        }

        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        for suffix in ["/v1/systemone", "/v1/models"] {
            if path.lowercased().hasSuffix(suffix) {
                path.removeLast(suffix.count)
                break
            }
        }
        while path.hasSuffix("/") { path.removeLast() }
        components.scheme = scheme
        if !host.contains(":") { components.host = host }
        components.path = path
        guard let url = components.url, AnyLLMEndpointPolicy.permits(url) else { return nil }
        return url
    }

    public static func isLoopback(_ url: URL) -> Bool {
        guard let host = url.host else { return false }
        return AnyLLMEndpointPolicy.isLoopback(host)
    }

    /// Valid unprivileged IPv4 loopback port at root path for Zeus's opt-in sidecar (`--host 127.0.0.1`).
    public static func sidecarPort(for url: URL) -> Int? {
        guard url.scheme?.lowercased() == "http",
              let host = url.host?.lowercased(), host == "127.0.0.1" || host == "localhost",
              url.path.isEmpty || url.path == "/",
              let port = url.port, (1024...65535).contains(port) else { return nil }
        return port
    }

    public static func systemOneURL(base: URL) -> URL {
        base.appendingPathComponent("v1").appendingPathComponent("systemone")
    }

    public static func modelsURL(base: URL) -> URL {
        base.appendingPathComponent("v1").appendingPathComponent("models")
    }
}

/// Persisted Kev preferences. Disabled by default so Zeus makes zero launch-time connections or spawns.
public struct KevConfig: Equatable, Sendable {
    public enum Keys {
        public static let enabled = "intelligence.kevEnabled"
        public static let endpoint = "intelligence.kevEndpoint"
        public static let model = "intelligence.kevModel"
    }

    public var enabled: Bool
    public var endpoint: String
    public var model: KevModelChoice

    public static let `default` = KevConfig(enabled: false, endpoint: KevEndpointPolicy.defaultBaseURLString, model: .kev0_8B)

    public init(enabled: Bool = false, endpoint: String = KevEndpointPolicy.defaultBaseURLString, model: KevModelChoice = .kev0_8B) {
        self.enabled = enabled
        self.endpoint = endpoint
        self.model = model
    }

    public var resolvedBaseURL: URL? { KevEndpointPolicy.normalizeBaseURL(endpoint) }
    public var isLocalEndpoint: Bool { resolvedBaseURL.map(KevEndpointPolicy.isLoopback) ?? false }
    public var sidecarPort: Int? { resolvedBaseURL.flatMap(KevEndpointPolicy.sidecarPort) }

    public static func load(from defaults: UserDefaults) -> KevConfig {
        let enabled = defaults.bool(forKey: Keys.enabled)
        let endpoint = defaults.string(forKey: Keys.endpoint) ?? KevEndpointPolicy.defaultBaseURLString
        let model = defaults.string(forKey: Keys.model).flatMap(KevModelChoice.init(rawValue:)) ?? .kev0_8B
        return KevConfig(enabled: enabled, endpoint: endpoint, model: model)
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(enabled, forKey: Keys.enabled)
        defaults.set(endpoint, forKey: Keys.endpoint)
        defaults.set(model.rawValue, forKey: Keys.model)
    }
}

/// Optional bearer key for a self-hosted or protected Kev server (`KEV_API_KEY`).
public enum KevKey {
    public static let account = "kev-api-key"

    /// Consolidated Keychain item first, then `KEV_API_KEY` environment variable.
    public static func load(from store: KeychainStore, env: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        if let key = store.get(account)?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty { return key }
        if let key = env["KEV_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty { return key }
        return nil
    }
}

/// Health card returned by `GET /v1/models` on a running `kev.serve` instance.
public struct KevServerInfo: Codable, Equatable, Sendable {
    public var name: String
    public var run: String?
    public var base: String?
    public var device: String?
    public var backend: String?
    public var dtype: String?
    public var temperature: Double?

    public init(name: String, run: String? = nil, base: String? = nil, device: String? = nil,
                backend: String? = nil, dtype: String? = nil, temperature: Double? = nil) {
        self.name = name
        self.run = run
        self.base = base
        self.device = device
        self.backend = backend
        self.dtype = dtype
        self.temperature = temperature
    }

    private struct Envelope: Codable {
        var models: [KevServerInfo]
    }

    public static func parse(from data: Data) -> KevServerInfo? {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              !envelope.models.isEmpty else { return nil }
        let chosen = envelope.models.first(where: { $0.name == "kev-latest" })
            ?? envelope.models.first(where: { $0.name == "jev-latest" })
            ?? envelope.models.first
        guard let chosen, !chosen.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return chosen
    }

    /// Short sanitized summary for the Settings status row (e.g. "kev-0.8b on mlx").
    public var compactSummary: String {
        let rawLabel: String = {
            guard let raw = run, !raw.isEmpty else { return name }
            let withoutOwner = raw.split(separator: "/").last.map(String.init) ?? raw
            return withoutOwner.split(separator: "@").first.map(String.init) ?? withoutOwner
        }()
        let modelLabel = KevSidecarPlan.sanitizeDiagnosticLine(rawLabel, maxLength: 48)
        let safeModel = modelLabel.isEmpty ? "kev" : modelLabel
        if let backend = backend.map({ KevSidecarPlan.sanitizeDiagnosticLine($0, maxLength: 24) }), !backend.isEmpty {
            return "\(safeModel) on \(backend)"
        }
        if let device = device.map({ KevSidecarPlan.sanitizeDiagnosticLine($0, maxLength: 24) }), !device.isEmpty {
            return "\(safeModel) on \(device)"
        }
        return safeModel
    }
}

public enum KevProbeError: Error, Equatable, Sendable {
    case invalidEndpoint
    case unauthorized
    case http(Int)
    case badResponse
    case unreachable

    public var message: String {
        switch self {
        case .invalidEndpoint: "Invalid Kev endpoint. Use http://127.0.0.1:8009 or an https:// server."
        case .unauthorized: "Kev rejected the API key (HTTP 401). Save the matching KEV_API_KEY."
        case .http(let code): "Kev returned HTTP \(code)."
        case .badResponse: "The endpoint answered, but not with a Kev /v1/models response."
        case .unreachable: "Could not reach Kev at this endpoint."
        }
    }
}

/// Explicit lifecycle state machine for the Kev decision server (Settings > Engine).
public enum KevReadiness: Equatable, Sendable {
    case disabled
    case invalidEndpoint
    case notInstalled
    case installing
    case stopped
    case starting
    case ready(KevServerInfo)
    case unreachable(String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    public var isBusy: Bool {
        switch self {
        case .installing, .starting: true
        default: false
        }
    }

    public var statusPillText: String {
        switch self {
        case .disabled: "Off"
        case .invalidEndpoint: "Invalid URL"
        case .notInstalled: "Not installed"
        case .installing: "Installing"
        case .stopped: "Stopped"
        case .starting: "Starting"
        case .ready: "On"
        case .unreachable: "Unavailable"
        }
    }

    public var statusText: String {
        switch self {
        case .disabled: "Off. Turn on to route commands through local or self-hosted Kev before cloud Jev."
        case .invalidEndpoint: "Endpoint must be local loopback (http://127.0.0.1) or remote https://."
        case .notInstalled: "Not installed yet. Click Set up Kev to install from source, or enter a remote https:// URL."
        case .installing: "Installing Kev from source with uv. This runs once."
        case .stopped: "Installed on this Mac. Click Start to run the local server."
        case .starting: "Starting local Kev server and loading weights."
        case .ready(let info): "Ready (\(info.compactSummary)). Runs before cloud Jev at no cost."
        case .unreachable(let reason): reason
        }
    }
}

/// System One decision provider targeting a local or self-hosted Kev server (`kev.serve`).
/// Uses an ephemeral, no-redirect transport on Apple platforms and records $0.00 cost.
public struct KevDecision: DecisionProvider {
    public let source = Decision.Source.kev
    public let baseURL: URL
    private let client: SystemOneClient
    public static let defaultTimeout: TimeInterval = 2.0

    public init?(baseURL: URL, key: String? = nil, timeout: TimeInterval = defaultTimeout,
                 transport: (@Sendable (URLRequest) async throws -> (Data, URLResponse))? = nil) {
        guard AnyLLMEndpointPolicy.permits(baseURL) else { return nil }
        let normalizedKey = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveKey = (normalizedKey?.isEmpty == false) ? normalizedKey : nil
        let resolvedTransport = transport ?? Self.defaultTransport
        self.baseURL = baseURL
        self.client = SystemOneClient(
            source: .kev,
            endpoint: KevEndpointPolicy.systemOneURL(base: baseURL),
            key: effectiveKey,
            timeout: timeout,
            transport: resolvedTransport
        )
    }

    public func decide(_ request: SystemOneRequest) async throws -> Decision {
        guard AnyLLMEndpointPolicy.permits(baseURL) else { throw DecisionError.unavailable(source.rawValue) }
        var body = request
        body.model = "kev-latest"
        return try await client.decide(body)
    }

    /// Probes `GET /v1/models` to verify a running Kev server and discover its loaded checkpoint and backend.
    public static func probe(baseURL: URL, key: String? = nil, timeout: TimeInterval = 2.0,
                             transport: (@Sendable (URLRequest) async throws -> (Data, URLResponse))? = nil) async -> Result<KevServerInfo, KevProbeError> {
        guard AnyLLMEndpointPolicy.permits(baseURL) else { return .failure(.invalidEndpoint) }
        var request = URLRequest(url: KevEndpointPolicy.modelsURL(base: baseURL), timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let resolvedTransport = transport ?? Self.defaultTransport
        let data: Data, response: URLResponse
        do {
            (data, response) = try await resolvedTransport(request)
        } catch {
            return .failure(.unreachable)
        }
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 || http.statusCode == 403 { return .failure(.unauthorized) }
            if http.statusCode != 200 { return .failure(.http(http.statusCode)) }
        }
        guard let info = KevServerInfo.parse(from: data) else { return .failure(.badResponse) }
        return .success(info)
    }

    private static var defaultTransport: @Sendable (URLRequest) async throws -> (Data, URLResponse) {
        #if !canImport(FoundationNetworking)
        return { try await AnyLLMHTTPTransport.data(for: $0) }
        #else
        return { try await URLSession.shared.data(for: $0) }
        #endif
    }
}

/// Pure command and path planner for Zeus's opt-in local Kev sidecar.
/// Installs exclusively from the pinned GitHub commit via `uv sync --extra serve --no-dev`
/// (never `pip install kev`, which is an unrelated PyPI package) and always binds `127.0.0.1`.
public enum KevSidecarPlan {
    public static let repositoryURL = "https://github.com/jaredpalmer/kev.git"
    public static let pinnedCommit = "0588f85f17efe63b02b759afce26e2a40e5fad52"
    public static let supportFolderName = "Kev"

    public static func installDirectory(supportDirectory: URL = ZeusPaths.supportDirectory) -> URL {
        supportDirectory.appendingPathComponent(supportFolderName, isDirectory: true)
    }

    public static func repoDirectory(supportDirectory: URL = ZeusPaths.supportDirectory) -> URL {
        installDirectory(supportDirectory: supportDirectory).appendingPathComponent("repo", isDirectory: true)
    }

    public static func venvPythonPath(supportDirectory: URL = ZeusPaths.supportDirectory) -> URL {
        repoDirectory(supportDirectory: supportDirectory)
            .appendingPathComponent(".venv", isDirectory: true)
            .appendingPathComponent("bin", isDirectory: true)
            .appendingPathComponent("python")
    }

    public static func isInstalled(supportDirectory: URL = ZeusPaths.supportDirectory,
                                   fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> Bool {
        let pyproject = repoDirectory(supportDirectory: supportDirectory).appendingPathComponent("pyproject.toml").path
        let python = venvPythonPath(supportDirectory: supportDirectory).path
        return fileExists(pyproject) && fileExists(python)
    }

    public static func uvSearchPaths(home: String) -> [String] {
        [
            "\(home)/.local/bin/uv",
            "/opt/homebrew/bin/uv",
            "/usr/local/bin/uv",
            "\(home)/.cargo/bin/uv",
        ]
    }

    public static func gitSearchPaths() -> [String] {
        ["/usr/bin/git", "/opt/homebrew/bin/git", "/usr/local/bin/git"]
    }

    public static func initArguments(repoDirectory: URL) -> [String] {
        ["init", repoDirectory.path]
    }

    public static func fetchArguments(repoDirectory: URL) -> [String] {
        ["-C", repoDirectory.path, "fetch", "--depth", "1", repositoryURL, pinnedCommit]
    }

    public static func checkoutArguments(repoDirectory: URL) -> [String] {
        ["-C", repoDirectory.path, "checkout", "--detach", "--force", "FETCH_HEAD"]
    }

    public static func syncArguments(repoDirectory: URL) -> [String] {
        ["sync", "--directory", repoDirectory.path, "--extra", "serve", "--no-dev"]
    }

    /// Direct python invocation of `kev.serve` inside the synced venv; always binds `127.0.0.1`.
    public static func pythonServeArguments(model: KevModelChoice, port: Int) -> [String]? {
        guard (1024...65535).contains(port) else { return nil }
        return ["-m", "kev.serve", "--run", model.rawValue, "--host", "127.0.0.1", "--port", String(port)]
    }

    /// Redacts secrets (`Bearer`, `Authorization:`, `KEV_API_KEY=`) and extracts one concise printable line.
    public static func sanitizeDiagnosticLine(_ raw: String, maxLength: Int = 220) -> String {
        let limit = max(0, maxLength)
        guard limit > 0 else { return "" }
        let lines = raw
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard var line = lines.last else { return "" }
        for marker in ["Bearer ", "Authorization:", "KEV_API_KEY="] {
            if let range = line.range(of: marker, options: .caseInsensitive) {
                line = String(line[..<range.upperBound]) + "[redacted]"
            }
        }
        let cleaned = line.unicodeScalars
            .filter { $0.value >= 32 && $0.value != 127 }
            .map(String.init)
            .joined()
        if cleaned.count <= limit { return cleaned }
        return String(cleaned.prefix(limit))
    }
}

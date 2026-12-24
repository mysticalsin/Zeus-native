import Foundation
import ZeusCore

/// Opt-in background scheduler for HTTPS `BrowserPageWatch` monitors.
///
/// Privacy & zero-surprise contract:
/// - Strictly gated on `FeatureSettings.browserAgentWatchesEnabled()` (OFF by default and listed in
///   `SettingsStore.neverEnabledByImport`).
/// - Zero timers, background tasks, or network fetches at launch when disabled or during snapshots.
/// - Fetches only validated public `https://` URLs using an ephemeral `URLSession` with no cookies,
///   no credential storage, no cache, no HTTP redirects, and a 256 KB streaming response cap.
/// - Posts a polite Notch alert when a watch condition matches, and stops cleanly on quit.
@MainActor
final class BrowserPageWatchController {
    static let shared = BrowserPageWatchController()
    nonisolated static let maxResponseBytes = 256 * 1024
    static let pollIntervalSeconds: TimeInterval = 60

    weak var notch: NotchController?

    private let store: BrowserPageWatchStore
    private let defaults: UserDefaults
    private let fetcher: @Sendable (URL) async throws -> String
    private var timer: Timer?
    private var checkTask: Task<Void, Never>?
    private var runGeneration: UInt64 = 0
    private(set) var isActive = false
    private(set) var isChecking = false

    init(
        store: BrowserPageWatchStore = BrowserPageWatchStore(),
        defaults: UserDefaults = .standard,
        fetcher: (@Sendable (URL) async throws -> String)? = nil
    ) {
        self.store = store
        self.defaults = defaults
        self.fetcher = fetcher ?? Self.defaultFetch
    }

    /// Starts or stops the repeating watch timer based strictly on the opt-in Settings switch.
    func syncFromSettings() {
        guard !TopBarStyle.isSnapshotSafe,
              FeatureSettings.browserAgentWatchesEnabled(defaults: defaults) else {
            stop()
            return
        }
        guard timer == nil else { return }
        isActive = true
        timer = Timer.scheduledTimer(withTimeInterval: Self.pollIntervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isActive, !self.isChecking else { return }
                self.checkTask = Task { @MainActor [weak self] in
                    _ = await self?.checkDueWatches()
                }
            }
        }
    }

    func stop() {
        runGeneration &+= 1
        timer?.invalidate()
        timer = nil
        checkTask?.cancel()
        checkTask = nil
        isActive = false
        isChecking = false
    }

    /// Evaluates every enabled watch whose interval has elapsed. Returns empty immediately when opt-in is off.
    @discardableResult
    func checkDueWatches(now: Date = Date()) async -> [BrowserPageWatch.Evaluation] {
        guard FeatureSettings.browserAgentWatchesEnabled(defaults: defaults) else {
            stop()
            return []
        }
        guard !isChecking else { return [] }
        let generation = runGeneration
        isChecking = true
        defer {
            if runGeneration == generation {
                isChecking = false
            }
        }

        let watches = store.load()
        var evaluations: [BrowserPageWatch.Evaluation] = []
        var updatesByID: [String: (checkedAt: Date, digest: String, triggeredAt: Date?, matched: Bool)] = [:]

        for watch in watches {
            guard !Task.isCancelled, runGeneration == generation,
                  FeatureSettings.browserAgentWatchesEnabled(defaults: defaults) else {
                return evaluations
            }
            guard watch.isDue(now: now),
                  let safeString = BrowserPageWatch.validatedURL(watch.url),
                  let url = URL(string: safeString) else { continue }
            do {
                let text = try await fetcher(url)
                guard !Task.isCancelled, runGeneration == generation,
                      FeatureSettings.browserAgentWatchesEnabled(defaults: defaults) else {
                    return evaluations
                }
                let eval = watch.evaluate(pageText: text)
                let alert = watch.shouldAlert(eval)
                let triggeredAt = alert ? now : watch.lastTriggeredAt
                if alert {
                    postMatchAlert(for: watch, evaluation: eval, at: now)
                }
                updatesByID[watch.id] = (checkedAt: now, digest: eval.digest, triggeredAt: triggeredAt, matched: eval.matched)
                evaluations.append(eval)
            } catch {
                NSLog("[ZEUS] page watch %@ check failed: %@", watch.name, String(describing: error))
            }
        }

        if !updatesByID.isEmpty, !Task.isCancelled, runGeneration == generation,
           FeatureSettings.browserAgentWatchesEnabled(defaults: defaults) {
            // Re-load from disk before writing so concurrent user edits or deletions are preserved.
            var latest = store.load()
            for idx in latest.indices {
                if let update = updatesByID[latest[idx].id] {
                    latest[idx].lastCheckedAt = update.checkedAt
                    latest[idx].lastDigest = update.digest
                    latest[idx].lastMatched = update.matched
                    if let triggeredAt = update.triggeredAt {
                        latest[idx].lastTriggeredAt = triggeredAt
                    }
                }
            }
            try? store.save(latest)
        }
        return evaluations
    }

    private func postMatchAlert(for watch: BrowserPageWatch, evaluation: BrowserPageWatch.Evaluation, at now: Date) {
        notch?.postAlert(AlertItem(
            id: "page-watch-\(watch.id)-\(Int(now.timeIntervalSince1970))",
            appID: ZeusPaths.bundleIdentifier,
            appName: "Zeus Page Watch",
            title: watch.name,
            body: evaluation.summary,
            priority: .normal,
            postedAt: now
        ))
    }

    /// Ephemeral HTTPS fetch with no cookies, no credentials, no disk cache, no redirects, and a 256 KB streaming cap.
    private nonisolated static func defaultFetch(_ url: URL) async throws -> String {
        guard BrowserPageWatch.validatedURL(url.absoluteString) != nil else {
            throw BridgeError(code: "blocked_url", message: "Watch URL must be a valid public https:// address.")
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 15

        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("text/html, text/plain;q=0.9", forHTTPHeaderField: "Accept")

        let delegate = NoRedirectDelegate()
        let (bytes, response) = try await session.bytes(for: request, delegate: delegate)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw BridgeError(code: "watch_http_error", message: "Page watch received a non-2xx response.")
        }

        var buffer = Data()
        buffer.reserveCapacity(min(maxResponseBytes, 32_768))
        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count >= maxResponseBytes { break }
        }
        let rawText = String(decoding: buffer, as: UTF8.self)
        return BrowserUseMapping.plainText(fromHTML: rawText, limit: 65_536)
    }

    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}

import Foundation
import ZeusCore

/// Runs Spotlight for a file ask. The query is built in `SpotlightQuery`; this only launches `mdfind`.
enum SpotlightClient {
    static func paths(matching query: String, limit: Int = 8) -> [String] {
        guard limit > 0 else { return [] }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = [SpotlightQuery.expression(for: query)]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [] }
        let handle = pipe.fileHandleForReading
        defer {
            if process.isRunning { process.terminate() }
            try? handle.close()
        }
        // Drain output incrementally so large Spotlight result sets never fill the 64 KB pipe buffer.
        let maxBytes = 256 * 1024
        var buffer = Data()
        var newlineCount = 0
        while buffer.count < maxBytes && newlineCount < limit {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            let remaining = maxBytes - buffer.count
            let slice = chunk.count > remaining ? chunk.prefix(remaining) : chunk[...]
            buffer.append(slice)
            newlineCount += slice.reduce(0) { $0 + ($1 == 0x0A ? 1 : 0) }
        }
        let text = String(decoding: buffer, as: UTF8.self)
        return text.split(separator: "\n").prefix(limit).map { String($0) }
    }
}

/// Reads a page as text when the ask names a URL. Short timeout, no screenshot.
enum PageFetch {
    private static let maxBodyBytes = 2 * 1024 * 1024

    fileprivate static func isAllowedURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.user == nil, url.password == nil,
              let host = url.host, !host.isEmpty,
              !ExpiringLinkPolicy.isDisallowedMetadataHost(host) else { return false }
        return true
    }

    static func text(from url: URL) async -> String? {
        guard isAllowedURL(url) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 3)
        request.setValue("Zeus", forHTTPHeaderField: "User-Agent")
        guard let (bytes, response) = try? await URLSession.shared.bytes(for: request, delegate: PageFetchRedirectGuard()),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let finalURL = http.url, isAllowedURL(finalURL) else { return nil }
        if http.expectedContentLength > Int64(maxBodyBytes) { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                if data.count >= maxBodyBytes { break }
                data.append(byte)
            }
        } catch {
            return nil
        }
        guard let html = String(data: data, encoding: .utf8) else { return nil }
        let plain = PageText.plain(html)
        guard !plain.isEmpty else { return nil }
        return PageText.truncate(plain, to: PageText.defaultExtractLimit)
    }
}

private final class PageFetchRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if let target = request.url, PageFetch.isAllowedURL(target) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }
}

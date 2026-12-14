import AppKit
import ImageIO
import Observation
import SwiftUI
import ZeusCore

/// Album art for what is playing, found by the source's `artworkStrategy`. Spotify: the public oEmbed thumbnail
/// of the track in its notification. Apple Music: the iTunes Search API. Both need no key and no permission; Apple
/// Events (`artwork url of current track`, `data of artwork 1`) are only a fallback when Automation is already
/// allowed. Covers are cached in ~/Library/Caches/Zeus/artwork (LRU, 50 MB). A browser page's cover is the page's
/// own https link, fetched without cookies (see `sessionConfiguration`), kept in memory only and never read from or written to that folder.
@MainActor
@Observable
final class ArtworkStore {
    static let shared = ArtworkStore()

    /// The cover for `currentKey`; nil while it loads or when nothing could be found.
    private(set) var image: NSImage?
    private(set) var currentKey: String?
    /// The cover's own colour, lifted for light on black.
    private(set) var glow: ArtworkColor.RGB?

    @ObservationIgnored private var memory: [String: (image: NSImage, glow: ArtworkColor.RGB?)] = [:]
    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var taskGeneration: UInt64 = 0
    @ObservationIgnored private var failedCache = ExpiringFailureCache(ttl: 30)
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let directory: URL

    /// The one session for every cover request. It takes no cookie, keeps none and caches nothing, so a host named by
    /// a page cannot recognise the owner on a later fetch. Tests start from this and swap the network for a stub.
    nonisolated static func sessionConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 20
        return config
    }

    /// `session` is for tests, which answer every request themselves.
    init(directory: URL? = nil, session: URLSession? = nil) {
        self.session = session ?? URLSession(configuration: Self.sessionConfiguration())
        self.directory = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zeus/artwork", isDirectory: true)
    }

    // MARK: Reading

    /// The cover only when it belongs to this very track, so a slow fetch never paints the last song's art.
    func image(for playing: NowPlaying?) -> NSImage? {
        guard let playing, currentKey == ArtworkSource.cacheKey(for: playing) else { return nil }
        return image
    }

    /// The colour the music light takes: the cover's, else the player's own hue.
    func tint(for playing: NowPlaying?, saturation: Double = 0.5, brightness: Double = 1, scale: Double = 1) -> Color {
        if let playing, currentKey == ArtworkSource.cacheKey(for: playing), let glow {
            return Color(red: glow.red * scale, green: glow.green * scale, blue: glow.blue * scale)
        }
        return Color(hue: playing?.hue ?? 0.3, saturation: saturation, brightness: brightness * scale)
    }

    // MARK: Requests

    /// Clears transient failure suppression after wake or network recovery and retries missing cover art.
    func retryAfterConnectivityChange(for playing: NowPlaying?) {
        failedCache.clearAll()
        guard let playing, image(for: playing) == nil else { return }
        currentKey = nil
        request(for: playing)
    }

    /// Call whenever the track changes (and with nil when playback ends).
    func request(for playing: NowPlaying?) {
        guard let playing else {
            taskGeneration &+= 1
            task?.cancel()
            task = nil
            currentKey = nil
            image = nil
            glow = nil
            return
        }
        let key = ArtworkSource.cacheKey(for: playing)
        if key == currentKey, image != nil || failedCache.isSuppressed(key) || task != nil { return }
        taskGeneration &+= 1
        let gen = taskGeneration
        task?.cancel()
        task = nil
        currentKey = key
        image = nil
        glow = nil
        if let hit = memory[key] {
            image = hit.image
            glow = hit.glow
            return
        }
        guard !failedCache.isSuppressed(key) else { return }
        let dir = directory
        let urlSession = session
        task = Task { [weak self] in
            let work = Task.detached(priority: .utility) {
                await Self.loadOffMain(playing, key: key, directory: dir, session: urlSession)
            }
            let loaded = await withTaskCancellationHandler {
                await work.value
            } onCancel: {
                work.cancel()
            }
            guard let self else { return }
            if self.taskGeneration == gen { self.task = nil }
            guard !Task.isCancelled, self.taskGeneration == gen, let loaded, let image = NSImage(data: loaded.data) else {
                if !Task.isCancelled && self.taskGeneration == gen { self.failedCache.recordFailure(for: key) }
                return
            }
            self.failedCache.clear(key)
            let glow = loaded.glow ?? Self.glow(of: image)
            self.remember(key, image: image, glow: glow)
            if self.currentKey == key {
                self.image = image
                self.glow = glow
            }
        }
    }

    /// Snapshots and tests: a cover without the network.
    func seed(_ image: NSImage, for playing: NowPlaying) {
        let key = ArtworkSource.cacheKey(for: playing)
        let glow = Self.glow(of: image)
        remember(key, image: image, glow: glow)
        currentKey = key
        self.image = image
        self.glow = glow
    }

    private func remember(_ key: String, image: NSImage, glow: ArtworkColor.RGB?) {
        memory[key] = (image, glow)
        order.removeAll { $0 == key }
        order.append(key)
        if order.count > 12, let old = order.first {
            order.removeFirst()
            memory[old] = nil
        }
    }

    // MARK: Loading

    private nonisolated static func file(_ key: String, in directory: URL) -> URL {
        directory.appendingPathComponent(key + ".img")
    }

    private nonisolated static func loadOffMain(
        _ playing: NowPlaying, key: String, directory: URL, session: URLSession
    ) async -> (data: Data, glow: ArtworkColor.RGB?)? {
        guard !Task.isCancelled else { return nil }
        let strategy = playing.source.artworkStrategy
        // A page's cover returns before the disk read and never reaches `save`.
        switch strategy {
        case .pageImage:
            guard let data = await pageCover(playing, session: session), !Task.isCancelled else { return nil }
            return (data, glow(ofData: data))
        case .none:
            return nil
        case .spotifyOEmbed, .catalogSearch:
            break
        }
        let target = file(key, in: directory)
        if let cached = try? Data(contentsOf: target), isValidImage(cached) {
            guard !Task.isCancelled else { return nil }
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: target.path)
            return (cached, glow(ofData: cached))
        }
        guard !Task.isCancelled else { return nil }
        let data: Data?
        switch strategy {
        case .spotifyOEmbed: data = await spotifyCover(playing, session: session)
        case .catalogSearch: data = await musicCover(playing, session: session)
        case .pageImage, .none: data = nil
        }
        if !Task.isCancelled, let data, isValidImage(data) {
            save(data, key: key, in: directory)
            return (data, glow(ofData: data))
        }
        return nil
    }

    /// The page's own cover link, only when `pageImageAllowed`. Nothing else is tried.
    private nonisolated static func pageCover(_ playing: NowPlaying, session: URLSession) async -> Data? {
        guard let url = playing.artworkURL, ArtworkSource.pageImageAllowed(url) else { return nil }
        guard let data = await fetchPageImage(url, session: session), isValidImage(data) else { return nil }
        return data
    }

    /// Largest cover Zeus takes from a page.
    private nonisolated static let pageImageLimit = 2_000_000

    /// One request, read as it arrives and dropped past the limit, with every redirect checked against the same rule.
    private nonisolated static func fetchPageImage(_ url: URL, session: URLSession) async -> Data? {
        guard let (bytes, response) = try? await session.bytes(for: URLRequest(url: url), delegate: PageRedirectGuard()),
              (response as? HTTPURLResponse)?.statusCode == 200,
              response.expectedContentLength <= Int64(pageImageLimit) else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > pageImageLimit { return nil }
            }
        } catch {
            return nil
        }
        return data
    }

    private nonisolated static func spotifyCover(_ playing: NowPlaying, session: URLSession) async -> Data? {
        if let id = ArtworkSource.spotifyTrackID(playing.trackID), let oembed = ArtworkSource.spotifyOEmbedURL(trackID: id),
           let json = await fetch(oembed, session: session), let thumb = ArtworkSource.parseOEmbed(json) {
            if let big = await fetchImage(ArtworkSource.spotifyFullSize(thumb), session: session) { return big }
            if let small = await fetchImage(thumb, session: session) { return small }
        }
        // Fallback: ask Spotify itself, only when Automation is already allowed (never prompts).
        guard Automation.allowed(NowPlaying.Player.spotify.bundleID),
              let text = script("tell application id \"com.spotify.client\" to return artwork url of current track")?.stringValue,
              let url = URL(string: text), url.scheme == "https" else { return nil }
        return await fetchImage(url, session: session)
    }

    private nonisolated static func musicCover(_ playing: NowPlaying, session: URLSession) async -> Data? {
        if let search = ArtworkSource.iTunesSearchURL(artist: playing.artist, album: playing.album, title: playing.title),
           let json = await fetch(search, session: session), let url = ArtworkSource.parseITunes(json) {
            if let data = await fetchImage(url, session: session) { return data }
        }
        // Fallback: the cover embedded in the track, when Automation is already allowed.
        guard Automation.allowed(NowPlaying.Player.music.bundleID),
              let descriptor = script("tell application id \"com.apple.Music\" to return data of artwork 1 of current track") else { return nil }
        let data = descriptor.data
        return data.isEmpty ? nil : data
    }

    private nonisolated static func script(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    private nonisolated static func fetch(_ url: URL, session: URLSession) async -> Data? {
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    private nonisolated static func fetchImage(_ url: URL, session: URLSession) async -> Data? {
        guard let data = await fetch(url, session: session), isValidImage(data) else { return nil }
        return data
    }

    // MARK: Disk

    private nonisolated static func save(_ data: Data, key: String, in directory: URL) {
        let manager = FileManager.default
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(key, in: directory), options: .atomic)
        trim(directory: directory)
    }

    private nonisolated static func trim(directory: URL) {
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let urls = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else { return }
        let entries = urls.compactMap { url -> ArtworkCachePolicy.Entry? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), let size = values.fileSize else { return nil }
            return .init(name: url.lastPathComponent, bytes: size, lastUsed: values.contentModificationDate ?? .distantPast)
        }
        for name in ArtworkCachePolicy.evictions(entries) { try? manager.removeItem(at: directory.appendingPathComponent(name)) }
    }

    // MARK: Colour

    private nonisolated static func isValidImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 0
    }

    private nonisolated static func glow(ofData data: Data) -> ArtworkColor.RGB? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 32,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return glow(of: cg)
    }

    /// Average colour from an 8 x 8 copy of the cover.
    static func glow(of image: NSImage) -> ArtworkColor.RGB? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return glow(of: cg)
    }

    private nonisolated static func glow(of cg: CGImage) -> ArtworkColor.RGB? {
        var pixels = [UInt8](repeating: 0, count: 8 * 8 * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: 8, height: 8))
            return true
        }
        guard drawn, let average = ArtworkColor.average(rgba: pixels) else { return nil }
        return ArtworkColor.glow(average)
    }
}

/// Follows a page cover's redirect only to an address `pageImageAllowed` accepts: https, a named host, nothing local.
private final class PageRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.map(ArtworkSource.pageImageAllowed) == true ? request : nil)
    }
}

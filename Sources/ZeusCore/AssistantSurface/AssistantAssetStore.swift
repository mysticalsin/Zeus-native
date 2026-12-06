import Foundation

/// Asset identity, a trusted fetch decision, a bounded cache, and a labeled placeholder.
/// A model URL is never loaded until this policy admits it. A late asset cannot replace a finished generation.
public enum AssistantAssetKind: String, Equatable, Sendable {
    case userUpload, licensedPhoto, generatedImage, programmatic
}

public struct AssistantAssetRecord: Equatable, Sendable {
    public var id: String
    public var kind: AssistantAssetKind
    public var contentHash: String
    public var width: Int
    public var height: Int
    public var mime: String
    public var source: String
    public var creator: String
    public var license: String
    public var attribution: String
    public var retrievedAt: String
    public var retention: String
    public var bytes: Int

    public init(id: String, kind: AssistantAssetKind, contentHash: String, width: Int, height: Int, mime: String,
                source: String, creator: String, license: String, attribution: String, retrievedAt: String,
                retention: String, bytes: Int) {
        self.id = id
        self.kind = kind
        self.contentHash = contentHash
        self.width = width
        self.height = height
        self.mime = mime
        self.source = source
        self.creator = creator
        self.license = license
        self.attribution = attribution
        self.retrievedAt = retrievedAt
        self.retention = retention
        self.bytes = bytes
    }
}

public enum AssistantAssetPlaceholder {
    public static let unavailable = "Image unavailable"
}

public enum AssistantGeneratedImagePolicy {
    public static func admit(consent: Bool, spendApproved: Bool) -> String? {
        if !consent { return "Generated images stay off until you allow that provider." }
        if !spendApproved { return "Generating an image needs a spending approval." }
        return nil
    }
}

public enum AssistantAssetPolicy {
    public static let maxBytes = 8_000_000
    public static let timeoutSeconds = 15.0
    public static let maxRedirects = 3
    public static let allowedMIME: Set<String> = [
        "image/png", "image/jpeg", "image/gif", "image/webp", "image/svg+xml",
    ]

    public enum Refusal: Equatable, Sendable {
        case refused(String)
        case admitted
    }

    public static func admit(url: URL, redirects: [URL], mime: String, decodedBytes: Int, elapsed: Double,
                              allowedHosts: Set<String>, svg: String? = nil) -> Refusal {
        if decodedBytes < 0 || decodedBytes > maxBytes { return .refused("The asset is larger than the limit.") }
        if !elapsed.isFinite || elapsed < 0 || elapsed > timeoutSeconds {
            return .refused("The asset fetch timed out.")
        }
        if redirects.count > maxRedirects { return .refused("The asset redirected too many times.") }
        let hops = [url] + redirects
        for hop in hops {
            if let reason = admitHost(hop, allowedHosts: allowedHosts) { return .refused(reason) }
        }
        let type = mime.lowercased().split(separator: ";").first.map(String.init) ?? ""
        guard allowedMIME.contains(type) else { return .refused("That file type is not an approved image.") }
        if type == "image/svg+xml" {
            guard let svg else { return .refused("An SVG must be checked before it is shown.") }
            if let reason = unsafeSVG(svg) { return .refused(reason) }
        }
        return .admitted
    }

    public static func admitHost(_ url: URL, allowedHosts: Set<String>) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" else {
            return "Assets load only over HTTPS."
        }
        if url.user != nil || url.password != nil { return "An asset URL cannot carry a username or password." }
        guard let host = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) else {
            return "The asset URL has no host."
        }
        if isPrivate(host) { return "That host is on a private network." }
        let allowed = Set(allowedHosts.map { $0.lowercased() })
        if !allowed.contains(host) { return "That host is not approved for assets." }
        return nil
    }

    public static func isPrivate(_ host: String) -> Bool {
        let value = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if value == "localhost" || value.hasSuffix(".local") || value.hasSuffix(".localhost") { return true }
        if value == "::1" || value.hasPrefix("fe80:") { return true }
        // fc00::/7 is an address. A name such as "fdroid.org" is not one.
        if value.contains(":"), value.hasPrefix("fc") || value.hasPrefix("fd") { return true }
        if let mapped = value.split(separator: ":").last.map(String.init), value.contains("ffff:"), isPrivate(mapped) {
            return true
        }
        return isPrivateIPv4(value)
    }

    /// Four decimal octets. A leading zero is blocked too: `0177.0.0.1` is not a public host.
    private static func isPrivateIPv4(_ value: String) -> Bool {
        let raw = value.split(separator: ".")
        guard raw.count == 4 else { return false }
        if raw.contains(where: { $0.count > 1 && $0.hasPrefix("0") }) { return true }
        let parts = raw.compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        if parts[0] == 0 || parts[0] == 10 || parts[0] == 127 { return true }
        if parts[0] == 169 && parts[1] == 254 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        if parts[0] == 192 && parts[1] == 168 { return true }
        if parts[0] == 100 && (64...127).contains(parts[1]) { return true }
        return false
    }

    public static func unsafeSVG(_ svg: String) -> String? {
        let folded = svg.lowercased()
        let needles = ["<script", "javascript:", "onload", "onerror", "<foreignobject", "<!entity",
                       "xlink:href=\"http", "xlink:href='http", "href=\"http", "href='http", "url(http"]
        if needles.contains(where: { folded.contains($0) }) {
            return "That SVG contains a script or an external reference."
        }
        return nil
    }

    public static func acceptsHash(_ hash: String) -> Bool {
        hash.count == 64 && hash.allSatisfy { ("0"..."9").contains(String($0)) || ("a"..."f").contains(String($0)) }
    }
}

public struct AssistantAssetCache: Equatable, Sendable {
    public var limitCount: Int
    public var limitBytes: Int
    public private(set) var records: [AssistantAssetRecord]
    public private(set) var activeGeneration: UInt64

    public init(limitCount: Int = 32, limitBytes: Int = AssistantAssetPolicy.maxBytes, records: [AssistantAssetRecord] = [],
                activeGeneration: UInt64 = 0) {
        self.limitCount = max(1, limitCount)
        self.limitBytes = max(1, limitBytes)
        self.records = records
        self.activeGeneration = activeGeneration
    }

    public mutating func beginGeneration(_ generation: UInt64) {
        guard generation >= activeGeneration else { return }
        activeGeneration = generation
    }

    public func placeholder(for id: String) -> String {
        records.contains { $0.id == id } ? "" : AssistantAssetPlaceholder.unavailable
    }

    /// Stores a record. A replacement for an older generation is refused and the cache stays as it was.
    public mutating func store(_ record: AssistantAssetRecord, generation: UInt64) -> String? {
        guard generation == activeGeneration, generation > 0 else {
            return "That asset belongs to a generation that is no longer active."
        }
        guard valid(record) else { return "The asset record is missing its id, hash, size, or license." }
        records.removeAll { $0.id == record.id }
        records.append(record)
        evict()
        return nil
    }

    public mutating func delete(id: String) {
        records.removeAll { $0.id == id }
    }

    public mutating func deleteAll() { records = [] }

    private mutating func evict() {
        while records.count > limitCount || records.reduce(0, { $0 + max(0, $1.bytes) }) > limitBytes {
            guard !records.isEmpty else { return }
            records.removeFirst()
        }
    }

    private func valid(_ record: AssistantAssetRecord) -> Bool {
        !record.id.isEmpty && record.id.count <= 64
            && AssistantAssetPolicy.acceptsHash(record.contentHash)
            && record.width > 0 && record.width <= 8192
            && record.height > 0 && record.height <= 8192
            && record.bytes >= 0 && record.bytes <= AssistantAssetPolicy.maxBytes
            && !record.mime.isEmpty
            && (record.kind == .programmatic || !record.attribution.isEmpty || record.kind == .userUpload)
            && (record.kind != .licensedPhoto || !record.license.isEmpty)
    }
}

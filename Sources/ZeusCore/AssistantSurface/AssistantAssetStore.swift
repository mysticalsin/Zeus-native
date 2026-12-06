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
    /// Host checks read the URL text. They do not resolve DNS and they do not fetch.
    public static let resolvesNames = false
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
        if value.contains(":") { return isPrivateIPv6(value) }
        if value.contains(".") { return isPrivateDotted(value) }
        return isPrivateSingle(value)
    }

    /// One numeric token: a decimal dword or a `0x` dword. A name is not one.
    private static func isPrivateSingle(_ value: String) -> Bool {
        if value.hasPrefix("0x") {
            let hex = value.dropFirst(2)
            guard !hex.isEmpty, let number = UInt32(hex, radix: 16) else { return true }
            return isPrivateOctets(octets(number))
        }
        guard !value.isEmpty, value.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        guard let wide = UInt64(value), wide <= UInt64(UInt32.max) else { return true }
        return isPrivateOctets(octets(UInt32(wide)))
    }

    /// Dotted forms, including the short inet_aton shapes `a.b` and `a.b.c`, hex octets, and a leading zero.
    private static func isPrivateDotted(_ value: String) -> Bool {
        switch classifyDotted(value) {
        case .hostname: return false
        case .address(let parts): return isPrivateOctets(parts)
        }
    }

    private enum Dotted: Equatable {
        case hostname
        case address([Int])
    }

    private static func classifyDotted(_ value: String) -> Dotted {
        let raw = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...4).contains(raw.count) else { return .hostname }
        var numbers: [UInt32] = []
        for part in raw {
            if part.isEmpty { return .address([0, 0, 0, 0]) }
            let text = String(part)
            if text.count > 1, text.hasPrefix("0"), !text.hasPrefix("0x") { return .address([10, 0, 0, 0]) }
            if text.hasPrefix("0x") {
                let hex = text.dropFirst(2)
                guard !hex.isEmpty, let parsed = UInt32(hex, radix: 16) else { return .address([10, 0, 0, 0]) }
                numbers.append(parsed)
                continue
            }
            guard text.allSatisfy({ $0.isASCII && $0.isNumber }), let parsed = UInt32(text, radix: 10) else {
                return .hostname
            }
            numbers.append(parsed)
        }
        let octets: [Int]
        switch numbers.count {
        case 4:
            guard numbers.allSatisfy({ $0 <= 255 }) else { return .address([10, 0, 0, 0]) }
            octets = numbers.map { Int($0) }
        case 3:
            guard numbers[0] <= 255, numbers[1] <= 255, numbers[2] <= 0xFFFF else { return .address([10, 0, 0, 0]) }
            octets = [Int(numbers[0]), Int(numbers[1]), Int(numbers[2] >> 8), Int(numbers[2] & 0xFF)]
        case 2:
            guard numbers[0] <= 255, numbers[1] <= 0xFFFFFF else { return .address([10, 0, 0, 0]) }
            let low = numbers[1]
            octets = [Int(numbers[0]), Int((low >> 16) & 0xFF), Int((low >> 8) & 0xFF), Int(low & 0xFF)]
        default:
            return .hostname
        }
        return .address(octets)
    }

    private static func octets(_ value: UInt32) -> [Int] {
        [Int((value >> 24) & 0xFF), Int((value >> 16) & 0xFF), Int((value >> 8) & 0xFF), Int(value & 0xFF)]
    }

    private static func isPrivateOctets(_ parts: [Int]) -> Bool {
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return true }
        if parts[0] == 0 || parts[0] == 10 || parts[0] == 127 { return true }
        if parts[0] == 169 && parts[1] == 254 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        if parts[0] == 192 && parts[1] == 168 { return true }
        if parts[0] == 100 && (64...127).contains(parts[1]) { return true }
        if parts[0] >= 224 { return true }
        return false
    }

    /// An address that contains a colon. A name such as `fdroid.org` never reaches here.
    /// A colon host that does not parse is refused. Embedded IPv4 and the hex form `::ffff:7f00:1` are both read.
    private static func isPrivateIPv6(_ value: String) -> Bool {
        var text = String(value.split(separator: "%", maxSplits: 1).first ?? Substring(value))
        var embedded: [Int]?
        if text.contains(".") {
            let beforeDot = text[..<(text.firstIndex(of: ".") ?? text.endIndex)]
            guard let colon = beforeDot.lastIndex(of: ":") else { return true }
            let tail = String(text[text.index(after: colon)...])
            switch classifyDotted(tail) {
            case .hostname: return true
            case .address(let parts):
                embedded = parts
                if isPrivateOctets(parts) { return true }
            }
            let head = String(text[..<colon])
            if head == ":" || head.isEmpty {
                text = "::"
            } else if head.hasSuffix(":") {
                text = head + ":"
            } else {
                text = head
            }
        }
        let width = embedded == nil ? 8 : 6
        guard var words = expandIPv6(text, width: width) else { return true }
        if let embedded {
            words.append((embedded[0] << 8) | embedded[1])
            words.append((embedded[2] << 8) | embedded[3])
        }
        guard words.count == 8 else { return true }
        return ipv6WordsPrivate(words)
    }

    private static func expandIPv6(_ text: String, width: Int) -> [Int]? {
        guard width >= 0 else { return nil }
        if text == "::" || (text.isEmpty && width == 0) { return Array(repeating: 0, count: width) }
        if text.isEmpty { return nil }
        let parts = text.components(separatedBy: "::")
        if parts.count > 2 { return nil }
        func side(_ value: String) -> [Int]? {
            if value.isEmpty { return [] }
            var words: [Int] = []
            for piece in value.split(separator: ":", omittingEmptySubsequences: false) {
                if piece.isEmpty || piece.count > 4 { return nil }
                guard let number = Int(piece, radix: 16), (0...0xFFFF).contains(number) else { return nil }
                words.append(number)
            }
            return words
        }
        if parts.count == 1 {
            guard let left = side(parts[0]), left.count == width else { return nil }
            return left
        }
        guard let left = side(parts[0]), let right = side(parts[1]) else { return nil }
        let missing = width - left.count - right.count
        guard missing >= 1 || (missing == 0 && text.contains("::")) else { return nil }
        if missing < 0 { return nil }
        return left + Array(repeating: 0, count: missing) + right
    }

    private static func ipv6WordsPrivate(_ words: [Int]) -> Bool {
        if words.allSatisfy({ $0 == 0 }) { return true }
        if words.dropLast().allSatisfy({ $0 == 0 }) && words[7] == 1 { return true }
        if words[0] & 0xFFC0 == 0xFE80 { return true }
        if words[0] & 0xFE00 == 0xFC00 { return true }
        if words[0] & 0xFF00 == 0xFF00 { return true }
        if words[0] & 0xFFC0 == 0xFEC0 { return true }
        if words[0] == 0x2001 && words[1] == 0x0DB8 { return true }
        if words.prefix(5).allSatisfy({ $0 == 0 }) && words[5] == 0xFFFF {
            return isPrivateOctets([words[6] >> 8, words[6] & 0xFF, words[7] >> 8, words[7] & 0xFF])
        }
        if words.prefix(6).allSatisfy({ $0 == 0 }) && (words[6] != 0 || words[7] != 0) {
            return isPrivateOctets([words[6] >> 8, words[6] & 0xFF, words[7] >> 8, words[7] & 0xFF])
        }
        return false
    }

    public static func unsafeSVG(_ svg: String) -> String? {
        let decoded = decodeXMLReferences(svg).lowercased()
        var folded = ""
        for scalar in stripXMLComments(decoded).unicodeScalars where !CharacterSet.whitespacesAndNewlines.contains(scalar) {
            folded.unicodeScalars.append(scalar)
        }
        let markers = ["<script", "<foreignobject", "<iframe", "<embed", "<handler", "<!entity", "javascript:"]
        if markers.contains(where: { folded.contains($0) }) {
            return "That SVG contains a script or an external reference."
        }
        let handlers = [
            "onload", "onerror", "onclick", "ondblclick", "onmouseover", "onmouseout", "onmousedown", "onmouseup",
            "onmousemove", "onfocus", "onblur", "onfocusin", "onfocusout", "onbegin", "onend", "onrepeat",
            "onactivate", "onunload", "onabort", "ontoggle", "onanimationstart", "onanimationend", "onpointerdown",
            "onpointerup", "onkeydown", "onkeyup", "onkeypress", "onchange", "oninput", "onsubmit", "onresize",
            "onscroll", "ondrag", "ondrop", "oncopy", "onpaste", "oncut", "onwheel", "oncontextmenu",
        ]
        if handlers.contains(where: { folded.contains($0 + "=") || folded.contains("attributename=\"\($0)") || folded.contains("attributename='\($0)") }) {
            return "That SVG contains a script or an external reference."
        }
        if externalSVGReference(folded) {
            return "That SVG contains a script or an external reference."
        }
        return nil
    }

    /// Numeric character references and the five XML names, applied a few times so a reference can spell another.
    private static func decodeXMLReferences(_ text: String) -> String {
        var current = text
        for _ in 0..<4 {
            let next = decodeXMLReferencesOnce(current)
            if next == current { return current }
            current = next
        }
        return current
    }

    private static func decodeXMLReferencesOnce(_ text: String) -> String {
        var out = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "&", let (scalar, next) = xmlReference(text, at: index) {
                out.unicodeScalars.append(scalar)
                index = next
                continue
            }
            out.append(text[index])
            index = text.index(after: index)
        }
        return out
    }

    private static func xmlReference(_ text: String, at start: String.Index) -> (Unicode.Scalar, String.Index)? {
        let afterAmp = text.index(after: start)
        guard afterAmp < text.endIndex else { return nil }
        let names: [String: Unicode.Scalar] = [
            "amp": Unicode.Scalar(UInt8(38)), "lt": Unicode.Scalar(UInt8(60)), "gt": Unicode.Scalar(UInt8(62)),
            "quot": Unicode.Scalar(UInt8(34)), "apos": Unicode.Scalar(UInt8(39)),
        ]
        if text[afterAmp] == "#" {
            let numberStart = text.index(after: afterAmp)
            guard numberStart < text.endIndex else { return nil }
            let hex = text[numberStart] == "x" || text[numberStart] == "X"
            var cursor = hex ? text.index(after: numberStart) : numberStart
            guard cursor < text.endIndex else { return nil }
            let digitsStart = cursor
            while cursor < text.endIndex, isReferenceDigit(text[cursor], hex: hex) {
                cursor = text.index(after: cursor)
            }
            guard cursor > digitsStart else { return nil }
            let digits = String(text[digitsStart..<cursor])
            guard let code = UInt32(digits, radix: hex ? 16 : 10), let scalar = Unicode.Scalar(code), code != 0 else { return nil }
            if cursor < text.endIndex, text[cursor] == ";" { cursor = text.index(after: cursor) }
            return (scalar, cursor)
        }
        var cursor = afterAmp
        while cursor < text.endIndex, text[cursor].isLetter { cursor = text.index(after: cursor) }
        let name = String(text[afterAmp..<cursor])
        guard let scalar = names[name] else { return nil }
        if cursor < text.endIndex, text[cursor] == ";" { cursor = text.index(after: cursor) }
        return (scalar, cursor)
    }

    private static func isReferenceDigit(_ character: Character, hex: Bool) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        if ("0"..."9").contains(Character(scalar)) { return true }
        guard hex else { return false }
        return ("a"..."f").contains(Character(scalar)) || ("A"..."F").contains(Character(scalar))
    }

    private static func stripXMLComments(_ text: String) -> String {
        var out = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index...].hasPrefix("<!--") {
                let searchFrom = text.index(index, offsetBy: 4, limitedBy: text.endIndex) ?? text.endIndex
                if let end = text.range(of: "-->", range: searchFrom..<text.endIndex) {
                    index = end.upperBound
                    continue
                }
            }
            out.append(text[index])
            index = text.index(after: index)
        }
        return out
    }

    /// `href`, `xlink:href`, `src`, and `url(` may point at a fragment in the same file. Anything else is external.
    private static func externalSVGReference(_ folded: String) -> Bool {
        let keys = ["xlink:href=", "href=", "src="]
        for key in keys {
            var rest = Substring(folded)
            while let range = rest.range(of: key) {
                let value = svgAttributeValue(rest[range.upperBound...])
                if !svgValueIsLocal(value) { return true }
                rest = rest[range.upperBound...]
            }
        }
        var rest = Substring(folded)
        while let range = rest.range(of: "url(") {
            let after = rest[range.upperBound...]
            let raw = after.prefix { $0 != ")" }
            let value = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if !svgValueIsLocal(value) { return true }
            rest = after
        }
        return false
    }

    private static func svgAttributeValue(_ text: Substring) -> String {
        guard let first = text.first else { return "" }
        if first == "\"" || first == "'" {
            let body = text.dropFirst()
            let raw = body.prefix { $0 != first }
            return String(raw)
        }
        return String(text.prefix { !$0.isWhitespace && $0 != ">" && $0 != "/" })
    }

    private static func svgValueIsLocal(_ value: String) -> Bool {
        value.isEmpty || value.hasPrefix("#")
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

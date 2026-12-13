import Foundation

/// Pure policies and value models for Wave 4 capture selector, screenshot editor,
/// scrolling stitcher, QR classifier, color history, and opt-in user-configured expiring links.
public enum CaptureSelectorMode: String, CaseIterable, Equatable, Codable, Sendable, Identifiable {
    case screenshotArea
    case screenshotWindow
    case screenshotScreen
    case screenshotScrolling
    case recordArea
    case ocr
    case qr
    case colorPicker

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .screenshotArea: "Area"
        case .screenshotWindow: "Window"
        case .screenshotScreen: "Screen"
        case .screenshotScrolling: "Scrolling"
        case .recordArea: "Record Area"
        case .ocr: "Text OCR"
        case .qr: "QR Scan"
        case .colorPicker: "Color"
        }
    }

    public var symbol: String {
        switch self {
        case .screenshotArea: "viewfinder"
        case .screenshotWindow: "macwindow"
        case .screenshotScreen: "rectangle.dashed"
        case .screenshotScrolling: "arrow.up.and.down.text.horizontal"
        case .recordArea: "record.circle"
        case .ocr: "text.viewfinder"
        case .qr: "qrcode.viewfinder"
        case .colorPicker: "eyedropper"
        }
    }

    public var requiresScreenRecording: Bool {
        self != .colorPicker
    }
}

public enum ScreenshotTool: String, CaseIterable, Equatable, Codable, Sendable, Identifiable {
    case arrow
    case rect
    case ellipse
    case highlight
    case freehand
    case text
    case stepBadge
    case blurRedact
    case pixelateRedact
    case crop

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .arrow: "Arrow"
        case .rect: "Box"
        case .ellipse: "Oval"
        case .highlight: "Highlight"
        case .freehand: "Pen"
        case .text: "Text"
        case .stepBadge: "Step"
        case .blurRedact: "Blur"
        case .pixelateRedact: "Pixelate"
        case .crop: "Crop"
        }
    }

    public var symbol: String {
        switch self {
        case .arrow: "arrow.up.right"
        case .rect: "rectangle"
        case .ellipse: "oval"
        case .highlight: "highlighter"
        case .freehand: "scribble"
        case .text: "textformat"
        case .stepBadge: "1.circle.fill"
        case .blurRedact: "drop.halffull"
        case .pixelateRedact: "checkerboard.rectangle"
        case .crop: "crop"
        }
    }
}

public struct NormalizedPoint: Equatable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = min(max(x.isFinite ? x : 0, 0), 1)
        self.y = min(max(y.isFinite ? y : 0, 0), 1)
    }
}

public struct NormalizedRect: Equatable, Codable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        let sx = min(max(x.isFinite ? x : 0, 0), 1)
        let sy = min(max(y.isFinite ? y : 0, 0), 1)
        let sw = min(max(width.isFinite ? width : 0, 0), 1 - sx)
        let sh = min(max(height.isFinite ? height : 0, 0), 1 - sy)
        self.x = sx
        self.y = sy
        self.width = sw
        self.height = sh
    }

    public struct PixelBounds: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    public var isEmpty: Bool { width < 0.002 || height < 0.002 }

    public func pixelBounds(imageWidth: Double, imageHeight: Double) -> PixelBounds {
        PixelBounds(
            x: x * imageWidth,
            y: y * imageHeight,
            width: width * imageWidth,
            height: height * imageHeight
        )
    }
}

public struct ScreenshotAnnotation: Equatable, Codable, Sendable, Identifiable {
    public enum Kind: String, Equatable, Codable, Sendable {
        case arrow
        case rect
        case ellipse
        case highlight
        case freehand
        case text
        case stepBadge
        case blurRedact
        case pixelateRedact
    }

    public var id: UUID
    public var kind: Kind
    public var start: NormalizedPoint
    public var end: NormalizedPoint
    public var points: [NormalizedPoint]
    public var colorHex: String
    public var strokeWidth: Double
    public var text: String
    public var stepNumber: Int

    public init(
        id: UUID = UUID(),
        kind: Kind,
        start: NormalizedPoint,
        end: NormalizedPoint,
        points: [NormalizedPoint] = [],
        colorHex: String = "#F59E0B",
        strokeWidth: Double = 3.0,
        text: String = "",
        stepNumber: Int = 1
    ) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end
        self.points = points
        self.colorHex = colorHex
        self.strokeWidth = min(max(strokeWidth.isFinite ? strokeWidth : 3.0, 1.0), 24.0)
        self.text = text
        self.stepNumber = max(1, stepNumber)
    }

    public var boundingRect: NormalizedRect {
        let minX = min(start.x, end.x)
        let minY = min(start.y, end.y)
        return NormalizedRect(
            x: minX,
            y: minY,
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }
}

public enum ScreenshotBackgroundStyle: String, CaseIterable, Equatable, Codable, Sendable, Identifiable {
    case none = "None"
    case slate = "Slate"
    case midnight = "Midnight"
    case aurora = "Aurora"
    case ember = "Ember"

    public var id: String { rawValue }
}

public struct ScreenshotWatermark: Equatable, Codable, Sendable {
    public enum Position: String, CaseIterable, Equatable, Codable, Sendable {
        case bottomRight = "Bottom Right"
        case bottomLeft = "Bottom Left"
        case topRight = "Top Right"
        case center = "Center"
    }

    public var text: String
    public var opacity: Double
    public var position: Position

    public init(text: String = "", opacity: Double = 0.55, position: Position = .bottomRight) {
        self.text = text
        self.opacity = min(max(opacity.isFinite ? opacity : 0.55, 0.1), 1.0)
        self.position = position
    }

    public var isActive: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ScreenshotEditorState: Equatable, Sendable {
    public var annotations: [ScreenshotAnnotation] = []
    public var cropRect: NormalizedRect?
    public var backgroundStyle: ScreenshotBackgroundStyle = .none
    public var padding: Double = 0
    public var cornerRadius: Double = 0
    public var watermark = ScreenshotWatermark()

    private var undoStack: [[ScreenshotAnnotation]] = []
    private var redoStack: [[ScreenshotAnnotation]] = []

    public init() {}

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public var nextStepNumber: Int {
        (annotations.filter { $0.kind == .stepBadge }.map(\.stepNumber).max() ?? 0) + 1
    }

    public mutating func add(_ annotation: ScreenshotAnnotation) {
        undoStack.append(annotations)
        if undoStack.count > 64 { undoStack.removeFirst() }
        redoStack.removeAll()
        annotations.append(annotation)
    }

    public mutating func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = prev
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
    }

    public mutating func clearAnnotations() {
        guard !annotations.isEmpty else { return }
        undoStack.append(annotations)
        redoStack.removeAll()
        annotations.removeAll()
    }

    public mutating func setCrop(_ rect: NormalizedRect?) {
        if let rect, !rect.isEmpty {
            cropRect = rect
        } else {
            cropRect = nil
        }
    }

    public static func exportFilename(date: Date = Date(), fileExtension: String = "png") -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HH.mm.ss"
        let ext = fileExtension.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return "Zeus-Screenshot-\(formatter.string(from: date)).\(ext.isEmpty ? "png" : ext)"
    }
}

/// Pure vertical overlap matcher for scrolling screenshot stitching.
public enum ScrollingStitchPolicy {
    /// Finds the best vertical overlap in rows `[minOverlap...maxOverlap]` where the bottom `k`
    /// rows of `topRows` match the top `k` rows of `bottomRows` within `maxMeanAbsDiff`.
    public static func bestOverlapRows(
        topRows: [[UInt8]],
        bottomRows: [[UInt8]],
        minOverlap: Int = 8,
        maxOverlap: Int? = nil,
        maxMeanAbsDiff: Double = 14.0
    ) -> Int {
        guard !topRows.isEmpty, !bottomRows.isEmpty else { return 0 }
        let limit = min(maxOverlap ?? min(topRows.count, bottomRows.count) / 2, min(topRows.count, bottomRows.count))
        guard limit >= minOverlap else { return 0 }

        var bestOverlap = 0
        var bestScore = Double.greatestFiniteMagnitude
        for k in stride(from: limit, through: minOverlap, by: -1) {
            var totalDiff: Int = 0
            var sampleCount: Int = 0
            let topStart = topRows.count - k
            for r in 0..<k {
                let a = topRows[topStart + r]
                let b = bottomRows[r]
                let cols = min(a.count, b.count)
                guard cols > 0 else { continue }
                for c in 0..<cols {
                    totalDiff += abs(Int(a[c]) - Int(b[c]))
                }
                sampleCount += cols
            }
            guard sampleCount > 0 else { continue }
            let meanDiff = Double(totalDiff) / Double(sampleCount)
            if meanDiff <= maxMeanAbsDiff, meanDiff < bestScore {
                bestScore = meanDiff
                bestOverlap = k
                if meanDiff < 1.5 { break }
            }
        }
        return bestOverlap
    }

    public static func stitchedHeight(heights: [Int], overlaps: [Int]) -> Int {
        guard let first = heights.first else { return 0 }
        var total = max(0, first)
        for index in 1..<heights.count {
            let h = max(0, heights[index])
            let ov = index - 1 < overlaps.count ? min(max(0, overlaps[index - 1]), h) : 0
            total += max(0, h - ov)
        }
        return total
    }
}

/// Safe QR payload classification. Never auto-opens URLs or unsafe schemes.
public enum QRScanPolicy {
    public enum Payload: Equatable, Sendable {
        case webURL(URL)
        case wifi(ssid: String, security: String)
        case plainText(String)
    }

    public static func classify(_ raw: String) -> Payload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("WIFI:") {
            let fields = trimmed.dropFirst(5).split(separator: ";")
            var ssid = ""
            var security = "WPA"
            for field in fields {
                if field.hasPrefix("S:") { ssid = String(field.dropFirst(2)) }
                else if field.hasPrefix("T:") { security = String(field.dropFirst(2)) }
            }
            if !ssid.isEmpty {
                return .wifi(ssid: ssid, security: security)
            }
        }
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           (scheme == "https" || scheme == "http"),
           let host = url.host, !host.isEmpty {
            return .webURL(url)
        }
        return .plainText(trimmed)
    }
}

/// Saved color history and extra developer formats (SwiftUI, CSS) around `ColorWords.Reading`.
public enum ColorHistoryPolicy {
    public static let maxEntries = 16

    public static func record(_ reading: ColorWords.Reading, into history: inout [ColorWords.Reading]) {
        history.removeAll { $0.hex == reading.hex }
        history.insert(reading, at: 0)
        if history.count > maxEntries {
            history.removeLast(history.count - maxEntries)
        }
    }

    public static func cssRGBA(for channels: ColorWords.Channels) -> String {
        let r = min(max(channels.red, 0), 255)
        let g = min(max(channels.green, 0), 255)
        let b = min(max(channels.blue, 0), 255)
        return "rgba(\(r), \(g), \(b), 1)"
    }
}

/// Safe numeric clamps for capture editor geometry.
public enum CaptureEditorPolicy {
    public static func clampedCornerRadius(_ value: Double, width: Double, height: Double) -> Double {
        guard value.isFinite, width.isFinite, height.isFinite, width > 0, height > 0 else { return 0 }
        let limit = min(width, height) * 0.5
        return min(max(value, 0), limit)
    }
}

/// Opt-in user-configured S3/R2/custom HTTPS expiring-link uploader policy.
///
/// Launches off (`capture.expiringLink.enabled` = false). Zero built-in third-party cloud uploads.
/// URL settings are blocked from settings import (`SettingsStore.neverImportedOptionIDs`).
public enum ExpiringLinkPolicy {
    public static let enabledSettingID = "capture.expiringLink.enabled"
    public static let endpointURLSettingID = "capture.expiringLink.endpointURL"
    public static let methodSettingID = "capture.expiringLink.method"
    public static let publicBaseURLSettingID = "capture.expiringLink.publicBaseURL"

    public static let methodChoices = ["PUT (Presigned S3/R2)", "POST (Custom Endpoint)"]

    public struct UploadTarget: Equatable, Sendable {
        public var uploadURL: URL
        public var httpMethod: String
        public var publicBaseURL: URL?

        public init(uploadURL: URL, httpMethod: String, publicBaseURL: URL?) {
            self.uploadURL = uploadURL
            self.httpMethod = httpMethod
            self.publicBaseURL = publicBaseURL
        }
    }

    public enum ValidationResult: Equatable, Sendable {
        case disabled
        case invalid(String)
        case ready(UploadTarget)
    }

    public static func validate(
        enabled: Bool,
        endpointURL rawEndpoint: String,
        methodChoice: String,
        publicBaseURL rawPublicBase: String = ""
    ) -> ValidationResult {
        guard enabled else { return .disabled }
        let trimmed = rawEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .invalid("Enter your own HTTPS presigned S3/R2 or custom upload URL in Settings.")
        }
        guard !trimmed.contains(where: \.isWhitespace),
              let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil,
              let rawHost = url.host?.lowercased(),
              !rawHost.isEmpty else {
            return .invalid("Upload endpoint must be a valid https:// URL.")
        }
        if isDisallowedMetadataHost(rawHost) {
            return .invalid("Metadata and link-local hosts are not allowed.")
        }
        var publicURL: URL?
        let trimmedPublic = rawPublicBase.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPublic.isEmpty {
            guard !trimmedPublic.contains(where: \.isWhitespace),
                  let parsed = URL(string: trimmedPublic),
                  parsed.scheme?.lowercased() == "https",
                  parsed.user == nil, parsed.password == nil,
                  let pubHost = parsed.host?.lowercased(), !pubHost.isEmpty,
                  !isDisallowedMetadataHost(pubHost) else {
                return .invalid("Public base URL must be a valid https:// URL.")
            }
            publicURL = parsed
        }
        let method = methodChoice.hasPrefix("POST") ? "POST" : "PUT"
        return .ready(UploadTarget(uploadURL: url, httpMethod: method, publicBaseURL: publicURL))
    }

    /// Resolves the shareable URL after upload: prefers an HTTPS `url` in JSON response body,
    /// then `publicBaseURL + filename`, then strips query credentials from a presigned PUT URL.
    public static func resolveShareableURL(
        responseBody: Data,
        filename: String,
        target: UploadTarget
    ) -> String? {
        if let json = try? JSONSerialization.jsonObject(with: responseBody) as? [String: Any] {
            for key in ["url", "link", "download_url", "location"] {
                if let candidate = json[key] as? String {
                    let clean = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.contains(where: \.isWhitespace),
                       let parsed = URL(string: clean),
                       parsed.scheme?.lowercased() == "https",
                       parsed.user == nil, parsed.password == nil,
                       let host = parsed.host?.lowercased(), !host.isEmpty,
                       !isDisallowedMetadataHost(host) {
                        return parsed.absoluteString
                    }
                }
            }
        }
        if let base = target.publicBaseURL {
            return base.appendingPathComponent(filename).absoluteString
        }
        if target.httpMethod == "PUT" {
            var comps = URLComponents(url: target.uploadURL, resolvingAgainstBaseURL: false)
            comps?.query = nil
            comps?.fragment = nil
            return comps?.url?.absoluteString
        }
        return nil
    }

    /// Blocks loopback, RFC1918 private, CGNAT, link-local, cloud metadata, IPv6 ULA/link-local/mapped,
    /// legacy non-canonical IPv4 encodings (decimal/octal/hex/short), and internal local hostnames.
    public static func isDisallowedMetadataHost(_ rawHost: String) -> Bool {
        var host = rawHost
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if host.hasPrefix("["), host.hasSuffix("]"), host.count >= 2 {
            host = String(host.dropFirst().dropLast())
        }
        if let zoneIndex = host.firstIndex(of: "%") {
            host = String(host[..<zoneIndex])
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        guard !host.isEmpty else { return true }
        if host.contains(where: { $0.isWhitespace || $0 == "/" || $0 == "@" || $0 == "\\" }) {
            return true
        }
        if host == "localhost"
            || host == "metadata"
            || host == "metadata.google.internal"
            || host == "metadata.goog"
            || host == "instance-data"
            || host == "100.100.100.200"
            || host.hasSuffix(".localhost")
            || host.hasSuffix(".local")
            || host.hasSuffix(".localdomain")
            || host.hasSuffix(".internal")
            || host.hasSuffix(".home.arpa")
            || host.hasSuffix(".lan") {
            return true
        }
        if let ipv4 = parseIPv4Address(host) {
            return isDisallowedIPv4(ipv4)
        }
        if host.contains(":") {
            guard let ipv6 = parseIPv6Address(host) else {
                // Reject malformed colon-containing hosts fail-closed.
                return true
            }
            return isDisallowedIPv6(ipv6)
        }
        return false
    }

    private static func isDisallowedIPv4(_ addr: UInt32) -> Bool {
        let a = (addr >> 24) & 0xFF
        let b = (addr >> 16) & 0xFF
        let c = (addr >> 8) & 0xFF
        let d = addr & 0xFF
        if a == 0 { return true }                          // 0.0.0.0/8 ("this" network)
        if a == 10 { return true }                         // 10.0.0.0/8 (RFC 1918)
        if a == 100 && (b >= 64 && b <= 127) { return true } // 100.64.0.0/10 (CGNAT / Alibaba IMDS)
        if a == 127 { return true }                        // 127.0.0.0/8 (loopback)
        if a == 169 && b == 254 { return true }            // 169.254.0.0/16 (link-local / AWS/GCP/Azure IMDS)
        if a == 172 && (b >= 16 && b <= 31) { return true } // 172.16.0.0/12 (RFC 1918)
        if a == 192 && b == 0 && c == 0 { return true }    // 192.0.0.0/24 (IETF protocol assignments)
        if a == 192 && b == 0 && c == 2 { return true }    // 192.0.2.0/24 (TEST-NET-1)
        if a == 192 && b == 168 { return true }            // 192.168.0.0/16 (RFC 1918)
        if a == 198 && (b == 18 || b == 19) { return true } // 198.18.0.0/15 (benchmark)
        if a == 198 && b == 51 && c == 100 { return true } // 198.51.100.0/24 (TEST-NET-2)
        if a == 203 && b == 0 && c == 113 { return true }  // 203.0.113.0/24 (TEST-NET-3)
        if a >= 224 { return true }                        // 224.0.0.0/4 multicast & 240.0.0.0/4 reserved/broadcast
        if a == 100 && b == 100 && c == 100 && d == 200 { return true } // Alibaba Cloud IMDS
        return false
    }

    /// Parses standard dotted-quad and legacy inet_aton IPv4 forms (1/2/3/4 parts, decimal/octal/hex).
    private static func parseIPv4Address(_ host: String) -> UInt32? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        var nums: [UInt64] = []
        nums.reserveCapacity(parts.count)
        for part in parts {
            guard let parsed = parseIPv4Component(String(part)) else { return nil }
            nums.append(parsed)
        }
        switch nums.count {
        case 1:
            guard nums[0] <= 0xFFFF_FFFF else { return nil }
            return UInt32(nums[0])
        case 2:
            guard nums[0] <= 0xFF, nums[1] <= 0x00FF_FFFF else { return nil }
            return UInt32((nums[0] << 24) | nums[1])
        case 3:
            guard nums[0] <= 0xFF, nums[1] <= 0xFF, nums[2] <= 0xFFFF else { return nil }
            return UInt32((nums[0] << 24) | (nums[1] << 16) | nums[2])
        case 4:
            guard nums[0] <= 0xFF, nums[1] <= 0xFF, nums[2] <= 0xFF, nums[3] <= 0xFF else { return nil }
            return UInt32((nums[0] << 24) | (nums[1] << 16) | (nums[2] << 8) | nums[3])
        default:
            return nil
        }
    }

    private static func parseIPv4Component(_ s: String) -> UInt64? {
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("0x") {
            let raw = s.dropFirst(2)
            guard !raw.isEmpty,
                  raw.allSatisfy({ ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") }) else { return nil }
            let trimmed = raw.drop(while: { $0 == "0" })
            if trimmed.isEmpty { return 0 }
            guard trimmed.count <= 8 else { return nil }
            return UInt64(trimmed, radix: 16)
        }
        if s.hasPrefix("0") && s.count > 1 {
            guard s.allSatisfy({ $0 >= "0" && $0 <= "7" }) else { return nil }
            let trimmed = s.drop(while: { $0 == "0" })
            if trimmed.isEmpty { return 0 }
            guard trimmed.count <= 11 else { return nil }
            return UInt64(trimmed, radix: 8)
        }
        guard s.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return nil }
        let trimmed = s.drop(while: { $0 == "0" })
        if trimmed.isEmpty { return 0 }
        guard trimmed.count <= 10 else { return nil }
        return UInt64(trimmed, radix: 10)
    }

    /// Parses an IPv6 literal (with optional `::` compression and optional trailing dotted-quad IPv4) into 8 16-bit groups.
    private static func parseIPv6Address(_ raw: String) -> [UInt16]? {
        var input = raw
        var trailingIPv4Groups: [UInt16] = []
        if let lastColon = input.lastIndex(of: ":") {
            let tail = String(input[input.index(after: lastColon)...])
            if tail.contains(".") {
                guard let v4 = parseIPv4Address(tail) else { return nil }
                trailingIPv4Groups = [UInt16((v4 >> 16) & 0xFFFF), UInt16(v4 & 0xFFFF)]
                input = String(input[..<lastColon])
                if input.hasSuffix(":") {
                    input.append(":")
                }
            }
        }
        let targetGroups = 8 - trailingIPv4Groups.count
        let halves = input.components(separatedBy: "::")
        guard halves.count <= 2 else { return nil }

        func parseHalf(_ text: String) -> [UInt16]? {
            if text.isEmpty { return [] }
            let fields = text.split(separator: ":", omittingEmptySubsequences: false)
            var groups: [UInt16] = []
            groups.reserveCapacity(fields.count)
            for field in fields {
                guard !field.isEmpty, field.count <= 4, let value = UInt16(field, radix: 16) else {
                    return nil
                }
                groups.append(value)
            }
            return groups
        }

        if halves.count == 1 {
            guard let groups = parseHalf(halves[0]), groups.count == targetGroups else { return nil }
            return groups + trailingIPv4Groups
        } else {
            guard let left = parseHalf(halves[0]), let right = parseHalf(halves[1]) else { return nil }
            let missing = targetGroups - left.count - right.count
            guard missing >= 1 else { return nil }
            return left + Array(repeating: 0, count: missing) + right + trailingIPv4Groups
        }
    }

    private static func isDisallowedIPv6(_ g: [UInt16]) -> Bool {
        guard g.count == 8 else { return true }
        let isAllZeroPrefix = g[0] == 0 && g[1] == 0 && g[2] == 0 && g[3] == 0 && g[4] == 0
        // Unspecified (::) and loopback (::1)
        if isAllZeroPrefix && g[5] == 0 && g[6] == 0 && (g[7] == 0 || g[7] == 1) { return true }
        // IPv4-mapped (::ffff:0:0/96) and IPv4-compatible (::/96)
        if isAllZeroPrefix && (g[5] == 0xFFFF || g[5] == 0x0000) {
            let v4 = (UInt32(g[6]) << 16) | UInt32(g[7])
            return isDisallowedIPv4(v4)
        }
        // IPv4-translated (::ffff:0:0:0/96) and NAT64 well-known prefix (64:ff9b::/96)
        if (g[0] == 0 && g[1] == 0 && g[2] == 0 && g[3] == 0 && g[4] == 0xFFFF && g[5] == 0)
            || (g[0] == 0x0064 && g[1] == 0xFF9B && g[2] == 0 && g[3] == 0 && g[4] == 0 && g[5] == 0) {
            let v4 = (UInt32(g[6]) << 16) | UInt32(g[7])
            return isDisallowedIPv4(v4)
        }
        // 6to4 (2002::/16) embeds IPv4 in groups 1..2
        if g[0] == 0x2002 {
            let v4 = (UInt32(g[1]) << 16) | UInt32(g[2])
            if isDisallowedIPv4(v4) { return true }
        }
        // Unique Local Addresses fc00::/7 (includes fd00:ec2::254 AWS IPv6 IMDS)
        if (g[0] & 0xFE00) == 0xFC00 { return true }
        // Link-local fe80::/10 and site-local fec0::/10
        if (g[0] & 0xFFC0) == 0xFE80 || (g[0] & 0xFFC0) == 0xFEC0 { return true }
        // Multicast ff00::/8
        if (g[0] & 0xFF00) == 0xFF00 { return true }
        // Discard prefix 100::/64
        if g[0] == 0x0100 && g[1] == 0 && g[2] == 0 && g[3] == 0 { return true }
        // Documentation 2001:db8::/32
        if g[0] == 0x2001 && g[1] == 0x0DB8 { return true }
        return false
    }
}

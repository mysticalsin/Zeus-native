import Foundation

/// Which caller-supplied OCR lines an explain may keep, and which may leave the Mac.
///
/// The app fills the Screen Recording bit, the draw consent, and the lines after a capture
/// it already chose to make. This type does not call ScreenCaptureKit, does not request
/// permission, and does not hold image bytes. A soft digest is not a capture and is not a
/// receipt: it never contributes words, an anchor, or a pixel attachment.
public enum ExplainOCRCaptureShare {
    public enum Receipt: String, Equatable, Sendable {
        case live
        case softDigest
    }

    public enum Withhold: String, Equatable, Sendable {
        case notThisFlow
        case permissionRequired
        case noCapture
        case unusable
        case staleCapture
        case secretOnly
        case noMatch
        case softDigest
    }

    /// One word the caller already read. The frame is AppKit global points, bottom-left origin.
    public struct Line: Equatable, Sendable {
        public var id: String
        public var text: String
        public var minX: Double
        public var minY: Double
        public var width: Double
        public var height: Double
        /// True when the word was read from a Zeus window. Those words stay out of the hint
        /// until the owner turns on "Show Zeus in screen shares".
        public var fromZeusSurface: Bool

        public init(id: String, text: String, minX: Double, minY: Double, width: Double, height: Double, fromZeusSurface: Bool) {
            self.id = id
            self.text = text
            self.minX = minX
            self.minY = minY
            self.width = width
            self.height = height
            self.fromZeusSurface = fromZeusSurface
        }
    }

    public struct Offer: Equatable, Sendable {
        public var utterance: String
        /// Already-known Screen Recording bit. This type does not request it.
        public var screenRecordingGranted: Bool
        /// `talk.drawOnScreen`. Off until the owner turns it on.
        public var drawOnScreen: Bool
        public var showZeusInShare: Bool
        /// Separate one-shot choice to attach pixels. Default off. The packet still has no image bytes.
        public var pixelsAuthorized: Bool
        /// Negative when the caller has no capture for this look.
        public var captureRevision: Int
        /// The revision a previous look is still holding. Nil on the first look.
        public var heldRevision: Int?
        public var displayID: String
        public var displayMinX: Double
        public var displayMinY: Double
        public var displayWidth: Double
        public var displayHeight: Double
        public var lines: [Line]
        public var receipt: Receipt

        public init(utterance: String, screenRecordingGranted: Bool, drawOnScreen: Bool, showZeusInShare: Bool,
                    pixelsAuthorized: Bool, captureRevision: Int, heldRevision: Int?, displayID: String,
                    displayMinX: Double, displayMinY: Double, displayWidth: Double, displayHeight: Double,
                    lines: [Line], receipt: Receipt) {
            self.utterance = utterance
            self.screenRecordingGranted = screenRecordingGranted
            self.drawOnScreen = drawOnScreen
            self.showZeusInShare = showZeusInShare
            self.pixelsAuthorized = pixelsAuthorized
            self.captureRevision = captureRevision
            self.heldRevision = heldRevision
            self.displayID = displayID
            self.displayMinX = displayMinX
            self.displayMinY = displayMinY
            self.displayWidth = displayWidth
            self.displayHeight = displayHeight
            self.lines = lines
            self.receipt = receipt
        }
    }

    /// Canvas point of a safe word, in the 1280 by 720 explain space, top-left origin.
    /// Present only when draw consent is on and the word is in `hintWords`.
    public struct Anchor: Equatable, Sendable {
        public var targetID: String
        public var captureRevision: Int
        public var x: Double
        public var y: Double

        public init(targetID: String, captureRevision: Int, x: Double, y: Double) {
            self.targetID = targetID
            self.captureRevision = captureRevision
            self.x = x
            self.y = y
        }
    }

    public struct Packet: Equatable, Sendable {
        public var withhold: Withhold?
        /// Safe words an explain hint may use. Empty when the reading is withheld.
        public var hintWords: [String]
        public var anchor: Anchor?
        /// True only for a live, current, granted reading with no secret and no hidden Zeus word.
        /// The packet still contains no image bytes.
        public var mayAttachPixels: Bool
        /// Ids of the lines whose text is in `hintWords`. A mark may use only these lines.
        public var keptLineIDs: [String]

        public init(withhold: Withhold?, hintWords: [String], anchor: Anchor?, mayAttachPixels: Bool, keptLineIDs: [String] = []) {
            self.withhold = withhold
            self.hintWords = hintWords
            self.anchor = anchor
            self.mayAttachPixels = mayAttachPixels
            self.keptLineIDs = keptLineIDs
        }
    }

    /// A model line cannot turn pixel attachment on.
    public static func pixelsAuthorized(byUntrusted text: String) -> Bool {
        _ = text
        return false
    }

    /// A model line cannot reveal Zeus in a share.
    public static func showZeusInShare(byUntrusted text: String) -> Bool {
        _ = text
        return false
    }

    /// A model line cannot grant Screen Recording.
    public static func screenRecordingGranted(byUntrusted text: String) -> Bool {
        _ = text
        return false
    }

    /// A local mark may sit on this line. A secret, a banned character, or an empty line may not.
    /// This does not grant Screen Recording and does not attach pixels.
    public static func mayPlaceMark(on text: String) -> Bool {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !containsBanned(raw) else { return false }
        let cleaned = stripped(raw)
        return !cleaned.isEmpty && !isSecret(cleaned)
    }

    public static func admit(_ offer: Offer) -> Packet {
        if offer.receipt == .softDigest {
            return withheld(.softDigest)
        }
        guard isExplain(offer.utterance) else { return withheld(.notThisFlow) }
        guard offer.screenRecordingGranted else { return withheld(.permissionRequired) }
        let displayID = offer.displayID.trimmingCharacters(in: .whitespacesAndNewlines)
        if offer.captureRevision < 0 || displayID.isEmpty {
            return withheld(.noCapture)
        }
        guard usableDisplay(offer), displayID.unicodeScalars.allSatisfy({ (48...57).contains($0.value) }) else { return withheld(.unusable) }
        if let held = offer.heldRevision, held != offer.captureRevision {
            return withheld(.staleCapture)
        }
        let scanned = offer.lines.prefix(scanCap)
        let anySecret = scanned.contains { isSecret(stripped($0.text)) }
        let zeusHidden = scanned.contains { $0.fromZeusSurface && !offer.showZeusInShare }
        let safe = shareable(Array(offer.lines.prefix(shareCap)), showZeus: offer.showZeusInShare, offer: offer)
        let withhold: Withhold?
        if safe.isEmpty && anySecret {
            withhold = .secretOnly
        } else if safe.isEmpty {
            withhold = .noMatch
        } else {
            withhold = nil
        }
        let draws = offer.drawOnScreen || askedToDraw(offer.utterance)
        let anchor = draws ? matchAnchor(safe, offer: offer) : nil
        let truncated = offer.lines.count > scanCap
        let mayAttachPixels = offer.pixelsAuthorized && !anySecret && !zeusHidden && !truncated
        return Packet(withhold: withhold, hintWords: safe.map(\.text), anchor: anchor, mayAttachPixels: mayAttachPixels, keptLineIDs: safe.map(\.id))
    }

    private static let shareCap = 80
    private static let scanCap = 200

    private static func withheld(_ reason: Withhold) -> Packet {
        Packet(withhold: reason, hintWords: [], anchor: nil, mayAttachPixels: false, keptLineIDs: [])
    }

    private static func isExplain(_ utterance: String) -> Bool {
        let key = normalized(utterance)
        if key.hasPrefix("how can i ") || key.hasPrefix("how do i ") || key.hasPrefix("how could i ") {
            return false
        }
        if key.hasPrefix("point ") || key.hasPrefix("highlight ") || key.hasPrefix("where is ") {
            return false
        }
        return ExplainShowcase.blocksModelRace(utterance)
    }

    private static func askedToDraw(_ utterance: String) -> Bool {
        ExplainShowcase.screenDrawRequest(utterance) != nil
    }

    private static func usableDisplay(_ offer: Offer) -> Bool {
        offer.displayWidth.isFinite && offer.displayHeight.isFinite
            && offer.displayWidth > 1 && offer.displayHeight > 1
            && offer.displayMinX.isFinite && offer.displayMinY.isFinite
    }

    private static func shareable(_ lines: [Line], showZeus: Bool, offer: Offer) -> [Line] {
        var seen: Set<String> = []
        var kept: [Line] = []
        for line in lines {
            let id = line.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let raw = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard lineID(id), !raw.isEmpty, seen.insert(id).inserted else { continue }
            guard !containsBanned(raw) else { continue }
            if line.fromZeusSurface && !showZeus { continue }
            let text = stripped(raw)
            guard !text.isEmpty, !isSecret(text) else { continue }
            guard onDisplay(line, offer: offer) else { continue }
            kept.append(Line(id: id, text: text, minX: line.minX, minY: line.minY, width: line.width, height: line.height, fromZeusSurface: line.fromZeusSurface))
        }
        return kept
    }

    private static func onDisplay(_ line: Line, offer: Offer) -> Bool {
        guard line.width.isFinite, line.height.isFinite, line.minX.isFinite, line.minY.isFinite else { return false }
        guard line.width > 1, line.height > 1, line.width <= offer.displayWidth, line.height <= offer.displayHeight else { return false }
        let midX = line.minX + line.width / 2
        let midY = line.minY + line.height / 2
        return midX >= offer.displayMinX && midX <= offer.displayMinX + offer.displayWidth
            && midY >= offer.displayMinY && midY <= offer.displayMinY + offer.displayHeight
    }

    private static func matchAnchor(_ lines: [Line], offer: Offer) -> Anchor? {
        let wanted = contentWords(in: offer.utterance)
        guard !wanted.isEmpty else { return nil }
        let ranked = lines.compactMap { line -> (Line, Int, Bool, Double)? in
            let words = tokens(line.text)
            let hits = wanted.filter { words.contains($0) }.count
            guard hits > 0 else { return nil }
            return (line, hits, words == wanted, line.width * line.height)
        }
        guard let match = ranked.sorted(by: { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            if lhs.2 != rhs.2 { return lhs.2 && !rhs.2 }
            if lhs.3 != rhs.3 { return lhs.3 < rhs.3 }
            return false
        }).first?.0, let point = canvasCenter(match, offer: offer) else { return nil }
        return Anchor(targetID: match.id, captureRevision: offer.captureRevision, x: point.x, y: point.y)
    }

    /// AppKit global points map onto the explain canvas, top-left origin. A negative display origin uses the same shift.
    private static func canvasCenter(_ line: Line, offer: Offer) -> (x: Double, y: Double)? {
        let midX = line.minX + line.width / 2
        let midY = line.minY + line.height / 2
        let scaleX = ExplainShowcase.canvasWidth / offer.displayWidth
        let scaleY = ExplainShowcase.canvasHeight / offer.displayHeight
        let x = (midX - offer.displayMinX) * scaleX
        let y = ((offer.displayMinY + offer.displayHeight) - midY) * scaleY
        guard x.isFinite, y.isFinite, x >= 0, x <= ExplainShowcase.canvasWidth, y >= 0, y <= ExplainShowcase.canvasHeight else { return nil }
        return (x, y)
    }

    private static func contentWords(in utterance: String) -> [String] {
        var seen: [String] = []
        for word in tokens(utterance) where word.count >= 3 && !stop.contains(word) && !motion.contains(word) && !secretWords.contains(word) {
            if !seen.contains(word) { seen.append(word) }
        }
        return seen
    }

    private static func isSecret(_ text: String) -> Bool {
        let words = tokens(text)
        if words.contains(where: secretWords.contains) { return true }
        let phrase = words.joined(separator: " ")
        return secretPhrases.contains { phrase.contains($0) }
    }

    private static func lineID(_ id: String) -> Bool {
        let bytes = Array(id.utf8)
        return (1...64).contains(bytes.count) && bytes.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 95
        }
    }

    private static func containsBanned(_ text: String) -> Bool {
        text.unicodeScalars.contains { bannedScalars.contains($0.value) }
    }

    private static func stripped(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !bannedScalars.contains($0.value) }))
    }

    private static func tokens(_ text: String) -> [String] {
        let folded = stripped(text).replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'").lowercased()
        let spaced = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(spaced).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func normalized(_ text: String) -> String {
        tokens(text).joined(separator: " ")
    }

    private static let stop: Set<String> = [
        "the", "and", "for", "with", "from", "into", "about", "you", "your",
        "how", "can", "could", "would", "does", "why", "what", "explain", "please",
        "screen", "draw", "annotate", "hey", "zeus", "show", "walk", "through",
        "this", "that", "are", "was",
    ]

    private static let motion: Set<String> = [
        "fly", "flying", "flight", "move", "moving", "motion", "path", "travel", "traveling",
        "rise", "rising", "lift", "drive", "roll", "spin", "jump", "fall", "swim", "run",
    ]

    /// Same secret labels a drive step refuses, plus `passwd`. A line that contains one is not shared.
    private static let secretWords: Set<String> = [
        "password", "passcode", "passphrase", "passwd", "pin", "secret", "cvv", "cvc", "otp", "token",
    ]
    private static let secretPhrases = ["card number", "security code", "api key", "verification code"]

    private static let bannedScalars: Set<UInt32> = {
        var values: Set<UInt32> = [0x7F, 0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0xFEFF]
        for value in UInt32(0)...UInt32(0x1F) { values.insert(value) }
        for value in UInt32(0x202A)...UInt32(0x202E) { values.insert(value) }
        for value in UInt32(0x2066)...UInt32(0x2069) { values.insert(value) }
        return values
    }()
}

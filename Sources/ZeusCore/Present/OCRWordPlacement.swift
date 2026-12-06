import Foundation

/// One word a screen read already returned. Coordinates are Vision's normalized box:
/// origin at the lower left of the captured image, each edge in 0...1.
///
/// `granted` is true only when the caller already held Screen Recording permission and
/// this box came from that capture. A model guess, a typed label, or a refused capture
/// stays `granted: false` and cannot move an overlay.
public struct OCRWordBox: Equatable, Sendable {
    public var text: String
    public var normalizedX: Double
    public var normalizedY: Double
    public var normalizedWidth: Double
    public var normalizedHeight: Double
    public var granted: Bool

    public init(text: String, normalizedX: Double, normalizedY: Double, normalizedWidth: Double,
                normalizedHeight: Double, granted: Bool) {
        self.text = text
        self.normalizedX = normalizedX
        self.normalizedY = normalizedY
        self.normalizedWidth = normalizedWidth
        self.normalizedHeight = normalizedHeight
        self.granted = granted
    }
}

/// An axis-aligned rectangle in the caller's coordinate space.
public struct OCRRect: Equatable, Sendable {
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

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
}

/// Top-left normalized center. `v` is 0 at the top of the image, matching talk-overlay pixels.
public struct OCRUnitPoint: Equatable, Sendable {
    public var u: Double
    public var v: Double

    public init(u: Double, v: Double) {
        self.u = u
        self.v = v
    }
}

/// Where an explain highlight and its card sit on a top-left canvas.
public struct OCRExplainLanding: Equatable, Sendable {
    public var word: String
    public var highlight: OCRRect
    public var card: OCRRect

    public init(word: String, highlight: OCRRect, card: OCRRect) {
        self.word = word
        self.highlight = highlight
        self.card = card
    }
}

/// Where a walkthrough ring sits in AppKit global points (origin at the lower left).
public struct OCRWalkHit: Equatable, Sendable {
    public var label: String
    public var centerX: Double
    public var centerY: Double
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(label: String, centerX: Double, centerY: Double, x: Double, y: Double, width: Double, height: Double) {
        self.label = label
        self.centerX = centerX
        self.centerY = centerY
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// Pixel size of one display capture. A frame that is not a positive finite rectangle is skipped.
public enum ScreenCapturePlan {
    public static let longestSide = 1280

    public struct Pixels: Equatable, Sendable {
        public var width: Int
        public var height: Int

        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }
    }

    /// Longest side 1280, truncating the same way the capture configuration always has.
    /// Nil for a zero, negative, or non-finite frame so that display is left out.
    public static func pixels(width: Double, height: Double) -> Pixels? {
        guard width.isFinite, height.isFinite, width > 1, height > 1 else { return nil }
        let long = max(width, height)
        let scale = Double(longestSide) / long
        guard scale.isFinite, scale > 0 else { return nil }
        let pixelWidth = Int(width * scale)
        let pixelHeight = Int(height * scale)
        guard pixelWidth >= 1, pixelHeight >= 1,
              pixelWidth <= longestSide, pixelHeight <= longestSide else { return nil }
        return Pixels(width: pixelWidth, height: pixelHeight)
    }
}

/// Places overlays on words a granted capture actually read.
///
/// Vision's box and the AppKit display share a lower-left origin, so a menu-bar word
/// (normalized y near 1) stays near the top of the display. Canvas and talk overlays
/// use a top-left origin, so that same word has a small canvas y. Ungranted boxes,
/// secret words, and boxes outside the image are not landing targets.
public enum OCRWordPlacement {
    public static func intersects(_ a: OCRRect, _ b: OCRRect) -> Bool {
        a.x < b.maxX && b.x < a.maxX && a.y < b.maxY && b.y < a.maxY
    }

    /// AppKit global rect for a granted word on `display`. Nil when the box cannot be used.
    public static func appKit(_ word: OCRWordBox, display: OCRRect) -> OCRRect? {
        guard usable(word), display.width > 1, display.height > 1,
              display.width.isFinite, display.height.isFinite else { return nil }
        return OCRRect(
            x: display.x + word.normalizedX * display.width,
            y: display.y + word.normalizedY * display.height,
            width: word.normalizedWidth * display.width,
            height: word.normalizedHeight * display.height
        )
    }

    /// Top-left unit center of a granted word that matches `query`.
    public static func topLeftCenter(for query: String, words: [OCRWordBox]) -> OCRUnitPoint? {
        guard let word = match(query: query, words: words) else { return nil }
        return topLeftCenter(word)
    }

    public static func topLeftCenter(_ word: OCRWordBox) -> OCRUnitPoint? {
        guard usable(word) else { return nil }
        return OCRUnitPoint(
            u: word.normalizedX + word.normalizedWidth / 2,
            v: 1 - (word.normalizedY + word.normalizedHeight / 2)
        )
    }

    /// Highlight on the matched word, and a card that sits beside it without covering it.
    public static func explainLanding(query: String, words: [OCRWordBox], canvasWidth: Double,
                                     canvasHeight: Double) -> OCRExplainLanding? {
        guard canvasWidth > 32, canvasHeight > 32, canvasWidth.isFinite, canvasHeight.isFinite,
              let word = match(query: query, words: words) else { return nil }
        let raw = OCRRect(
            x: word.normalizedX * canvasWidth,
            y: (1 - word.normalizedY - word.normalizedHeight) * canvasHeight,
            width: word.normalizedWidth * canvasWidth,
            height: word.normalizedHeight * canvasHeight
        )
        guard let highlight = clamped(outset(raw, by: 4), canvasWidth: canvasWidth, canvasHeight: canvasHeight),
              let card = card(beside: highlight, canvasWidth: canvasWidth, canvasHeight: canvasHeight) else { return nil }
        return OCRExplainLanding(word: word.text, highlight: highlight, card: card)
    }

    /// Walkthrough ring for a step label. The hit rect is the word, padded by 4 points.
    /// A missing grant, a secret, or a label that is not on the capture returns nil.
    public static func walkthroughHit(label: String, words: [OCRWordBox], display: OCRRect) -> OCRWalkHit? {
        guard let word = match(query: label, words: words), let box = appKit(word, display: display) else { return nil }
        let pad = 4.0
        return OCRWalkHit(
            label: word.text,
            centerX: box.midX,
            centerY: box.midY,
            x: box.x - pad,
            y: box.y - pad,
            width: box.width + pad * 2,
            height: box.height + pad * 2
        )
    }

    /// The granted word that names `query`. Secrets and ungranted boxes are skipped.
    /// A longer phrase match wins. A tie prefers the word higher on the screen, then the one further left.
    public static func match(query: String, words: [OCRWordBox]) -> OCRWordBox? {
        let need = tokens(query).filter { !stops.contains($0) }
        guard !need.isEmpty, !need.allSatisfy({ secrets.contains($0) }) else { return nil }
        var best: (word: OCRWordBox, score: Int)?
        for word in words {
            guard usable(word), !isSecret(word.text) else { continue }
            let have = tokens(word.text).filter { !stops.contains($0) }
            guard !have.isEmpty, let score = phraseScore(need: need, have: have), score > 0 else { continue }
            if let current = best {
                if score > current.score || (score == current.score && above(word, current.word)) {
                    best = (word, score)
                }
            } else {
                best = (word, score)
            }
        }
        return best?.word
    }

    private static func above(_ candidate: OCRWordBox, _ current: OCRWordBox) -> Bool {
        if candidate.normalizedY != current.normalizedY { return candidate.normalizedY > current.normalizedY }
        return candidate.normalizedX < current.normalizedX
    }

    /// How many query tokens this word covers as a contiguous phrase. The full query scores extra.
    private static func phraseScore(need: [String], have: [String]) -> Int? {
        guard !have.isEmpty, need.count >= have.count else { return nil }
        for start in 0...(need.count - have.count) {
            if Array(need[start..<(start + have.count)]) == have {
                return have.count + (have.count == need.count ? 2 : 0)
            }
        }
        return nil
    }

    private static func usable(_ word: OCRWordBox) -> Bool {
        guard word.granted else { return false }
        let edges = [word.normalizedX, word.normalizedY, word.normalizedWidth, word.normalizedHeight]
        guard edges.allSatisfy({ $0.isFinite }) else { return false }
        guard word.normalizedWidth > 0, word.normalizedHeight > 0 else { return false }
        guard word.normalizedX >= 0, word.normalizedY >= 0 else { return false }
        guard word.normalizedX + word.normalizedWidth <= 1.001,
              word.normalizedY + word.normalizedHeight <= 1.001 else { return false }
        return !tokens(word.text).isEmpty
    }

    private static func isSecret(_ text: String) -> Bool {
        let words = tokens(text)
        guard !words.isEmpty else { return true }
        if words.allSatisfy({ secrets.contains($0) }) { return true }
        let phrase = words.joined(separator: " ")
        return secretPhrases.contains(phrase)
    }

    private static func outset(_ rect: OCRRect, by pad: Double) -> OCRRect {
        OCRRect(x: rect.x - pad, y: rect.y - pad, width: rect.width + pad * 2, height: rect.height + pad * 2)
    }

    private static func clamped(_ rect: OCRRect, canvasWidth: Double, canvasHeight: Double) -> OCRRect? {
        guard rect.width.isFinite, rect.height.isFinite, rect.width > 1, rect.height > 1 else { return nil }
        var box = rect
        if box.width > canvasWidth { box.width = canvasWidth }
        if box.height > canvasHeight { box.height = canvasHeight }
        if box.x < 0 { box.x = 0 }
        if box.y < 0 { box.y = 0 }
        if box.maxX > canvasWidth { box.x = canvasWidth - box.width }
        if box.maxY > canvasHeight { box.y = canvasHeight - box.height }
        guard box.x >= 0, box.y >= 0, box.width > 1, box.height > 1 else { return nil }
        return box
    }

    private static func card(beside highlight: OCRRect, canvasWidth: Double, canvasHeight: Double) -> OCRRect? {
        let width = min(280.0, canvasWidth)
        let height = min(64.0, canvasHeight)
        let gap = 8.0
        let candidates = [
            OCRRect(x: highlight.x, y: highlight.maxY + gap, width: width, height: height),
            OCRRect(x: highlight.x, y: highlight.y - gap - height, width: width, height: height),
            OCRRect(x: highlight.maxX + gap, y: highlight.y, width: width, height: height),
            OCRRect(x: highlight.x - gap - width, y: highlight.y, width: width, height: height),
        ]
        for candidate in candidates {
            guard let fitted = clamped(candidate, canvasWidth: canvasWidth, canvasHeight: canvasHeight),
                  !intersects(fitted, highlight) else { continue }
            return fitted
        }
        return nil
    }

    private static let stops: Set<String> = ["a", "an", "the", "to", "of", "and", "or", "for", "on", "in", "my"]
    private static let secrets: Set<String> = ["password", "passcode", "passphrase", "pin", "secret", "cvv", "cvc", "otp", "token"]
    private static let secretPhrases: Set<String> = ["card number", "security code", "api key", "verification code"]

    private static func tokens(_ text: String) -> [String] {
        let folded = text.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .lowercased()
        let spaced = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(spaced).split(whereSeparator: \.isWhitespace).map(String.init)
    }
}

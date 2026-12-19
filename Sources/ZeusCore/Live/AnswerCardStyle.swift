import CoreGraphics
import Foundation

// The Zeus Live answer card, as pure data and rules (docs/zeus-plan/ZEUS-LIVE-DESIGN.md section 4):
// style and its contrast guard, auto-hide timing, the stack of cards, and where a card goes.

/// An sRGB colour, each channel 0 to 1.
public struct LiveColor: Equatable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let white = LiveColor(red: 1, green: 1, blue: 1)
    public static let black = LiveColor(red: 0, green: 0, blue: 0)

    /// WCAG relative luminance.
    public var luminance: Double {
        func linear(_ value: Double) -> Double {
            let clamped = min(max(value, 0), 1)
            return clamped <= 0.03928 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// This colour at `alpha` over `backdrop`.
    public func composited(alpha: Double, over backdrop: LiveColor) -> LiveColor {
        LiveColor(red: red * alpha + backdrop.red * (1 - alpha), green: green * alpha + backdrop.green * (1 - alpha),
                  blue: blue * alpha + backdrop.blue * (1 - alpha))
    }

    public static func contrast(_ first: LiveColor, _ second: LiveColor) -> Double {
        let lighter = max(first.luminance, second.luminance)
        let darker = min(first.luminance, second.luminance)
        return (lighter + 0.05) / (darker + 0.05)
    }
}

public enum AnswerCardPreset: String, CaseIterable, Codable, Sendable {
    case dark, light, highContrast, custom

    public var title: String {
        switch self {
        case .dark: "Dark"
        case .light: "Light"
        case .highContrast: "High contrast"
        case .custom: "Custom"
        }
    }
}

public enum AnswerCardFont: String, CaseIterable, Codable, Sendable {
    case system, rounded, serif, mono, zeusDisplay

    public var title: String {
        switch self {
        case .system: "System"
        case .rounded: "Rounded"
        case .serif: "Serif"
        case .mono: "Mono"
        case .zeusDisplay: "Zeus display"
        }
    }
}

public enum AnswerCardSize: String, CaseIterable, Codable, Sendable {
    case small, medium, large

    public var points: Double {
        switch self {
        case .small: 12
        case .medium: 14
        case .large: 17
        }
    }

    public var title: String {
        switch self {
        case .small: "S"
        case .medium: "M"
        case .large: "L"
        }
    }
}

public struct AnswerCardStyle: Equatable, Codable, Sendable {
    public var preset: AnswerCardPreset
    public var textColor: LiveColor
    public var backgroundColor: LiveColor
    /// 0.4 to 1.0. Use `clamped` before drawing.
    public var backgroundOpacity: Double
    public var font: AnswerCardFont
    public var size: AnswerCardSize

    public static let minimumOpacity = 0.4
    public static let minimumContrast = 4.5

    public static func preset(_ preset: AnswerCardPreset) -> AnswerCardStyle {
        switch preset {
        case .dark, .custom:
            return AnswerCardStyle(preset: preset, textColor: LiveColor(red: 0.96, green: 0.96, blue: 0.97),
                                   backgroundColor: LiveColor(red: 0.09, green: 0.09, blue: 0.11), backgroundOpacity: 0.92,
                                   font: .rounded, size: .medium)
        case .light:
            return AnswerCardStyle(preset: .light, textColor: LiveColor(red: 0.08, green: 0.08, blue: 0.1),
                                   backgroundColor: LiveColor(red: 0.97, green: 0.97, blue: 0.98), backgroundOpacity: 0.95,
                                   font: .rounded, size: .medium)
        case .highContrast:
            return AnswerCardStyle(preset: .highContrast, textColor: .white, backgroundColor: .black, backgroundOpacity: 1,
                                   font: .system, size: .large)
        }
    }

    public var clamped: AnswerCardStyle {
        var copy = self
        copy.backgroundOpacity = min(max(backgroundOpacity, Self.minimumOpacity), 1)
        return copy
    }

    /// Text against the background as the person sees it. A see-through card sits on an unknown page, so this is
    /// the worse of the card over white and over black.
    public var contrastRatio: Double {
        let alpha = clamped.backgroundOpacity
        let overWhite = backgroundColor.composited(alpha: alpha, over: .white)
        let overBlack = backgroundColor.composited(alpha: alpha, over: .black)
        return min(LiveColor.contrast(textColor, overWhite), LiveColor.contrast(textColor, overBlack))
    }

    public var isLowContrast: Bool { contrastRatio < Self.minimumContrast }

    /// The two-tone rim: inner dark at 60% and outer light at 85%, both at full strength under the contrast guard.
    public var innerRimOpacity: Double { isLowContrast ? 1 : 0.6 }
    public var outerRimOpacity: Double { isLowContrast ? 1 : 0.85 }
    public var rimStrength: Double { outerRimOpacity }

    /// Shown on the card when the guard fires. The person's colours stay exactly as they chose them.
    public var lowContrastHint: String? { isLowContrast ? "Low contrast" : nil }

    /// The colour for the card's own chrome (hint, buttons), which is not the person's text: white or black,
    /// whichever reads better against the card as it is seen (the worse of over white and over black). With the guard
    /// on, it never takes the low-contrast text colour.
    public var chromeColor: LiveColor {
        let alpha = clamped.backgroundOpacity
        let overWhite = backgroundColor.composited(alpha: alpha, over: .white)
        let overBlack = backgroundColor.composited(alpha: alpha, over: .black)
        func worst(_ color: LiveColor) -> Double { min(LiveColor.contrast(color, overWhite), LiveColor.contrast(color, overBlack)) }
        return worst(.white) >= worst(.black) ? .white : .black
    }
}

public enum AnswerCardTiming {
    /// 6 s plus 60 ms per character, at most 30 s, counted after speech ends.
    public static func autoHideSeconds(characterCount: Int) -> Double {
        min(6 + 0.06 * Double(max(characterCount, 0)), 30)
    }
}

/// One card's auto-hide clock. Hovering pauses it and Pin turns it off. Times are milliseconds on any monotonic clock.
public struct AnswerCardLifecycle: Equatable, Sendable {
    public private(set) var pinned = false
    public private(set) var hovering = false
    private let durationMs: Double
    private var runStartMs: Double
    private var elapsedBeforeRunMs = 0.0

    public init(characterCount: Int, shownAtMs: Double) {
        durationMs = AnswerCardTiming.autoHideSeconds(characterCount: characterCount) * 1_000
        runStartMs = shownAtMs
    }

    public mutating func hoverBegan(atMs now: Double) {
        guard !hovering else { return }
        elapsedBeforeRunMs += max(now - runStartMs, 0)
        hovering = true
    }

    public mutating func hoverEnded(atMs now: Double) {
        guard hovering else { return }
        hovering = false
        runStartMs = now
    }

    public mutating func togglePin() { pinned.toggle() }

    public func isExpired(atMs now: Double) -> Bool {
        if pinned || hovering { return false }
        return elapsedBeforeRunMs + max(now - runStartMs, 0) >= durationMs
    }
}

/// The cards on screen. A new answer replaces every unpinned card and leaves pinned ones.
public struct AnswerCardDeck: Equatable, Sendable {
    public struct Card: Equatable, Sendable {
        public var id: Int
        public var text: String
        public var lifecycle: AnswerCardLifecycle
        public var pinned: Bool { lifecycle.pinned }
    }

    public private(set) var cards: [Card] = []
    private var nextID = 1

    public init() {}

    @discardableResult
    public mutating func present(text: String, atMs now: Double) -> Int {
        cards.removeAll { !$0.pinned }
        let id = nextID
        nextID += 1
        cards.append(Card(id: id, text: text, lifecycle: AnswerCardLifecycle(characterCount: text.count, shownAtMs: now)))
        return id
    }

    public mutating func togglePin(_ id: Int) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[index].lifecycle.togglePin()
    }

    public mutating func close(_ id: Int) { cards.removeAll { $0.id == id } }

    /// Hovering a card pauses its auto-hide; moving off resumes it.
    public mutating func hover(_ id: Int, began: Bool, atMs now: Double) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        if began { cards[index].lifecycle.hoverBegan(atMs: now) } else { cards[index].lifecycle.hoverEnded(atMs: now) }
    }

    /// Removes and returns the cards whose time is up.
    public mutating func expire(atMs now: Double) -> [Int] {
        let gone = cards.filter { $0.lifecycle.isExpired(atMs: now) }.map(\.id)
        cards.removeAll { gone.contains($0.id) }
        return gone
    }
}

/// Where a card sits: beside the target, else the lower right. Coordinates are AppKit (y grows up).
public enum AnswerCardPlacement {
    public static let edgeInset = 16.0
    public static let gap = 12.0

    public static func clamped(origin: CGPoint, size: CGSize, screen: CGRect) -> CGPoint {
        let minX = screen.minX + edgeInset
        let maxX = max(screen.maxX - size.width - edgeInset, minX)
        let minY = screen.minY + edgeInset
        let maxY = max(screen.maxY - size.height - edgeInset, minY)
        return CGPoint(x: min(max(origin.x, minX), maxX), y: min(max(origin.y, minY), maxY))
    }

    /// Where a card goes: the place the person left it, unless that place sits on something the card must not cover
    /// (the review card), in which case the automatic placement decides.
    public static func placed(remembered: CGPoint?, size: CGSize, target: CGRect?, avoid: [CGRect], screen: CGRect) -> CGRect {
        if let remembered {
            let frame = CGRect(origin: clamped(origin: remembered, size: size, screen: screen), size: size)
            if !avoid.contains(where: { $0.intersects(frame) }) { return frame }
        }
        return Self.frame(size: size, target: target, avoid: avoid, screen: screen)
    }

    public static func frame(size: CGSize, target: CGRect?, avoid: [CGRect], screen: CGRect) -> CGRect {
        let blocked: [CGRect] = (target.map { [$0.insetBy(dx: -4, dy: -4)] } ?? []) + avoid
        func fits(_ frame: CGRect) -> Bool { !blocked.contains { $0.intersects(frame) } }

        if let target {
            let candidates: [CGPoint] = [
                CGPoint(x: target.maxX + gap, y: target.midY - size.height / 2),
                CGPoint(x: target.minX - gap - size.width, y: target.midY - size.height / 2),
                CGPoint(x: target.midX - size.width / 2, y: target.minY - gap - size.height),
                CGPoint(x: target.midX - size.width / 2, y: target.maxY + gap),
            ]
            for origin in candidates {
                let frame = CGRect(origin: clamped(origin: origin, size: size, screen: screen), size: size)
                if fits(frame) { return frame }
            }
        }
        // Lower right, then climbing the right edge until it clears whatever is in the way.
        let right = screen.maxX - size.width - 24
        var y = screen.minY + 24
        while y + size.height <= screen.maxY {
            let frame = CGRect(origin: clamped(origin: CGPoint(x: right, y: y), size: size, screen: screen), size: size)
            if fits(frame) { return frame }
            y += size.height / 2
        }
        return CGRect(origin: clamped(origin: CGPoint(x: right, y: screen.minY + 24), size: size, screen: screen), size: size)
    }
}

/// Where the person left the card, per display.
public struct AnswerCardPositionStore: Equatable, Codable, Sendable {
    private var positions: [String: CGPoint] = [:]

    public init() {}

    public mutating func remember(_ origin: CGPoint, displayID: UInt32) { positions[String(displayID)] = origin }
    public func position(displayID: UInt32) -> CGPoint? { positions[String(displayID)] }
}

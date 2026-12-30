import Foundation

// Numbered navigation: the fallback when a target has no accessibility name. The model of the overlay is pure
// data (which number sits where); drawing the badges belongs to the overlay layer. Clean-room design from the
// plan: refs live 20 seconds, a pick is always reviewed and uses up the list, and stop clears it.

/// Where one badge goes. Position and role only: no name, no text, nothing from the screen.
public struct DesktopNumberBadge: Equatable, Sendable {
    public var number: Int
    public var role: DesktopControlRole
    /// The control's box on the 0...1000 scale of the display.
    public var left: Double
    public var top: Double
    public var width: Double
    public var height: Double
    /// Box centre on the same scale: where the click lands.
    public var x: Int
    public var y: Int
}

/// What a successful pick hands the executor: a click at the badge, and the control to re-verify.
public struct DesktopNumberPick: Equatable, Sendable {
    public var number: Int
    public var target: DesktopControlTarget
    public var step: DesktopActionStep
    /// Always true. A numbered pick has no accessibility name to vouch for it, so it is never a free action.
    public let requiresReview = true
}

public enum DesktopNumberPickError: Error, Equatable, Sendable {
    case notShowing
    case expired
    case unknownNumber
    case windowChanged
}

public enum DesktopNumberCommand: Equatable, Sendable {
    case show
    case hide
    case pick(Int)
    /// "click number 0" or "click number 100": it is a number command, just not a usable one.
    case invalidNumber
}

public struct DesktopNumbers: Sendable {
    /// How long a list of numbers stays pickable.
    public static let referenceLifetimeMs = 20_000
    public static let maxBadges = 99

    private struct Listing: Sendable {
        var windowID: String
        var shownAtMs: Int
        var worldRevision: UInt64?
        var entries: [(badge: DesktopNumberBadge, target: DesktopControlTarget)]
    }

    private var listing: Listing?

    public init() {}

    public var isShowing: Bool { listing != nil }

    /// True only while a listing exists and has not expired at `nowMs`.
    public func isShowing(nowMs: Int) -> Bool {
        guard let listing else { return false }
        return nowMs >= listing.shownAtMs && nowMs - listing.shownAtMs <= Self.referenceLifetimeMs
    }

    /// Numbers `candidates` in reading order (top to bottom, left to right) from 1, replacing any earlier list.
    /// Uses a strict total order followed by deterministic row clustering (`<= 10` vertical tolerance) so sorting
    /// never violates strict weak ordering.
    @discardableResult
    public mutating func show(
        candidates: [DesktopMappedControl],
        windowID: String,
        nowMs: Int,
        worldRevision: UInt64? = nil
    ) -> [DesktopNumberBadge] {
        let finite = candidates.filter { $0.top.isFinite && $0.left.isFinite && $0.width.isFinite && $0.height.isFinite }
        let byTop = finite.sorted { lhs, rhs in
            if lhs.top != rhs.top { return lhs.top < rhs.top }
            if lhs.left != rhs.left { return lhs.left < rhs.left }
            return lhs.target.control.id < rhs.target.control.id
        }
        var ordered: [DesktopMappedControl] = []
        ordered.reserveCapacity(byTop.count)
        var row: [DesktopMappedControl] = []
        var rowAnchorTop: Double?
        func flushRow() {
            guard !row.isEmpty else { return }
            row.sort { lhs, rhs in
                if lhs.left != rhs.left { return lhs.left < rhs.left }
                if lhs.top != rhs.top { return lhs.top < rhs.top }
                return lhs.target.control.id < rhs.target.control.id
            }
            ordered.append(contentsOf: row)
            row.removeAll(keepingCapacity: true)
            rowAnchorTop = nil
        }
        for item in byTop {
            if let anchor = rowAnchorTop, item.top - anchor > 10 {
                flushRow()
            }
            if rowAnchorTop == nil { rowAnchorTop = item.top }
            row.append(item)
        }
        flushRow()

        var entries: [(badge: DesktopNumberBadge, target: DesktopControlTarget)] = []
        for (index, item) in ordered.prefix(Self.maxBadges).enumerated() {
            let badge = DesktopNumberBadge(
                number: index + 1, role: item.role,
                left: item.left, top: item.top, width: item.width, height: item.height, x: item.x, y: item.y
            )
            entries.append((badge, item.target))
        }
        listing = entries.isEmpty ? nil : Listing(windowID: windowID, shownAtMs: nowMs, worldRevision: worldRevision, entries: entries)
        return entries.map(\.badge)
    }

    /// The badges to draw now: none once the refs are older than 20 seconds.
    public func badges(nowMs: Int) -> [DesktopNumberBadge] {
        guard let listing, nowMs >= listing.shownAtMs, nowMs - listing.shownAtMs <= Self.referenceLifetimeMs else { return [] }
        return listing.entries.map(\.badge)
    }

    /// Picks one number. A successful pick uses up the whole list. An expired list, another window, or a newer
    /// world revision clears it; an unknown number leaves it for a retry.
    public mutating func pick(
        number: Int,
        windowID: String,
        nowMs: Int,
        worldRevision: UInt64? = nil
    ) -> Result<DesktopNumberPick, DesktopNumberPickError> {
        guard let listing else { return .failure(.notShowing) }
        guard nowMs >= listing.shownAtMs, nowMs - listing.shownAtMs <= Self.referenceLifetimeMs else {
            self.listing = nil
            return .failure(.expired)
        }
        guard listing.windowID == windowID else {
            self.listing = nil
            return .failure(.windowChanged)
        }
        if let shownRev = listing.worldRevision, let currentRev = worldRevision, shownRev != currentRev {
            self.listing = nil
            return .failure(.windowChanged)
        }
        guard let entry = listing.entries.first(where: { $0.badge.number == number }) else {
            return .failure(.unknownNumber)
        }
        self.listing = nil
        let step = DesktopActionStep(action: .click, x: Double(entry.badge.x), y: Double(entry.badge.y))
        return .success(DesktopNumberPick(number: number, target: entry.target, step: step))
    }

    /// Stop, hide, a new turn: the numbers are gone.
    public mutating func clear() {
        listing = nil
    }

    // MARK: Spoken commands

    private static let units = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16,
        "seventeen": 17, "eighteen": 18, "nineteen": 19,
    ]
    private static let tens = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]

    /// "show numbers", "hide the numbers", "click 7", "click number twenty-three". Anything else, including
    /// "click save" or bare "click 0" (a calculator key), is not a number command and returns `nil`.
    public static func parse(_ input: String) -> DesktopNumberCommand? {
        var text = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = text.last, ".!?,".contains(last) { text.removeLast() }
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if text == "show numbers" || text == "show the numbers" { return .show }
        if text == "hide numbers" || text == "hide the numbers" { return .hide }
        guard text.hasPrefix("click ") else { return nil }
        var rest = String(text.dropFirst("click ".count))
        let hadNumberWord = rest.hasPrefix("number ")
        if hadNumberWord { rest = String(rest.dropFirst("number ".count)) }
        rest = rest.replacingOccurrences(of: "-", with: " ")
        guard let value = number(from: rest) else {
            // "click number banana" is still aimed at a number, "click save" is not.
            return hadNumberWord ? .invalidNumber : nil
        }
        if (1...maxBadges).contains(value) { return .pick(value) }
        return hadNumberWord ? .invalidNumber : nil
    }

    private static func number(from words: String) -> Int? {
        if !words.isEmpty, words.allSatisfy(\.isNumber), let value = Int(words) { return value }
        let parts = words.split(separator: " ").map(String.init)
        switch parts.count {
        case 1:
            if let value = units[parts[0]] ?? tens[parts[0]] { return value }
            if parts[0] == "zero" { return 0 }
            return nil
        case 2:
            if let ten = tens[parts[0]], let unit = units[parts[1]], unit < 10 { return ten + unit }
            return nil
        default:
            return nil
        }
    }
}

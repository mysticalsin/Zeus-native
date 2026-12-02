import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Ensures tool actions never commit from a partial that later changes (O2).
public enum PartialActionAnswer: Equatable, Sendable {
    case act
    case refuse
}

public struct PartialActionGate: Sendable, Equatable {
    public private(set) var lastPartialKey: String?
    public private(set) var committedPartialKey: String?
    /// The raw partial whose key is already in `lastPartialKey`. Arm and fire of that same
    /// text do not scan it again.
    private var armedText: String?

    public init() {}

    public static func == (lhs: PartialActionGate, rhs: PartialActionGate) -> Bool {
        lhs.lastPartialKey == rhs.lastPartialKey && lhs.committedPartialKey == rhs.committedPartialKey
    }

    public mutating func observePartial(_ text: String) {
        if text == armedText, lastPartialKey != nil { return }
        armedText = text
        lastPartialKey = Self.key(text)
    }

    /// Call when a fast path or tool would act on the current partial.
    /// `.act` records the commit. `.refuse` leaves the commit untouched: nothing was observed,
    /// or a later partial replaced this one.
    public mutating func answer(_ text: String) -> PartialActionAnswer {
        let key = Self.key(text)
        guard key == lastPartialKey else { return .refuse }
        committedPartialKey = key
        return .act
    }

    /// Call when a fast path or tool would act on the current partial. Returns false if the partial
    /// was superseded before the final transcript landed.
    public mutating func mayActOnPartial(_ text: String) -> Bool {
        if text == armedText, let lastPartialKey {
            committedPartialKey = lastPartialKey
            return true
        }
        return answer(text) == .act
    }

    public mutating func finalize(_ text: String) {
        let key = Self.key(text)
        if committedPartialKey != nil, committedPartialKey != key {
            committedPartialKey = nil
        }
        lastPartialKey = key
        armedText = text
    }

    /// ASCII whitespace matched by ICU `\s` and `PartialActionGateBox.blankScalars` (0x09...0x0D, 0x20).
    private static let asciiSpaceBytes: [CChar] = [32, 9, 10, 11, 12, 13, 0]

    /// Lowercased text with each whitespace run collapsed to one space, ends trimmed.
    /// ASCII, which is the live partial, uses native C span/copy scans after stdlib lowercasing.
    /// Other text uses the same whitespace class as a `\s+` expression, without compiling one per
    /// partial. A zero-width space stays. The blank check is read from `PartialActionGateBox`.
    public static func key(_ text: String) -> String {
        if text.isEmpty { return "" }
        let lowered = text.lowercased()
        if let ascii = asciiKey(lowered) { return ascii }
        var out = ""
        out.reserveCapacity(lowered.utf8.count)
        var pendingSpace = false
        var started = false
        for scalar in lowered.unicodeScalars {
            if scalar.properties.isWhitespace {
                if started { pendingSpace = true }
                continue
            }
            if pendingSpace {
                out.append(" ")
                pendingSpace = false
            }
            started = true
            out.unicodeScalars.append(scalar)
        }
        return PartialActionGateBox.trimmedKey(out)
    }

    /// True iff every byte in `0..<count` is strictly in `1...127` (pure ASCII, no embedded NUL).
    private static func isNonNullASCII(_ ptr: UnsafeRawPointer, count: Int) -> Bool {
        let hi: UInt64 = 0x8080_8080_8080_8080
        let lo: UInt64 = 0x0101_0101_0101_0101
        var i = 0
        let limit32 = count - 32
        while i <= limit32 {
            let w0 = ptr.loadUnaligned(fromByteOffset: i, as: UInt64.self)
            let w1 = ptr.loadUnaligned(fromByteOffset: i &+ 8, as: UInt64.self)
            let w2 = ptr.loadUnaligned(fromByteOffset: i &+ 16, as: UInt64.self)
            let w3 = ptr.loadUnaligned(fromByteOffset: i &+ 24, as: UInt64.self)
            let bad = (w0 | ((w0 &- lo) & ~w0))
                    | (w1 | ((w1 &- lo) & ~w1))
                    | (w2 | ((w2 &- lo) & ~w2))
                    | (w3 | ((w3 &- lo) & ~w3))
            if (bad & hi) != 0 { return false }
            i &+= 32
        }
        let limit8 = count - 8
        while i <= limit8 {
            let w = ptr.loadUnaligned(fromByteOffset: i, as: UInt64.self)
            if ((w | ((w &- lo) & ~w)) & hi) != 0 { return false }
            i &+= 8
        }
        while i < count {
            let b = ptr.load(fromByteOffset: i, as: UInt8.self)
            if b == 0 || b >= 128 { return false }
            i &+= 1
        }
        return true
    }

    /// Collapses ASCII whitespace runs and trims ends on an already-lowercased string using C
    /// `strspn`/`strcspn`/`memcpy`. Returns nil when any byte is NUL or non-ASCII, so the Unicode
    /// path keeps the exact same result as `\s`.
    private static func asciiKey(_ lowered: String) -> String? {
        let count = lowered.utf8.count
        if count == 0 { return "" }
        return lowered.withCString { base -> String? in
            guard isNonNullASCII(UnsafeRawPointer(base), count: count) else { return nil }
            return Self.asciiSpaceBytes.withUnsafeBufferPointer { spaceBuf -> String? in
                guard let space = spaceBuf.baseAddress else { return nil }
                var cur = base.advanced(by: strspn(base, space))
                if cur.pointee == 0 { return "" }
                return String(unsafeUninitializedCapacity: count) { dst in
                    guard let start = dst.baseAddress else { return 0 }
                    var out = start
                    while true {
                        let len = strcspn(cur, space)
                        _ = memcpy(out, cur, len)
                        out = out.advanced(by: len)
                        cur = cur.advanced(by: len)
                        cur = cur.advanced(by: strspn(cur, space))
                        if cur.pointee == 0 { break }
                        out.pointee = 32
                        out = out.advanced(by: 1)
                    }
                    return start.distance(to: out)
                }
            }
        }
    }
}

/// Arms one tool action from the latest partial and runs it only when the final words are still that action.
/// A revision drops the armed action. Nothing here launches an app, speaks, or writes.
public struct PartialActionSession: Sendable, Equatable {
    public enum Finish: Equatable, Sendable {
        /// The final words are the armed partial. The caller may run that one action.
        case runArmed(String)
        /// An armed action does not match the final words. Do not run it.
        case droppedArmed
        /// Nothing was armed. The caller interprets the final words from scratch.
        case interpretFinal
    }

    public private(set) var gate = PartialActionGate()
    public private(set) var armedKey: String?

    public init() {}

    /// The latest partial. A changed key drops an action that was armed on the previous one.
    public mutating func observe(_ text: String) {
        let previous = gate.lastPartialKey
        gate.observePartial(text)
        if gate.lastPartialKey != previous {
            armedKey = nil
        }
    }

    /// Arm a tool action for this partial. False when the partial is blank or already revised.
    public mutating func arm(_ text: String) -> Bool {
        let key = PartialActionGate.key(text)
        guard !key.isEmpty, key == gate.lastPartialKey else { return false }
        guard gate.mayActOnPartial(text) else { return false }
        armedKey = key
        return true
    }

    /// Whether a tool may act on `text` while a partial is live. With no partial, the words may act.
    public func allowsToolAction(on text: String) -> Bool {
        guard let last = gate.lastPartialKey else { return true }
        return PartialActionGate.key(text) == last
    }

    /// End the turn. The armed action runs only when the final key is that same partial.
    public mutating func finish(_ text: String) -> Finish {
        let finalKey = PartialActionGate.key(text)
        let armed = armedKey
        let committed = gate.committedPartialKey
        armedKey = nil
        gate = PartialActionGate()
        guard let armed else { return .interpretFinal }
        if committed == armed, armed == finalKey { return .runArmed(armed) }
        return .droppedArmed
    }
}
